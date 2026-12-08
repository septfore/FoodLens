"""Alternatif ürün önerisi ve kategori listesi uç noktaları (Aşama 9)."""

from __future__ import annotations

from fastapi import APIRouter, Depends, Query

from app.errors import AppError
from app.routers.products import get_off_client
from app.schemas.alternative import (
    AlternativesRequest,
    AlternativesResponse,
    CategoryAlternativesRequest,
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
    "/v1/products/{barcode}/alternatives",
    response_model=AlternativesResponse,
    summary="Barkodlu ürün için kısıtlamasız alternatif karşılaştırması getir",
)
async def get_product_alternatives(
    barcode: str,
    limit: int = Query(default=5, ge=1, le=20),
    off_client: OpenFoodFactsClient = Depends(get_off_client),
    product_store: ProductCatalogStore = Depends(get_product_store),
    dictionary: IngredientDictionary = Depends(get_ingredient_dictionary),
) -> AlternativesResponse:
    return await _compute_barcode_alternatives(
        barcode=barcode,
        body=AlternativesRequest(),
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
    summary="Kategoriye göre (barkodsuz etiket analizleri dahil) filtrelenmiş alternatifler",
)
async def post_category_alternatives(
    body: CategoryAlternativesRequest,
    limit: int = Query(default=5, ge=1, le=20),
    product_store: ProductCatalogStore = Depends(get_product_store),
    dictionary: IngredientDictionary = Depends(get_ingredient_dictionary),
) -> AlternativesResponse:
    candidates = await product_store.list_candidates_for_category(body.category_tag)
    return find_alternatives(
        category_tag=body.category_tag,
        candidates=candidates,
        restrictions=body.restrictions,
        dictionary=dictionary,
        target_barcode=body.exclude_barcode,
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

    category_tag = (
        body.category_tag.strip().lower()
        if body.category_tag and body.category_tag.strip()
        else target.category_tag
    )
    comparison_basis = resolve_product_comparison_basis(target)
    target_nutrition = next(
        (n for n in target.nutrition if n.basis == comparison_basis),
        None,
    )
    candidates = await product_store.list_candidates_for_category(category_tag)

    return find_alternatives(
        category_tag=category_tag,
        candidates=candidates,
        restrictions=body.restrictions,
        dictionary=dictionary,
        target_barcode=target.barcode,
        target_name=target.name,
        comparison_basis=comparison_basis,
        target_nutrition=target_nutrition,
        limit=limit,
    )
