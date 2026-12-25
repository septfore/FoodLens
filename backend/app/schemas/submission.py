"""Eksik ürün moderasyon kuyruğu (`product_submissions`) ve yönetici onay şemaları."""

from __future__ import annotations

from typing import Literal
from pydantic import BaseModel, Field

from app.schemas.alternative import ProductContributionRequest

SubmissionStatus = Literal["pending", "approved", "rejected"]
PrecheckRecommendation = Literal["ready_for_review", "needs_attention"]


class SubmissionPrecheckOut(BaseModel):
    """Gönderilen ürün için deterministik tutarlılık + isteğe bağlı Gemini ön-kontrol raporu."""

    recommendation: PrecheckRecommendation = "ready_for_review"
    is_macro_consistent: bool = True
    warnings_tr: list[str] = Field(default_factory=list)
    unknown_ingredients: list[str] = Field(default_factory=list)
    detected_allergens: list[str] = Field(default_factory=list)
    additive_count: int = 0
    existing_in_catalog: bool = False
    existing_source: str | None = None
    ai_status: Literal["used", "skipped", "failed"] = "skipped"
    ai_summary_tr: str | None = None
    ai_flags: list[str] = Field(default_factory=list)


class ProductSubmissionOut(BaseModel):
    """Moderasyon kuyruğundaki tek bir ürün gönderimi."""

    id: str
    barcode: str
    status: SubmissionStatus
    payload: ProductContributionRequest
    precheck: SubmissionPrecheckOut
    reviewer_note: str | None = None
    submitted_at: str
    reviewed_at: str | None = None


class SubmissionReviewRequest(BaseModel):
    """Yönetici onay veya red kararıyla birlikte isteğe bağlı not."""

    reviewer_note: str | None = Field(default=None, max_length=500)


class SubmissionListResponse(BaseModel):
    submissions: list[ProductSubmissionOut] = Field(default_factory=list)
    total: int = 0


class SubmissionReviewResponse(BaseModel):
    submission: ProductSubmissionOut
    promoted_product: dict | None = None
    saved_to_supabase: bool = False
    message_tr: str
