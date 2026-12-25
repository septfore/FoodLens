"""Alternatif ürün önerisi, marka grupları ve kategori listesi uç noktaları."""

from __future__ import annotations

from fastapi import APIRouter, Depends, Query

from app.errors import AppError
from app.routers.products import get_off_client
from app.schemas.alternative import (
    AlternativesRequest,
    AlternativesResponse,
    CategoryAlternativesRequest,
    ComparisonMode,
    ProductGroupOut,
    SortByOption,
)
from app.services.alternatives import (
    find_alternatives,
    resolve_product_comparison_basis,
)
from app.services.dictionary_loader import (
    IngredientDictionary,
    get_ingredient_dictionary,
)
from app.services.off_client import OpenFoodFactsClient
from app.services.off_normalizer import normalize_barcode
from app.services.product_store import (
    STANDARD_CATEGORIES,
    ProductCatalogStore,
    get_product_store,
)

router = APIRouter(tags=["Alternatifler"])


@router.get(
    "/v1/categories",
    summary="Standart ürün kategorilerini listele",
)
async def list_categories() -> dict[str, list[dict[str, str]]]:
    return {
        "categories": [
            {"tag": tag, "label_tr": label} for tag, label in STANDARD_CATEGORIES
        ]
    }


@router.get(
    "/v1/product-groups",
    summary="Marka bazlı aynı ürün karşılaştırma gruplarını listele",
)
async def list_product_groups(
    product_store: ProductCatalogStore = Depends(get_product_store),
) -> dict[str, list[dict]]:
    groups = await product_store.list_product_groups()
    return {"groups": [g.model_dump() for g in groups]}


@router.get(
    "/v1/products/{barcode}/alternatives",
    response_model=AlternativesResponse,
    summary="Barkodlu ürün için kısıtlamasız alternatif / marka karşılaştırması getir",
)
async def get_product_alternatives(
    barcode: str,
    limit: int = Query(default=5, ge=1, le=20),
    sort_by: SortByOption = Query(default="nutriscore"),
    product_group_key: str | None = Query(default=None),
    off_client: OpenFoodFactsClient = Depends(get_off_client),
    product_store: ProductCatalogStore = Depends(get_product_store),
    dictionary: IngredientDictionary = Depends(get_ingredient_dictionary),
) -> AlternativesResponse:
    return await _compute_barcode_alternatives(
        barcode=barcode,
        body=AlternativesRequest(
            sort_by=sort_by,
            product_group_key=product_group_key,
        ),
        limit=limit,
        off_client=off_client,
        product_store=product_store,
        dictionary=dictionary,
    )


@router.post(
    "/v1/products/{barcode}/alternatives",
    response_model=AlternativesResponse,
    summary="Barkodlu ürün için kullanıcı kısıtlamalarına göre filtrelenmiş alternatifler",
)
async def post_product_alternatives(
    barcode: str,
    body: AlternativesRequest,
    limit: int = Query(default=5, ge=1, le=20),
    off_client: OpenFoodFactsClient = Depends(get_off_client),
    product_store: ProductCatalogStore = Depends(get_product_store),
    dictionary: IngredientDictionary = Depends(get_ingredient_dictionary),
) -> AlternativesResponse:
    return await _compute_barcode_alternatives(
        barcode=barcode,
        body=body,
        limit=limit,
        off_client=off_client,
        product_store=product_store,
        dictionary=dictionary,
    )


@router.post(
    "/v1/alternatives",
    response_model=AlternativesResponse,
    summary="Marka grubuna veya kategoriye göre (barkodsuz analizler dahil) karşılaştırma",
)
async def post_category_alternatives(
    body: CategoryAlternativesRequest,
    limit: int = Query(default=5, ge=1, le=20),
    off_client: OpenFoodFactsClient = Depends(get_off_client),
    product_store: ProductCatalogStore = Depends(get_product_store),
    dictionary: IngredientDictionary = Depends(get_ingredient_dictionary),
) -> AlternativesResponse:
    if body.product_group_key:
        group_obj = await product_store.get_product_group(body.product_group_key)
        candidates = await product_store.list_candidates_for_group(
            body.product_group_key
        )
        return find_alternatives(
            category_tag=body.category_tag
            or (group_obj.parent_category_tag if group_obj else None),
            candidates=candidates,
            restrictions=body.restrictions,
            dictionary=dictionary,
            comparison_mode="brand_group",
            product_group=group_obj,
            sort_by=body.sort_by,
            target_barcode=body.exclude_barcode,
            target_ingredients_text=body.target_ingredients_text,
            target_quantity_value=(
                group_obj.target_pack_value if group_obj else None
            ),
            target_quantity_unit=(group_obj.expected_unit if group_obj else None),
            comparison_basis=body.comparison_basis,
            target_nutrition=body.target_nutrition,
            limit=limit,
        )

    if not body.category_tag:
        raise AppError(
            status_code=400,
            code="CATEGORY_OR_GROUP_REQUIRED",
            message="Karşılaştırma için kategori etiketi veya ürün grubu anahtarı gereklidir.",
        )

    candidates = await product_store.list_candidates_for_category(body.category_tag)
    candidates = await _enrich_category_candidates_from_off(
        category_tag=body.category_tag,
        candidates=candidates,
        exclude_barcode=body.exclude_barcode,
        comparison_basis=body.comparison_basis,
        off_client=off_client,
        product_store=product_store,
    )
    return find_alternatives(
        category_tag=body.category_tag,
        candidates=candidates,
        restrictions=body.restrictions,
        dictionary=dictionary,
        comparison_mode="category",
        sort_by=body.sort_by,
        target_barcode=body.exclude_barcode,
        target_ingredients_text=body.target_ingredients_text,
        comparison_basis=body.comparison_basis,
        target_nutrition=body.target_nutrition,
        limit=limit,
    )


