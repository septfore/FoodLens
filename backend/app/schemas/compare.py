"""Serbest 2 ürün yan yana karşılaştırma (`POST /v1/compare`) şemaları."""

from __future__ import annotations

from typing import Literal
from pydantic import BaseModel, Field, model_validator

from app.schemas.alternative import IngredientDiffOut, NutritionDiffOut
from app.schemas.analysis import OverallAnalysisStatus, RestrictionFindingOut
from app.schemas.product import (
    NutritionBasis,
    NutritionFactsItem,
    ProductDataQuality,
    ProductScores,
    ProductSourceInfo,
)
from app.schemas.restriction import UserRestrictionInput


class CompareItemInput(BaseModel):
    """Karşılaştırılacak tek bir ürün girdisi (barkod veya etiket/geçmiş verisi)."""

    barcode: str | None = Field(default=None, max_length=32)
    name: str | None = Field(default=None, max_length=160)
    brand: str | None = Field(default=None, max_length=120)
    ingredients_text: str | None = Field(default=None, max_length=8000)
    nutrition: NutritionFactsItem | None = None
    quantity_value: float | None = Field(default=None, gt=0, le=100000)
    quantity_unit: Literal["g", "ml"] | None = None
    source_label_tr: str | None = Field(default=None, max_length=120)

    @model_validator(mode="after")
    def _validate_has_source(self) -> "CompareItemInput":
        has_barcode = bool(self.barcode and self.barcode.strip())
        has_text = bool(self.ingredients_text and self.ingredients_text.strip())
        if not has_barcode and not has_text:
            raise ValueError(
                "Karşılaştırma için her üründe barkod veya içindekiler metni gereklidir."
            )
        return self


class CompareRequest(BaseModel):
    """Herhangi iki ürünü kullanıcının kısıtlamalarıyla yan yana kıyaslama isteği."""

    product_a: CompareItemInput
    product_b: CompareItemInput
    restrictions: list[UserRestrictionInput] = Field(
        default_factory=list,
        max_length=50,
    )


class ComparedProductSummaryOut(BaseModel):
    """Karşılaştırma tablosunda tek bir ürünün değerlendirilmiş özeti."""

    barcode: str | None = None
    name: str
    brand: str | None = None
    category_tag: str | None = None
    product_group_key: str | None = None
    quantity_value: float | None = None
    quantity_unit: str | None = None
    overall_status: OverallAnalysisStatus
    status_label_tr: str
    findings: list[RestrictionFindingOut] = Field(default_factory=list)
    unknown_ingredients: list[str] = Field(default_factory=list)
    has_cross_contamination_info: bool = False
    trace_notice_tr: str | None = None
    data_quality: ProductDataQuality
    source: ProductSourceInfo
    scores: ProductScores | None = None
    comparison_basis: NutritionBasis | None = None
    nutrition: NutritionFactsItem | None = None
    pack_label_tr: str | None = None
    pack_nutrition: NutritionFactsItem | None = None
    additive_count: int = 0
    ingredients_count: int = 0


class CompareResponse(BaseModel):
    """Serbest 2 ürün (A vs B) yan yana karşılaştırma yanıtı."""

    product_a: ComparedProductSummaryOut
    product_b: ComparedProductSummaryOut
    units_compatible: bool
    comparison_basis: NutritionBasis | None = None
    unit_compatibility_note_tr: str
    nutrition_diff_b_minus_a: NutritionDiffOut | None = None
    pack_nutrition_diff_b_minus_a: NutritionDiffOut | None = None
    ingredient_diff_b_vs_a: IngredientDiffOut | None = None
    ingredient_diff_a_vs_b: IngredientDiffOut | None = None
    disclaimer_tr: str
