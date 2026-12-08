"""Gemini yapılandırılmış etiket ayrıştırma çıktı şemaları (Aşama 7).

Güvenlik ve rol daraltma ilkeleri:
- Şemada serbest metin 'açıklama', 'sağlık etkisi', 'güvenli mi' gibi alanlar
  bilinçli olarak YOKTUR.
- `extra="forbid"` ile beklenmedik/uydurma alanlar doğrudan reddedilir.
- Tüm içerik açıklamaları yalnızca kendi doğrulanmış sözlüğümüzden gelir;
  Gemini yalnızca ham etiket parçalarını mevcut sözlük anahtarlarına eşler.
"""

from __future__ import annotations

from typing import Literal
from pydantic import BaseModel, ConfigDict, Field

GeminiFunctionCategory = Literal[
    "grain",
    "dairy",
    "nut_seed",
    "protein",
    "oil_fat",
    "sweetener",
    "emulsifier",
    "preservative",
    "colorant",
    "thickener",
    "raising_agent",
    "acidity_regulator",
    "antioxidant",
    "flavoring",
    "fruit_veg",
    "salt_mineral",
    "other",
    "unknown",
]

GEMINI_FUNCTION_CATEGORIES: tuple[str, ...] = (
    "grain",
    "dairy",
    "nut_seed",
    "protein",
    "oil_fat",
    "sweetener",
    "emulsifier",
    "preservative",
    "colorant",
    "thickener",
    "raising_agent",
    "acidity_regulator",
    "antioxidant",
    "flavoring",
    "fruit_veg",
    "salt_mineral",
    "other",
    "unknown",
)

GeminiLanguage = Literal["tr", "en", "mixed", "other"]


class GeminiIngredientItem(BaseModel):
    """Gemini'nin etiket metninden çıkardığı tekil içerik önerisi."""

    model_config = ConfigDict(extra="forbid")

    source_text: str = Field(..., min_length=1, max_length=200)
    canonical_key: str | None = Field(default=None, max_length=80)
    normalized_name_tr: str = Field(..., min_length=1, max_length=150)
    e_number: str | None = Field(default=None, max_length=16)
    function_category: GeminiFunctionCategory = "other"
    percent: float | None = Field(default=None, ge=0.0, le=100.0)


class GeminiParseOutput(BaseModel):
    """Gemini REST API'sinden beklenen sıkı JSON çıktı sözleşmesi."""

    model_config = ConfigDict(extra="forbid")

    ingredients: list[GeminiIngredientItem] = Field(
        default_factory=list,
        max_length=120,
    )
    trace_statements: list[str] = Field(
        default_factory=list,
        max_length=20,
    )
    unreadable_segments: list[str] = Field(
        default_factory=list,
        max_length=30,
    )
    detected_language: GeminiLanguage = "tr"


# Gemini REST `generationConfig.responseSchema` tanımı (OpenAPI/Gemini üst-harf tipleri)
GEMINI_RESPONSE_SCHEMA: dict[str, object] = {
    "type": "OBJECT",
    "properties": {
        "ingredients": {
            "type": "ARRAY",
            "items": {
                "type": "OBJECT",
                "properties": {
                    "source_text": {"type": "STRING"},
                    "canonical_key": {"type": "STRING", "nullable": True},
                    "normalized_name_tr": {"type": "STRING"},
                    "e_number": {"type": "STRING", "nullable": True},
                    "function_category": {
                        "type": "STRING",
                        "enum": list(GEMINI_FUNCTION_CATEGORIES),
                    },
                    "percent": {"type": "NUMBER", "nullable": True},
                },
                "required": [
                    "source_text",
                    "normalized_name_tr",
                    "function_category",
                ],
            },
        },
        "trace_statements": {
            "type": "ARRAY",
            "items": {"type": "STRING"},
        },
        "unreadable_segments": {
            "type": "ARRAY",
            "items": {"type": "STRING"},
        },
        "detected_language": {
            "type": "STRING",
            "enum": ["tr", "en", "mixed", "other"],
        },
    },
    "required": [
        "ingredients",
        "trace_statements",
        "unreadable_segments",
        "detected_language",
    ],
}
