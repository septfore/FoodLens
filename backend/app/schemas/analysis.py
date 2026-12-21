"""Ürün analiz isteği ve yanıtı (`POST /v1/analyses`) Pydantic şemaları."""

from typing import Literal
from pydantic import BaseModel, Field

from app.schemas.product import (
    NutritionFactsItem,
    ProductDataQuality,
    ProductScores,
    ProductSourceInfo,
)
from app.schemas.restriction import RestrictionKind, UserRestrictionInput

AnalysisInputType = Literal["barcode", "label_photo", "manual"]
OverallAnalysisStatus = Literal[
    "CONFLICT",
    "TRACE_WARNING",
    "UNCERTAIN",
    "NO_CONFLICT_FOUND",
]
AiStatusKind = Literal["used", "skipped", "failed"]


class AnalysisRequest(BaseModel):
    input_type: AnalysisInputType
    barcode: str | None = Field(default=None, max_length=32)
    product_name: str | None = Field(default=None, max_length=200)
    ingredients_text: str | None = Field(default=None, max_length=8000)
    text_confirmed_by_user: bool = True
    restrictions: list[UserRestrictionInput] = Field(
        default_factory=list,
        max_length=50,
    )


class FindingEvidenceOut(BaseModel):
    matched_text: str
    source_label_tr: str
    rule_label_tr: str
    ingredient_key: str | None = None
    match_method: str = "alias"


class RestrictionFindingOut(BaseModel):
    restriction_code: str | None = None
    restriction_name_tr: str
    kind: RestrictionKind
    status: Literal["CONFLICT", "TRACE_WARNING", "UNCERTAIN"]
    evidence: list[FindingEvidenceOut] = Field(default_factory=list)


class AnalyzedIngredientOut(BaseModel):
    raw_text: str
    canonical_key: str | None = None
    recognized: bool
    function_category_tr: str | None = None
    explanation_tr: str | None = None
    match_method: str = "alias"


class AiMetaOut(BaseModel):
    status: AiStatusKind
    reason: str
    model: str | None = None
    cached: bool = False


class AnalysisResponse(BaseModel):
    analysis_id: str
    product_name: str
    brand: str | None = None
    barcode: str | None = None
    category_tag: str | None = None
    product_group_key: str | None = None
    input_type: AnalysisInputType
    overall_status: OverallAnalysisStatus
    status_label_tr: str
    restriction_findings: list[RestrictionFindingOut] = Field(default_factory=list)
    ingredients: list[AnalyzedIngredientOut] = Field(default_factory=list)
    unknown_ingredients: list[str] = Field(default_factory=list)
    has_cross_contamination_info: bool
    trace_notice_tr: str | None = None
    nutrition: list[NutritionFactsItem] = Field(default_factory=list)
    scores: ProductScores | None = None
    data_quality: ProductDataQuality
    source: ProductSourceInfo
    ai: AiMetaOut
    rules_version: str
    created_at_utc: str
    disclaimer_tr: str
