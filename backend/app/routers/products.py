"""Ürün sorgulama (`GET /v1/products/{barcode}`) ve ortak ürün/besin katkısı (`POST /v1/products`)."""

from __future__ import annotations

from datetime import datetime, timezone
from functools import lru_cache

from fastapi import APIRouter, Depends

from app.config import get_settings
from app.errors import AppError
from app.schemas.alternative import (
    ProductContributionRequest,
    ProductContributionResponse,
    ProductGroupOut,
)
from app.schemas.product import (
    NutritionBasis,
    NutritionFactsItem,
    ProductQuantity,
    ProductResponse,
    ProductScores,
    ProductSourceInfo,
)
from app.services.off_client import OpenFoodFactsClient
from app.services.off_normalizer import normalize_barcode
from app.services.product_store import (
    ProductCatalogStore,
    compute_product_data_quality,
    get_product_store,
)

router = APIRouter(prefix="/v1/products", tags=["Ürünler"])


@lru_cache
def get_off_client() -> OpenFoodFactsClient:
    """Paylaşılan (önbellekli) OpenFoodFactsClient örneğini döner."""
    return OpenFoodFactsClient(get_settings())


@router.get(
    "/{barcode}",
    response_model=ProductResponse,
    summary="Barkod ile ürün bilgisi getir",
)
async def get_product_by_barcode(
    barcode: str,
    off_client: OpenFoodFactsClient = Depends(get_off_client),
    product_store: ProductCatalogStore = Depends(get_product_store),
) -> ProductResponse:
    cleaned = normalize_barcode(barcode)
    if cleaned is None:
        raise AppError(
            status_code=400,
            code="INVALID_BARCODE",
            message="Geçersiz barkod biçimi. 8 ile 14 hane arasında rakam girin.",
        )

    # 1. Önce ortak katalogda (Supabase / doğrulanmış küratörlü ürünler) ara
    stored = await product_store.get_by_barcode(cleaned)
    if stored is not None and stored.source.type == "curated":
        return stored

    # 2. Open Food Facts üzerinden sorgula (önbellekli)
    try:
        product = await off_client.fetch_product(cleaned)
    except AppError:
        if stored is not None:
            return stored
        raise

    # 3. Başarılı OFF ürününü ortak havuza (Supabase + yerel) kaydet (hata akışı kesmez)
    if not product.cached:
        await product_store.save_product(product, persist_remote=True)
    return product


@router.post(
    "",
    response_model=ProductContributionResponse,
    summary="Eksik ürün ve besin değerlerini ortak kataloğa ekle / güncelle",
)
async def contribute_product(
    body: ProductContributionRequest,
    product_store: ProductCatalogStore = Depends(get_product_store),
) -> ProductContributionResponse:
    cleaned = normalize_barcode(body.barcode)
    if cleaned is None:
        raise AppError(
            status_code=400,
            code="INVALID_BARCODE",
            message="Geçersiz barkod biçimi. 8 ile 14 hane arasında rakam girin.",
        )

    basis: NutritionBasis = "per_100ml" if body.quantity_unit == "ml" else "per_100g"
    has_any_nutrition = any(
        val is not None
        for val in (
            body.energy_kcal,
            body.fat_g,
            body.saturated_fat_g,
            body.carbohydrates_g,
            body.sugars_g,
            body.fiber_g,
            body.protein_g,
            body.salt_g,
        )
    )
    nutrition_list = (
        [
            NutritionFactsItem(
                basis=basis,
                energy_kcal=body.energy_kcal,
                fat_g=body.fat_g,
                saturated_fat_g=body.saturated_fat_g,
                carbohydrates_g=body.carbohydrates_g,
                sugars_g=body.sugars_g,
                fiber_g=body.fiber_g,
                protein_g=body.protein_g,
                salt_g=body.salt_g,
            )
        ]
        if has_any_nutrition
        else []
    )

    quantity = ProductQuantity(
        value=body.quantity_value,
        unit=body.quantity_unit,
        raw=(
            f"{body.quantity_value:g} {body.quantity_unit}"
            if body.quantity_value is not None
            else body.quantity_unit
        ),
    )
    quality = compute_product_data_quality(
        ingredients_text=body.ingredients_text,
        nutrition=nutrition_list,
        quantity=quantity,
    )
    scores = (
        ProductScores(
            nutriscore_grade=body.nutriscore_grade,
            nova_group=body.nova_group,
            source="curated",
        )
        if (body.nutriscore_grade is not None or body.nova_group is not None)
        else None
    )

    if body.product_group_key:
        existing_group = await product_store.get_product_group(body.product_group_key)
        if existing_group is None:
            await product_store.save_product_group(
                ProductGroupOut(
                    key=body.product_group_key,
                    name_tr=(
                        body.product_group_name_tr.strip()
                        if body.product_group_name_tr
                        and body.product_group_name_tr.strip()
                        else body.product_group_key.replace("_", " ").title()
                    ),
                    parent_category_tag=body.category_tag.strip().lower(),
                    expected_unit=body.quantity_unit,
                    target_pack_value=body.quantity_value,
                )
            )

    now_utc = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    product = ProductResponse(
        barcode=cleaned,
        name=body.name.strip(),
        brand=body.brand.strip() if body.brand and body.brand.strip() else None,
        category_tag=body.category_tag.strip().lower(),
        product_group_key=body.product_group_key,
        quantity=quantity,
        ingredients_text=body.ingredients_text.strip(),
        ingredients_lang=body.ingredients_lang,
        declared_allergens=[],
        nutrition=nutrition_list,
        scores=scores,
        data_quality=quality,
        source=ProductSourceInfo(
            type="curated",
            label_tr="FoodWise Doğrulanmış Katalog",
            verification="curated",
            last_modified=now_utc,
            attribution="Kullanıcı tarafından doğrulanıp eklenen ürün ve besin verisi.",
        ),
        cached=False,
    )

    saved_product, saved_remote = await product_store.save_product(
        product,
        persist_remote=True,
    )

    msg = (
        "Ürün ve besin değerleri ortak Supabase veritabanına kaydedildi."
        if saved_remote
        else "Ürün yerel kataloğa kaydedildi (Supabase şu an erişilemediği için oturum belleğinde tutuluyor)."
    )
    return ProductContributionResponse(
        product=saved_product.model_dump(),
        saved_to_supabase=saved_remote,
        message_tr=msg,
    )
