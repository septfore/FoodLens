"""Alternatif ürün karşılaştırması, marka grupları ve ürün/besin katkısı şemaları."""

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
_GROUP_KEY_PATTERN = re.compile(r"^[a-z0-9_-]{2,64}$")

SortByOption = Literal[
    "nutriscore",
    "fat",
    "sugars",
    "protein",
    "salt",
    "additives",
]
ComparisonMode = Literal["brand_group", "category"]


def _validate_category_tag(value: str | None) -> str | None:
    if value is None:
        return None
    cleaned = value.strip().lower()
    if not cleaned:
        return None
    if not _CATEGORY_TAG_PATTERN.fullmatch(cleaned):
        raise ValueError("Geçersiz kategori etiketi biçimi.")
    return cleaned


def _validate_group_key(value: str | None) -> str | None:
    if value is None:
        return None
    cleaned = value.strip().lower()
    if not cleaned:
        return None
    if not _GROUP_KEY_PATTERN.fullmatch(cleaned):
        raise ValueError("Geçersiz ürün grubu anahtarı biçimi.")
    return cleaned


class ProductGroupOut(BaseModel):
    """Marka bazlı birebir aynı ürün karşılaştırma grubu."""

    key: str
    name_tr: str
    parent_category_tag: str
    expected_unit: Literal["g", "ml"]
    target_pack_value: float | None = None
    pack_tolerance_pct: float = 25.0


class AlternativesRequest(BaseModel):
    """Barkod bazlı alternatif / marka karşılaştırma isteği."""

    restrictions: list[UserRestrictionInput] = Field(
        default_factory=list,
        max_length=50,
    )
    category_tag: str | None = Field(default=None, max_length=80)
    product_group_key: str | None = Field(default=None, max_length=64)
    sort_by: SortByOption = "nutriscore"

    @field_validator("category_tag")
    @classmethod
    def _check_category_tag(cls, value: str | None) -> str | None:
        return _validate_category_tag(value)

    @field_validator("product_group_key")
    @classmethod
    def _check_group_key(cls, value: str | None) -> str | None:
        return _validate_group_key(value)


class CategoryAlternativesRequest(BaseModel):
    """Barkodsuz analizler için marka grubu veya kategori bazlı karşılaştırma isteği."""

    category_tag: str | None = Field(default=None, max_length=80)
    product_group_key: str | None = Field(default=None, max_length=64)
    target_name: str | None = Field(default=None, max_length=200)
    comparison_basis: Literal["per_100g", "per_100ml"] | None = None
    target_nutrition: NutritionFactsItem | None = None
    target_ingredients_text: str | None = Field(default=None, max_length=4000)
    exclude_barcode: str | None = Field(default=None, max_length=32)
    sort_by: SortByOption = "nutriscore"
    restrictions: list[UserRestrictionInput] = Field(
        default_factory=list,
        max_length=50,
    )

    @field_validator("category_tag")
    @classmethod
    def _check_category_tag(cls, value: str | None) -> str | None:
        return _validate_category_tag(value)

    @field_validator("product_group_key")
    @classmethod
    def _check_group_key(cls, value: str | None) -> str | None:
        return _validate_group_key(value)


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


class IngredientDiffOut(BaseModel):
    """Hedef ve aday marka arasındaki deterministik içerik ve katkı (E-kod) farkı."""

    absent_in_candidate_tr: list[str] = Field(default_factory=list)
    extra_in_candidate_tr: list[str] = Field(default_factory=list)
    additive_count_target: int = 0
    additive_count_candidate: int = 0
    highlights_tr: list[str] = Field(default_factory=list)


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
    product_group_key: str | None = None
    quantity_value: float | None = None
    quantity_unit: str | None = None
    status_for_user: Literal["NO_CONFLICT_FOUND"] = "NO_CONFLICT_FOUND"
    data_quality: ProductDataQuality
    nutrition: NutritionFactsItem | None = None
    nutrition_diff: NutritionDiffOut | None = None
    pack_label_tr: str | None = None
    pack_nutrition: NutritionFactsItem | None = None
    pack_nutrition_diff: NutritionDiffOut | None = None
    additive_count: int = 0
    ingredient_diff: IngredientDiffOut | None = None
    scores: ProductScores | None = None
    source: ProductSourceInfo
    has_cross_contamination_info: bool = False
    notes_tr: list[str] = Field(default_factory=list)


class AlternativesResponse(BaseModel):
    comparison_mode: ComparisonMode = "category"
    product_group: ProductGroupOut | None = None
    sort_by: SortByOption = "nutriscore"
    target_barcode: str | None = None
    target_name: str | None = None
    target_brand: str | None = None
    target_nutrition: NutritionFactsItem | None = None
    target_pack_label_tr: str | None = None
    target_pack_nutrition: NutritionFactsItem | None = None
    target_additive_count: int | None = None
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
    product_group_key: str | None = Field(default=None, max_length=64)
    product_group_name_tr: str | None = Field(default=None, max_length=100)
    quantity_value: float | None = Field(default=None, gt=0, le=100000)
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

    @field_validator("category_tag")
    @classmethod
    def _check_category_tag(cls, value: str) -> str:
        validated = _validate_category_tag(value)
        if not validated:
            raise ValueError("Kategori etiketi zorunludur.")
        return validated

    @field_validator("product_group_key")
    @classmethod
    def _check_group_key(cls, value: str | None) -> str | None:
        return _validate_group_key(value)


class ProductContributionResponse(BaseModel):
    product: dict
    saved_to_supabase: bool
    message_tr: str
    submission_id: str | None = None
    moderation_status: Literal["pending", "approved"] = "pending"
    precheck: dict | None = None
