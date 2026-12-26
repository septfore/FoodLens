"""Ürün sorgulama (`GET /v1/products/{barcode}`) yanıt şemaları."""

from typing import Literal
from pydantic import BaseModel, Field

DataQualityLevel = Literal["sufficient", "partial", "insufficient"]
NutritionBasis = Literal["per_100g", "per_100ml", "per_serving"]
VerificationStatus = Literal["unverified", "curated"]


class ProductQuantity(BaseModel):
    value: float | None = None
    unit: str | None = None
    raw: str | None = None


class DeclaredAllergen(BaseModel):
    code: str
    label_tr: str
    type: Literal["contains", "traces"]
    source: str = "off_tags"


class NutritionFactsItem(BaseModel):
    basis: NutritionBasis
    serving_label: str | None = None
    energy_kcal: float | None = None
    fat_g: float | None = None
    saturated_fat_g: float | None = None
    carbohydrates_g: float | None = None
    sugars_g: float | None = None
    fiber_g: float | None = None
    protein_g: float | None = None
    salt_g: float | None = None


class ProductScores(BaseModel):
    nutriscore_grade: str | None = None
    nova_group: int | None = None
    source: str = "open_food_facts"


class ProductDataQuality(BaseModel):
    ingredients: DataQualityLevel
    nutrition: DataQualityLevel
    issues: list[str] = Field(default_factory=list)


class ProductSourceInfo(BaseModel):
    type: str
    label_tr: str
    verification: VerificationStatus
    url: str | None = None
    last_modified: str | None = None
    attribution: str


class ProductResponse(BaseModel):
    barcode: str
    name: str
    brand: str | None = None
    category_tag: str | None = None
    category_tags: list[str] = Field(default_factory=list)
    product_group_key: str | None = None
    quantity: ProductQuantity | None = None
    ingredients_text: str | None = None
    ingredients_lang: str | None = None
    declared_allergens: list[DeclaredAllergen] = Field(default_factory=list)
    nutrition: list[NutritionFactsItem] = Field(default_factory=list)
    scores: ProductScores | None = None
    data_quality: ProductDataQuality
    source: ProductSourceInfo
    cached: bool = False
