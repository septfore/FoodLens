"""Serbest 2 ürün yan yana karşılaştırma uç noktası (`POST /v1/compare`)."""

from __future__ import annotations

from fastapi import APIRouter, Depends, Header, Request

from app.errors import AppError
from app.routers.entitlements import (
    extract_client_ip,
    get_optional_authenticated_user,
    get_quota_service,
)
from app.routers.products import get_off_client
from app.schemas.compare import CompareItemInput, CompareRequest, CompareResponse
from app.schemas.product import (
    ProductQuantity,
    ProductResponse,
    ProductSourceInfo,
)
from app.services.auth_verifier import AuthenticatedUser
from app.services.compare_service import compare_two_products
from app.services.dictionary_loader import (
    IngredientDictionary,
    get_ingredient_dictionary,
)
from app.services.off_client import OpenFoodFactsClient
from app.services.off_normalizer import normalize_barcode
from app.services.product_store import (
    ProductCatalogStore,
    compute_product_data_quality,
    get_product_store,
)
from app.services.quota_service import QuotaService

router = APIRouter(tags=["Karşılaştırma"])


@router.post(
    "/v1/compare",
    response_model=CompareResponse,
    summary="Herhangi iki ürünü (barkod veya etiket metni) yan yana karşılaştır",
)
async def compare_products(
    body: CompareRequest,
    request: Request,
    x_guest_id: str | None = Header(default=None, alias="X-Guest-Id"),
    user: AuthenticatedUser | None = Depends(get_optional_authenticated_user),
    quota_service: QuotaService = Depends(get_quota_service),
    off_client: OpenFoodFactsClient = Depends(get_off_client),
    product_store: ProductCatalogStore = Depends(get_product_store),
    dictionary: IngredientDictionary = Depends(get_ingredient_dictionary),
) -> CompareResponse:
    client_ip = extract_client_ip(request)
    await quota_service.ensure_smart_quota_available(
        feature="compare",
        user=user,
        guest_id=x_guest_id,
        client_ip=client_ip,
    )
    resolved_a = await _resolve_item(
        body.product_a,
        slot_label="Ürün A",
        off_client=off_client,
        product_store=product_store,
    )
    resolved_b = await _resolve_item(
        body.product_b,
        slot_label="Ürün B",
        off_client=off_client,
        product_store=product_store,
    )
    response = compare_two_products(
        product_a=resolved_a,
        product_b=resolved_b,
        restrictions=body.restrictions,
        dictionary=dictionary,
    )
    await quota_service.record_smart_usage(
        feature="compare",
        user=user,
        guest_id=x_guest_id,
        client_ip=client_ip,
    )
    return response


async def _resolve_item(
    item: CompareItemInput,
    *,
    slot_label: str,
    off_client: OpenFoodFactsClient,
    product_store: ProductCatalogStore,
) -> ProductResponse:
    raw_barcode = (item.barcode or "").strip()
    if raw_barcode:
        cleaned = normalize_barcode(raw_barcode)
        if cleaned is None:
            raise AppError(
                status_code=400,
                code="INVALID_BARCODE",
                message=(
                    f"{slot_label} için geçersiz barkod biçimi. "
                    "8 ile 14 hane arasında rakam girin."
                ),
            )

        stored = await product_store.get_by_barcode(cleaned)
        if stored is not None and stored.source.type == "curated":
            return stored

        try:
            fetched = await off_client.fetch_product(cleaned)
        except AppError:
            if stored is not None:
                return stored
            if item.ingredients_text and item.ingredients_text.strip():
                return _build_inline_product(item, slot_label=slot_label, barcode=cleaned)
            raise

        if not fetched.cached:
            await product_store.save_product(fetched, persist_remote=True)
        return fetched

    return _build_inline_product(item, slot_label=slot_label, barcode=None)


def _build_inline_product(
    item: CompareItemInput,
    *,
    slot_label: str,
    barcode: str | None,
) -> ProductResponse:
    nutrition_list = [item.nutrition] if item.nutrition is not None else []
    unit = item.quantity_unit
    if unit is None and item.nutrition is not None:
        if item.nutrition.basis == "per_100ml":
            unit = "ml"
        elif item.nutrition.basis == "per_100g":
            unit = "g"

    quantity = (
        ProductQuantity(
            value=item.quantity_value,
            unit=unit,
            raw=(
                f"{item.quantity_value:g} {unit}"
                if item.quantity_value is not None and unit is not None
                else unit
            ),
        )
        if (item.quantity_value is not None or unit is not None)
        else None
    )
    quality = compute_product_data_quality(
        ingredients_text=item.ingredients_text,
        nutrition=nutrition_list,
        quantity=quantity,
    )
    source_label = (item.source_label_tr or "").strip() or "Etiket / Geçmiş Analizi"

    return ProductResponse(
        barcode=barcode or f"inline:{slot_label.lower().replace(' ', '_')}",
        name=(item.name or "").strip() or slot_label,
        brand=(item.brand or "").strip() or None,
        category_tag=None,
        product_group_key=None,
        quantity=quantity,
        ingredients_text=(item.ingredients_text or "").strip() or None,
        ingredients_lang="tr",
        declared_allergens=[],
        nutrition=nutrition_list,
        scores=None,
        data_quality=quality,
        source=ProductSourceInfo(
            type="user_label",
            label_tr=source_label,
            verification="unverified",
            attribution="Kullanıcı analizinden / etiket metninden alındı.",
        ),
        cached=False,
    )
