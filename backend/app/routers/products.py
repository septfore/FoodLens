"""Ürün sorgulama (`GET /v1/products/{barcode}`) ve moderasyon kuyruğuna ürün katkısı (`POST /v1/products`)."""

from __future__ import annotations

from functools import lru_cache

from fastapi import APIRouter, Depends

from app.config import get_settings
from app.errors import AppError
from app.schemas.alternative import (
    ProductContributionRequest,
    ProductContributionResponse,
)
from app.schemas.product import ProductResponse
from app.services.dictionary_loader import (
    IngredientDictionary,
    get_ingredient_dictionary,
)
from app.services.gemini_client import GeminiClient
from app.services.off_client import OpenFoodFactsClient
from app.services.off_normalizer import normalize_barcode
from app.services.product_store import ProductCatalogStore, get_product_store
from app.services.submission_precheck import run_submission_precheck
from app.services.submission_store import (
    SubmissionStore,
    build_product_from_contribution,
    get_submission_store,
)

router = APIRouter(prefix="/v1/products", tags=["Ürünler"])


@lru_cache
def get_off_client() -> OpenFoodFactsClient:
    """Paylaşılan (önbellekli) OpenFoodFactsClient örneğini döner."""
    return OpenFoodFactsClient(get_settings())


@lru_cache(maxsize=1)
def get_submission_gemini_client() -> GeminiClient:
    """Moderasyon ön-kontrolü için paylaşılan Gemini istemcisi."""
    return GeminiClient(get_settings())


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
    summary="Eksik ürün ve besin değerlerini moderasyon kuyruğuna (`pending`) gönder",
)
async def contribute_product(
    body: ProductContributionRequest,
    product_store: ProductCatalogStore = Depends(get_product_store),
    submission_store: SubmissionStore = Depends(get_submission_store),
    dictionary: IngredientDictionary = Depends(get_ingredient_dictionary),
    gemini_client: GeminiClient = Depends(get_submission_gemini_client),
) -> ProductContributionResponse:
    cleaned = normalize_barcode(body.barcode)
    if cleaned is None:
        raise AppError(
            status_code=400,
            code="INVALID_BARCODE",
            message="Geçersiz barkod biçimi. 8 ile 14 hane arasında rakam girin.",
        )

    precheck = await run_submission_precheck(
        cleaned_barcode=cleaned,
        body=body,
        dictionary=dictionary,
        product_store=product_store,
        gemini_client=gemini_client,
    )
    submission, saved_remote = await submission_store.create(
        cleaned_barcode=cleaned,
        payload=body,
        precheck=precheck,
    )
    preview_product = build_product_from_contribution(
        cleaned_barcode=cleaned,
        body=body,
        approved_curated=False,
    )

    msg = (
        "Ürün öneriniz inceleme kuyruğuna alındı. Kendi cihazınızda hemen analiz "
        "edebilirsiniz; yönetici onayından sonra ortak kataloğa eklenecektir."
        if saved_remote
        else "Ürün öneriniz yerel inceleme kuyruğuna alındı (Supabase erişilemedi). "
        "Kendi cihazınızda hemen analiz edebilirsiniz."
    )
    return ProductContributionResponse(
        product=preview_product.model_dump(),
        saved_to_supabase=saved_remote,
        submission_id=submission.id,
        moderation_status="pending",
        precheck=precheck.model_dump(),
        message_tr=msg,
    )
