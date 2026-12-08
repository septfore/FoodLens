"""Alternatif ürün karşılaştırması ve ürün/besin katkısı Pydantic şemaları (Aşama 9)."""

from __future__ import annotations

import re
from typing import Literal
from pydantic import BaseModel, Field, field_validator

from app.schemas.product import (
    NutritionBasis,
    NutritionFactsItem,
    ProductDataQuality,
    ProductScores,
    ProductSourceInfo,
)
from app.schemas.restriction import UserRestrictionInput

_CATEGORY_TAG_PATTERN = re.compile(r"^[a-z0-9:_-]{2,80}$")


def _validate_category_tag(value: str | None) -> str | None:
    if value is None:
        return None
    cleaned = value.strip().lower()
    if not cleaned:
        return None
    if not _CATEGORY_TAG_PATTERN.fullmatch(cleaned):
        raise ValueError("Geçersiz kategori etiketi biçimi.")
    return cleaned


class AlternativesRequest(BaseModel):
    """Barkod bazlı alternatif sorgusu için istek gövdesi."""

    restrictions: list[UserRestrictionInput] = Field(
        default_factory=list,
        max_length=50,
    )
    category_tag: str | None = Field(default=None, max_length=80)

    @field_validator("category_tag")
    @classmethod
    def _check_category_tag(cls, value: str | None) -> str | None:
        return _validate_category_tag(value)


class CategoryAlternativesRequest(BaseModel):
    """Barkodsuz (ör. etiket fotoğrafı) analizler için kategori bazlı alternatif sorgusu."""

    category_tag: str = Field(..., min_length=2, max_length=80)
    comparison_basis: Literal["per_100g", "per_100ml"] | None = None
    target_nutrition: NutritionFactsItem | None = None
    exclude_barcode: str | None = Field(default=None, max_length=32)
    restrictions: list[UserRestrictionInput] = Field(
        default_factory=list,
        max_length=50,
    )

    @field_validator("category_tag")
    @classmethod
    def _check_category_tag(cls, value: str) -> str:
        validated = _validate_category_tag(value)
        if not validated:
            raise ValueError("Kategori etiketi zorunludur.")
        return validated


class NutritionDiffOut(BaseModel):
    """Aynı ölçü temelinde `(aday - hedef)` besin değeri farkları."""

    energy_kcal: float | None = None
    fat_g: float | None = None
    saturated_fat_g: float | None = None
    carbohydrates_g: float | None = None
    sugars_g: float | None = None
    fiber_g: float | None = None
    protein_g: float | None = None
    salt_g: float | None = None


class ExcludedCountsOut(BaseModel):
    conflict: int = 0
    trace_warning: int = 0
    uncertain: int = 0
    insufficient_data: int = 0


class AlternativeProductOut(BaseModel):
    barcode: str
    name: str
    brand: str | None = None
    category_tag: str | None = None
    status_for_user: Literal["NO_CONFLICT_FOUND"] = "NO_CONFLICT_FOUND"
    data_quality: ProductDataQuality
    nutrition: NutritionFactsItem | None = None
    nutrition_diff: NutritionDiffOut | None = None
    scores: ProductScores | None = None
    source: ProductSourceInfo
    has_cross_contamination_info: bool = False
    notes_tr: list[str] = Field(default_factory=list)


class AlternativesResponse(BaseModel):
    target_barcode: str | None = None
    target_name: str | None = None
    category_tag: str | None = None
    category_label_tr: str | None = None
    comparison_basis: NutritionBasis | None = None
    ranking_criteria_tr: str
    alternatives: list[AlternativeProductOut] = Field(default_factory=list)
    excluded_count: ExcludedCountsOut = Field(default_factory=ExcludedCountsOut)
    message_tr: str


class ProductContributionRequest(BaseModel):
    """Kullanıcının eksik ürün/besin değerlerini ortak kataloğa kaydetme isteği."""

    barcode: str = Field(..., min_length=8, max_length=20)
    name: str = Field(..., min_length=2, max_length=160)
    brand: str | None = Field(default=None, max_length=120)
    category_tag: str = Field(..., min_length=2, max_length=80)
    quantity_value: float | None = Field(default=None, gt=0, le=100000)

    @field_validator("category_tag")
    @classmethod
    def _check_category_tag(cls, value: str) -> str:
        validated = _validate_category_tag(value)
        if not validated:
            raise ValueError("Kategori etiketi zorunludur.")
        return validated
    quantity_unit: Literal["g", "ml"] = "g"
    ingredients_text: str = Field(..., min_length=2, max_length=4000)
    ingredients_lang: Literal["tr", "en"] = "tr"
    energy_kcal: float | None = Field(default=None, ge=0, le=2000)
    fat_g: float | None = Field(default=None, ge=0, le=100)
    saturated_fat_g: float | None = Field(default=None, ge=0, le=100)
    carbohydrates_g: float | None = Field(default=None, ge=0, le=100)
    sugars_g: float | None = Field(default=None, ge=0, le=100)
    fiber_g: float | None = Field(default=None, ge=0, le=100)
    protein_g: float | None = Field(default=None, ge=0, le=100)
    salt_g: float | None = Field(default=None, ge=0, le=100)
    nutriscore_grade: Literal["A", "B", "C", "D", "E"] | None = None
    nova_group: int | None = Field(default=None, ge=1, le=4)


class ProductContributionResponse(BaseModel):
    product: dict
    saved_to_supabase: bool
    message_tr: str
