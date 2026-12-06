"""Tek analiz uç noktası (`POST /v1/analyses`).

Barkod, etiket fotoğrafı (OCR sonrası onaylı metin) veya manuel metin
girdilerini aynı deterministik kural motorundan geçirir. Kullanıcının
yerel profilinden gönderilen kısıtlamalar yalnızca istek süresince bellekte
kullanılır ve sunucuda kaydedilmez.
"""

from __future__ import annotations

from datetime import datetime, timezone
import uuid

from fastapi import APIRouter, Depends

from app.errors import AppError
from app.routers.products import get_off_client
from app.schemas.analysis import (
    AiMetaOut,
    AnalysisRequest,
    AnalysisResponse,
    AnalyzedIngredientOut,
    FindingEvidenceOut,
    RestrictionFindingOut,
)
from app.schemas.product import (
    DataQualityLevel,
    ProductDataQuality,
    ProductSourceInfo,
)
from app.services.dictionary_loader import (
    RULES_VERSION,
    IngredientDictionary,
    get_ingredient_dictionary,
)
from app.services.off_client import OpenFoodFactsClient
from app.services.rule_engine import evaluate_product_ingredients

router = APIRouter(prefix="/v1/analyses", tags=["Analiz"])

DEFAULT_DISCLAIMER_TR = (
    "Bu değerlendirme ürün etiketi verisine dayanır, tıbbi teşhis veya "
    "tedavi önerisi değildir. Tüketmeden önce ürün ambalajını her zaman "
    "kontrol edin."
)


@router.post(
    "",
    response_model=AnalysisResponse,
    summary="Ürünü veya içerik metnini kullanıcının kısıtlamalarına göre analiz et",
)
async def create_analysis(
    body: AnalysisRequest,
    off_client: OpenFoodFactsClient = Depends(get_off_client),
    dictionary: IngredientDictionary = Depends(get_ingredient_dictionary),
) -> AnalysisResponse:
    now_utc = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    analysis_id = str(uuid.uuid4())

    if body.input_type == "barcode":
        if not body.barcode or not body.barcode.strip():
            raise AppError(
                status_code=400,
                code="BARCODE_REQUIRED",
                message="Barkod analizi için barkod numarası gereklidir.",
            )

        product = await off_client.fetch_product(body.barcode)
        evaluation = evaluate_product_ingredients(
            ingredients_text=product.ingredients_text,
            restrictions=body.restrictions,
            dictionary=dictionary,
            declared_allergens=product.declared_allergens,
            text_confirmed_by_user=True,
            source_text_label_tr="Open Food Facts etiket metni",
        )

        merged_issues = _dedupe_preserve_order(
            [*product.data_quality.issues, *evaluation.quality_issues]
        )
        ingredient_quality = product.data_quality.ingredients
        if evaluation.unknown_ingredients and ingredient_quality == "sufficient":
            ingredient_quality = "partial"

        data_quality = ProductDataQuality(
            ingredients=ingredient_quality,
            nutrition=product.data_quality.nutrition,
            issues=merged_issues,
        )

        return _to_response(
            analysis_id=analysis_id,
            product_name=product.name,
            brand=product.brand,
            barcode=product.barcode,
            input_type="barcode",
            evaluation=evaluation,
            nutrition=product.nutrition,
            scores=product.scores,
            data_quality=data_quality,
            source=product.source,
            created_at_utc=now_utc,
        )

    # Manuel veya etiket fotoğrafı (OCR sonrası metin) analizi
    if not body.ingredients_text or not body.ingredients_text.strip():
        raise AppError(
            status_code=400,
            code="EMPTY_INGREDIENTS",
            message="Analiz için içindekiler metni boş bırakılamaz.",
        )

    source_label = (
        "Etiket Fotoğrafı (Onaylı Metin)"
        if body.input_type == "label_photo" and body.text_confirmed_by_user
        else "Etiket Fotoğrafı (Onaylanmamış Metin)"
        if body.input_type == "label_photo"
        else "Manuel Giriş"
    )

    evaluation = evaluate_product_ingredients(
        ingredients_text=body.ingredients_text,
        restrictions=body.restrictions,
        dictionary=dictionary,
        declared_allergens=[],
        text_confirmed_by_user=body.text_confirmed_by_user,
        source_text_label_tr=source_label,
    )

    ingredient_quality: DataQualityLevel
    if not evaluation.ingredients:
        ingredient_quality = "insufficient"
    elif evaluation.unknown_ingredients or not body.text_confirmed_by_user:
        ingredient_quality = "partial"
    else:
        ingredient_quality = "sufficient"

    issues = _dedupe_preserve_order(
        [
            *evaluation.quality_issues,
            "Besin değerleri bu giriş yönteminde yer almıyor.",
        ]
    )

    product_name = (
        body.product_name.strip()
        if body.product_name and body.product_name.strip()
        else (
            "Etiket Analizi"
            if body.input_type == "label_photo"
            else "Manuel İçerik Analizi"
        )
    )

    return _to_response(
        analysis_id=analysis_id,
        product_name=product_name,
        brand=None,
        barcode=body.barcode.strip() if body.barcode and body.barcode.strip() else None,
        input_type=body.input_type,
        evaluation=evaluation,
        nutrition=[],
        scores=None,
        data_quality=ProductDataQuality(
            ingredients=ingredient_quality,
            nutrition="insufficient",
            issues=issues,
        ),
        source=ProductSourceInfo(
            type="user_label",
            label_tr=source_label,
            verification="unverified",
            attribution="Kullanıcı tarafından girilen/onaylanan etiket metnine dayanır.",
        ),
        created_at_utc=now_utc,
    )