async def _compute_barcode_alternatives(
    *,
    barcode: str,
    body: AlternativesRequest,
    limit: int,
    off_client: OpenFoodFactsClient,
    product_store: ProductCatalogStore,
    dictionary: IngredientDictionary,
) -> AlternativesResponse:
    cleaned = normalize_barcode(barcode)
    if cleaned is None:
        raise AppError(
            status_code=400,
            code="INVALID_BARCODE",
            message="Geçersiz barkod biçimi. 8 ile 14 hane arasında rakam girin.",
        )

    target = await product_store.get_by_barcode(cleaned)
    if target is None:
        target = await off_client.fetch_product(cleaned)

    explicit_category = (
        body.category_tag.strip().lower()
        if body.category_tag and body.category_tag.strip()
        else None
    )
    explicit_group = body.product_group_key
    effective_group_key = explicit_group or (
        None if explicit_category else target.product_group_key
    )

    comparison_mode: ComparisonMode = "category"
    product_group: ProductGroupOut | None = None
    category_tag = explicit_category or target.category_tag
    candidates = []

    # 2 Kademeli Eşleştirme: önce aynı ürün grubu (marka bazlı), yoksa genel kategori
    if effective_group_key:
        group_candidates = await product_store.list_candidates_for_group(
            effective_group_key
        )
        other_brands = [c for c in group_candidates if c.barcode != target.barcode]
        if other_brands or explicit_group is not None:
            comparison_mode = "brand_group"
            product_group = await product_store.get_product_group(effective_group_key)
            candidates = group_candidates
            if product_group and not category_tag:
                category_tag = product_group.parent_category_tag

    comparison_basis = resolve_product_comparison_basis(target)
    target_nutrition = next(
        (n for n in target.nutrition if n.basis == comparison_basis),
        None,
    )

    if comparison_mode == "category":
        candidates = await product_store.list_candidates_for_category(category_tag)
        candidates = await _enrich_category_candidates_from_off(
            category_tag=category_tag,
            candidates=candidates,
            exclude_barcode=target.barcode,
            comparison_basis=comparison_basis,
            off_client=off_client,
            product_store=product_store,
        )

    return find_alternatives(
        category_tag=category_tag,
        candidates=candidates,
        restrictions=body.restrictions,
        dictionary=dictionary,
        comparison_mode=comparison_mode,
        product_group=product_group,
        sort_by=body.sort_by,
        target_barcode=target.barcode,
        target_name=target.name,
        target_brand=target.brand,
        target_ingredients_text=target.ingredients_text,
        target_quantity_value=(target.quantity.value if target.quantity else None),
        target_quantity_unit=(target.quantity.unit if target.quantity else None),
        comparison_basis=comparison_basis,
        target_nutrition=target_nutrition,
        limit=limit,
    )


async def _enrich_category_candidates_from_off(
    *,
    category_tag: str | None,
    candidates: list,
    exclude_barcode: str | None,
    comparison_basis: str | None,
    off_client: OpenFoodFactsClient,
    product_store: ProductCatalogStore,
    min_existing_candidates: int = 3,
) -> list:
    """Supabase/yerel aynı-birimli aday havuzu zayıfsa (< 3) canlı OFF Türkiye'den çeker."""
    if not category_tag:
        return candidates

    other_count = sum(
        1
        for c in candidates
        if (not exclude_barcode or c.barcode != exclude_barcode)
        and (
            comparison_basis is None
            or resolve_product_comparison_basis(c) == comparison_basis
        )
    )
    if other_count >= min_existing_candidates:
        return candidates

    off_items = await off_client.search_by_category(category_tag, limit=12)
    if not off_items:
        return candidates

    await product_store.cache_off_products(off_items)

    merged_by_barcode = {c.barcode: c for c in candidates}
    for item in off_items:
        if item.barcode not in merged_by_barcode:
            merged_by_barcode[item.barcode] = item
    return list(merged_by_barcode.values())
