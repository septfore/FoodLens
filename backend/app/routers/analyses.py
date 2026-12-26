"""Tek analiz uç noktası (`POST /v1/analyses`).

Barkod, etiket fotoğrafı (OCR sonrası onaylı metin) veya manuel metin
girdilerini aynı deterministik kural motorundan geçirir. Kullanıcının
yerel profilinden gönderilen kısıtlamalar yalnızca istek süresince bellekte
kullanılır ve sunucuda kaydedilmez.
"""

from __future__ import annotations

from datetime import datetime, timezone
from functools import lru_cache
import uuid

from fastapi import APIRouter, Depends

from app.config import get_settings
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
from app.services.ai_validator import (
    merge_ai_into_evaluation,
    validate_gemini_output,
)
from app.services.category_detector import detect_product_category
from app.services.dictionary_loader import (
    RULES_VERSION,
    IngredientDictionary,
    get_ingredient_dictionary,
)
from app.services.gemini_client import GeminiClient
from app.services.off_client import OpenFoodFactsClient
from app.services.off_normalizer import normalize_barcode
from app.services.product_store import ProductCatalogStore, get_product_store
from app.services.rule_engine import EngineEvaluation, evaluate_product_ingredients

router = APIRouter(prefix="/v1/analyses", tags=["Analiz"])


@lru_cache(maxsize=1)
def get_gemini_client() -> GeminiClient:
    """FastAPI bağımlılığı: önbellekli Gemini istemcisi."""
    return GeminiClient(get_settings())


def _should_invoke_gemini(
    *,
    input_type: str,
    ingredients_text: str | None,
    deterministic: EngineEvaluation,
) -> tuple[bool, str]:
    """Gemini'nin yalnızca gerçekten ihtiyaç duyulduğunda çağrılmasını belirler."""
    if not ingredients_text or not ingredients_text.strip():
        return False, "empty_ingredients_text"
    if deterministic.unknown_ingredients:
        return True, "unknown_ingredients_present"
    if not deterministic.ingredients:
        return True, "no_deterministic_segments"
    if (
        input_type == "label_photo"
        and len(deterministic.ingredients) == 1
        and len(ingredients_text.strip()) > 60
    ):
        return True, "unsplit_ocr_block"
    return False, "deterministic_parse_complete"