def _to_response(
    *,
    analysis_id: str,
    product_name: str,
    brand: str | None,
    barcode: str | None,
    input_type: str,
    evaluation,
    nutrition,
    scores,
    data_quality: ProductDataQuality,
    source: ProductSourceInfo,
    created_at_utc: str,
) -> AnalysisResponse:
    return AnalysisResponse(
        analysis_id=analysis_id,
        product_name=product_name,
        brand=brand,
        barcode=barcode,
        input_type=input_type,  # type: ignore[arg-type]
        overall_status=evaluation.overall_status,  # type: ignore[arg-type]
        status_label_tr=evaluation.status_label_tr,
        restriction_findings=[
            RestrictionFindingOut(
                restriction_code=f.restriction_code,
                restriction_name_tr=f.restriction_name_tr,
                kind=f.kind,  # type: ignore[arg-type]
                status=f.status,  # type: ignore[arg-type]
                evidence=[
                    FindingEvidenceOut(
                        matched_text=ev.matched_text,
                        source_label_tr=ev.source_label_tr,
                        rule_label_tr=ev.rule_label_tr,
                        ingredient_key=ev.ingredient_key,
                        match_method=ev.match_method,
                    )
                    for ev in f.evidence
                ],
            )
            for f in evaluation.findings
        ],
        ingredients=[
            AnalyzedIngredientOut(
                raw_text=ing.raw_text,
                canonical_key=ing.canonical_key,
                recognized=ing.recognized,
                function_category_tr=ing.function_category_tr,
                explanation_tr=ing.explanation_tr,
                match_method=ing.match_method,
            )
            for ing in evaluation.ingredients
        ],
        unknown_ingredients=evaluation.unknown_ingredients,
        has_cross_contamination_info=evaluation.has_cross_contamination_info,
        trace_notice_tr=evaluation.trace_notice_tr,
        nutrition=nutrition,
        scores=scores,
        data_quality=data_quality,
        source=source,
        ai=AiMetaOut(status="skipped", reason="deterministic_rule_engine"),
        rules_version=RULES_VERSION,
        created_at_utc=created_at_utc,
        disclaimer_tr=DEFAULT_DISCLAIMER_TR,
    )


def _dedupe_preserve_order(items: list[str]) -> list[str]:
    seen: set[str] = set()
    result: list[str] = []
    for item in items:
        if item not in seen:
            seen.add(item)
            result.append(item)
    return result
