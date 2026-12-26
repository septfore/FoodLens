"""Gemini Vision etiket ve besin tablosu okuma (`POST /v1/ocr/extract`) şemaları.

Gizlilik kuralı: Bu şemada hiçbir kişisel profil veya kısıtlama alanı yoktur.
Yalnızca ürün paket fotoğrafı (bellekte geçici işlenir, diske kaydedilmez)
yapılandırılmış ürün adı, içindekiler ve 100 g/100 ml besin tablosuna çevrilir.
"""

from __future__ import annotations

from typing import Literal
from pydantic import BaseModel, Field

from app.schemas.product import NutritionBasis

AllowedImageMime = Literal["image/jpeg", "image/png", "image/webp"]
OcrExtractMode = Literal["full_label", "ingredients_only", "nutrition_only"]


class OcrExtractRequest(BaseModel):
    """Kırpılmış ürün paketi fotoğrafından yapılandırılmış etiket okuma isteği."""

    image_base64: str = Field(..., min_length=32, max_length=7_500_000)
    mime_type: AllowedImageMime = "image/jpeg"
    mode: OcrExtractMode = "full_label"


class OcrNutritionOut(BaseModel):
    """Fotoğraftaki besin değerleri tablosundan çıkarılan satır."""

    basis: NutritionBasis | None = None
    serving_label: str | None = None
    energy_kcal: float | None = None
    fat_g: float | None = None
    saturated_fat_g: float | None = None
    carbohydrates_g: float | None = None
    sugars_g: float | None = None
    fiber_g: float | None = None
    protein_g: float | None = None
    salt_g: float | None = None


class OcrQuantityOut(BaseModel):
    """Fotoğrafta okunan net miktar ve birim."""

    value: float | None = None
    unit: Literal["g", "ml"] | None = None
    raw: str | None = None


class OcrExtractResponse(BaseModel):
    """`POST /v1/ocr/extract` yanıtı — kullanıcı onayı öncesi düzenlenebilir çıktı."""

    engine: Literal["gemini_vision"] = "gemini_vision"
    model: str | None = None
    cached: bool = False
    barcode: str | None = None
    product_name: str | None = None
    brand: str | None = None
    ingredients_text: str | None = None
    trace_statements: list[str] = Field(default_factory=list)
    nutrition_per_100: OcrNutritionOut | None = None
    quantity: OcrQuantityOut | None = None
    macro_consistent: bool = True
    confidence_notes_tr: list[str] = Field(default_factory=list)