async def _maybe_enhance_with_gemini(
    *,
    input_type: str,
    ingredients_text: str | None,
    deterministic: EngineEvaluation,
    restrictions,
    dictionary: IngredientDictionary,
    gemini_client: GeminiClient,
) -> tuple[EngineEvaluation, AiMetaOut]:
    should_call, skip_reason = _should_invoke_gemini(
        input_type=input_type,
        ingredients_text=ingredients_text,
        deterministic=deterministic,
    )
    if not should_call or not ingredients_text:
        return deterministic, AiMetaOut(status="skipped", reason=skip_reason)

    canonical_catalog = [
        (key, entry.name_tr)
        for key, entry in sorted(dictionary.ingredients.items())
    ]
    ai_res = await gemini_client.parse_ingredients(
        ingredients_text=ingredients_text,
        canonical_catalog=canonical_catalog,
    )
    if ai_res.status != "used" or ai_res.output is None:
        return deterministic, AiMetaOut(
            status=ai_res.status,  # type: ignore[arg-type]
            reason=ai_res.reason,
            model=ai_res.model,
            cached=ai_res.cached,
        )

    validated = validate_gemini_output(
        ai_output=ai_res.output,
        original_input=ingredients_text,
        dictionary=dictionary,
    )
    if (
        not validated.accepted_ingredients
        and not validated.accepted_trace_statements
        and not validated.accepted_unreadable_segments
        and validated.rejected_ungrounded_count > 0
    ):
        return deterministic, AiMetaOut(
            status="failed",
            reason="gemini_ungrounded_output",
            model=ai_res.model,
            cached=ai_res.cached,
        )

    merged = merge_ai_into_evaluation(
        deterministic=deterministic,
        validated_ai=validated,
        restrictions=restrictions,
        dictionary=dictionary,
    )
    return merged, AiMetaOut(
        status="used",
        reason=ai_res.reason,
        model=ai_res.model,
        cached=ai_res.cached,
    )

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
    product_store: ProductCatalogStore = Depends(get_product_store),
    dictionary: IngredientDictionary = Depends(get_ingredient_dictionary),
    gemini_client: GeminiClient = Depends(get_gemini_client),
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

        cleaned_barcode = normalize_barcode(body.barcode)
        stored_product = (
            await product_store.get_by_barcode(cleaned_barcode)
            if cleaned_barcode is not None
            else None
        )
        if stored_product is not None and stored_product.source.type == "curated":
            product = stored_product
        else:
            try:
                product = await off_client.fetch_product(body.barcode)
            except AppError:
                if stored_product is not None:
                    product = stored_product
                else:
                    raise

        deterministic = evaluate_product_ingredients(
            ingredients_text=product.ingredients_text,
            restrictions=body.restrictions,
            dictionary=dictionary,
            declared_allergens=product.declared_allergens,
            text_confirmed_by_user=True,
            source_text_label_tr=(
                product.source.label_tr
                if product.source.type == "curated"
                else "Open Food Facts etiket metni"
            ),
        )
        evaluation, ai_meta = await _maybe_enhance_with_gemini(
            input_type="barcode",
            ingredients_text=product.ingredients_text,
            deterministic=deterministic,
            restrictions=body.restrictions,
            dictionary=dictionary,
            gemini_client=gemini_client,
        )

        merged_issues = _dedupe_preserve_order(
            [*product.data_quality.issues, *evaluation.quality_issues]
        )
        ingredient_quality = product.data_quality.ingredients
        has_ai_only_match = any(
            ing.match_method == "ai" for ing in evaluation.ingredients
        )
        if (
            evaluation.unknown_ingredients or has_ai_only_match
        ) and ingredient_quality == "sufficient":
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
            category_tag=product.category_tag,
            product_group_key=product.product_group_key,
            input_type="barcode",
            evaluation=evaluation,
            ai_meta=ai_meta,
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

    deterministic = evaluate_product_ingredients(
        ingredients_text=body.ingredients_text,
        restrictions=body.restrictions,
        dictionary=dictionary,
        declared_allergens=[],
        text_confirmed_by_user=body.text_confirmed_by_user,
        source_text_label_tr=source_label,
    )
    evaluation, ai_meta = await _maybe_enhance_with_gemini(
        input_type=body.input_type,
        ingredients_text=body.ingredients_text,
        deterministic=deterministic,
        restrictions=body.restrictions,
        dictionary=dictionary,
        gemini_client=gemini_client,
    )

    has_ai_only_match = any(
        ing.match_method == "ai" for ing in evaluation.ingredients
    )
    ingredient_quality: DataQualityLevel
    if not evaluation.ingredients:
        ingredient_quality = "insufficient"
    elif (
        evaluation.unknown_ingredients
        or has_ai_only_match
        or not body.text_confirmed_by_user
    ):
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
        else _build_fallback_product_name(
            input_type=body.input_type,
            evaluation=evaluation,
        )
    )

    detected_cat = detect_product_category(
        product_name=product_name,
        ingredients_text=body.ingredients_text,
    )

    return _to_response(
        analysis_id=analysis_id,
        product_name=product_name,
        brand=None,
        barcode=body.barcode.strip() if body.barcode and body.barcode.strip() else None,
        category_tag=detected_cat.category_tag if detected_cat else None,
        product_group_key=None,
        input_type=body.input_type,
        evaluation=evaluation,
        ai_meta=ai_meta,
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
    category_tag: str | None,
    product_group_key: str | None,
    input_type: str,
    evaluation,
    ai_meta: AiMetaOut,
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
        category_tag=category_tag,
        product_group_key=product_group_key,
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
        ai=ai_meta,
        rules_version=RULES_VERSION,
        created_at_utc=created_at_utc,
        disclaimer_tr=DEFAULT_DISCLAIMER_TR,
    )


def _build_fallback_product_name(
    *,
    input_type: str,
    evaluation: EngineEvaluation,
) -> str:
    """Ürün adı girilmediğinde geçmişte ayırt edilebilir kısa bir başlık üretir."""
    prefix = "Etiket" if input_type == "label_photo" else "Manuel"
    highlights: list[str] = []
    for ing in evaluation.ingredients:
        cleaned = ing.raw_text.strip(" .;,:")
        if not cleaned:
            continue
        if cleaned not in highlights:
            highlights.append(cleaned)
        if len(highlights) == 2:
            break
    if highlights:
        summary = ", ".join(highlights)
        if len(summary) > 36:
            summary = f"{summary[:33].rstrip()}..."
        return f"{prefix}: {summary}"
    return "Etiket Analizi" if input_type == "label_photo" else "Manuel İçerik Analizi"


def _dedupe_preserve_order(items: list[str]) -> list[str]:
    seen: set[str] = set()
    result: list[str] = []
    for item in items:
        if item not in seen:
            seen.add(item)
            result.append(item)
    return result
