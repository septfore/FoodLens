"""Gemini REST API istemcisi: yapılandırılmış etiket ayrıştırma, önbellek ve kota koruyucu.

Gizlilik ve güvenilirlik ilkeleri:
- Gemini'ye YALNIZCA ürün etiket metni ve ortak sözlük anahtar kataloğu gönderilir;
  kullanıcının profili, kısıtlamaları veya sağlık bilgisi asla bu sınıfa girmez.
- API anahtarı URL parametresi yerine `x-goog-api-key` başlığıyla gönderilir ve
  asla loglanmaz.
- Metin hash önbelleği tekrarlı etiket çağrılarında kotayı korur.
- Geçici ağ/429/5xx hatalarında en fazla 1 kez yeniden dener; her türlü hata veya
  şema ihlalinde istisna fırlatmak yerine `status="failed"` döner ki analiz
  deterministik motorla kesintisiz tamamlansın.
"""

from __future__ import annotations

from collections import deque
from dataclasses import dataclass
import base64
import hashlib
import json
import logging
import time
from typing import Any, Callable

import httpx
from pydantic import ValidationError

from app.config import Settings
from app.schemas.gemini import GEMINI_RESPONSE_SCHEMA, GeminiParseOutput
from app.services.dictionary_loader import RULES_VERSION
from app.services.text_normalizer import normalize_for_match

logger = logging.getLogger(__name__)

_SYSTEM_INSTRUCTION = (
    "You are a strict food ingredient label parser for Turkish and English labels. "
    "Return ONLY valid JSON matching the provided schema. "
    "Rules:\n"
    "1. For every ingredient in the label, copy its exact literal span from the input into `source_text`. Never invent ingredients not present in the input.\n"
    "2. Set `canonical_key` ONLY to one of the exact keys in the provided catalog, or null if not clearly matching. Never invent new keys.\n"
    "3. Put any cross-contamination / trace clauses (e.g. 'eser miktarda ... icerebilir', 'may contain ...') verbatim into `trace_statements`.\n"
    "4. Put any garbled or unreadable OCR fragments verbatim into `unreadable_segments`.\n"
    "5. Do NOT give medical advice, safety ratings, or free-text health claims."
)

_PRECHECK_SYSTEM_INSTRUCTION = (
    "You are a food product data quality reviewer for a Turkish food catalog moderation queue. "
    "Return ONLY valid JSON matching the provided schema. "
    "Check whether the submitted product name, category, ingredients list, and 100g/100ml nutrition facts look plausible and self-consistent. "
    "Flag obvious spam, gibberish, mismatched category/ingredients (e.g., chocolate listed as plain milk), or extreme nutrition typos. "
    "Keep `summary_tr` concise (1-2 Turkish sentences). Never claim a product is 'safe' or 'healthy'."
)

_PRECHECK_RESPONSE_SCHEMA: dict = {
    "type": "OBJECT",
    "properties": {
        "summary_tr": {"type": "STRING"},
        "flags": {
            "type": "ARRAY",
            "items": {"type": "STRING"},
        },
    },
    "required": ["summary_tr", "flags"],
}

_VISION_OCR_SYSTEM_INSTRUCTION = (
    "You are a high-precision OCR extractor for Turkish and English food packaging labels. "
    "Return ONLY valid JSON matching the provided schema.\n"
    "Strict Rules:\n"
    "1. Copy the ingredients list verbatim into `ingredients_text`, keeping exact Turkish letters (ç, ğ, ı, İ, ö, ş, ü), percentage signs (e.g. '%65', '(%4)'), E-numbers, and parentheticals. Do NOT invent or summarize ingredients.\n"
    "2. Copy any allergen/trace warnings (e.g. 'Eser miktarda fındık içerebilir', 'Alerjen uyarısı: ...') verbatim into `trace_statements` (and keep them in `ingredients_text` if part of the block).\n"
    "3. Extract `nutrition_per_100` ONLY for values explicitly printed in the nutrition table. Set `basis` to 'per_100g' or 'per_100ml' ONLY if explicitly printed (never guess g vs ml — use null if unclear). Use decimal numbers with dot (e.g. 3.3). If only kJ is printed and kcal is absent, leave energy_kcal null rather than guessing.\n"
    "4. Extract `barcode` (8, 12, 13, or 14 digits printed directly under a real EAN/UPC barcode—never a batch/lot number or phone number), `product_name`, `brand`, `quantity_value`, and `quantity_unit` ('g' or 'ml') ONLY if explicitly visible on the photo; otherwise null.\n"
    "5. Put any glare, blur, cut-off text, or low-confidence warnings in Turkish inside `confidence_notes_tr`.\n"
    "6. NEVER give safety claims, medical advice, or health opinions."
)

_VISION_OCR_RESPONSE_SCHEMA: dict = {
    "type": "OBJECT",
    "properties": {
        "barcode": {"type": "STRING", "nullable": True},
        "product_name": {"type": "STRING", "nullable": True},
        "brand": {"type": "STRING", "nullable": True},
        "ingredients_text": {"type": "STRING", "nullable": True},
        "trace_statements": {
            "type": "ARRAY",
            "items": {"type": "STRING"},
        },
        "quantity_value": {"type": "NUMBER", "nullable": True},
        "quantity_unit": {"type": "STRING", "nullable": True},
        "quantity_raw": {"type": "STRING", "nullable": True},
        "nutrition_basis": {"type": "STRING", "nullable": True},
        "energy_kcal": {"type": "NUMBER", "nullable": True},
        "fat_g": {"type": "NUMBER", "nullable": True},
        "saturated_fat_g": {"type": "NUMBER", "nullable": True},
        "carbohydrates_g": {"type": "NUMBER", "nullable": True},
        "sugars_g": {"type": "NUMBER", "nullable": True},
        "fiber_g": {"type": "NUMBER", "nullable": True},
        "protein_g": {"type": "NUMBER", "nullable": True},
        "salt_g": {"type": "NUMBER", "nullable": True},
        "confidence_notes_tr": {
            "type": "ARRAY",
            "items": {"type": "STRING"},
        },
    },
    "required": [
        "ingredients_text",
        "trace_statements",
        "confidence_notes_tr",
    ],
}


@dataclass(frozen=True)
class GeminiVisionResult:
    status: str  # "used" | "skipped" | "failed"
    reason: str
    data: dict[str, Any] | None = None
    model: str | None = None
    cached: bool = False


@dataclass(frozen=True)
class GeminiClientResult:
    status: str  # "used" | "skipped" | "failed"
    reason: str
    output: GeminiParseOutput | None = None
    model: str | None = None
    cached: bool = False


class GeminiClient:
    """Gemini `generateContent` REST istemcisi (önbellekli, kotalı, dayanıklı)."""

    def __init__(
        self,
        settings: Settings,
        *,
        transport: httpx.AsyncBaseTransport | None = None,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self._enabled = settings.gemini_enabled
        self._api_key = settings.gemini_api_key.strip()
        self._base_url = settings.gemini_base_url.rstrip("/")
        self._model = settings.gemini_model.strip() or "gemini-3.5-flash-lite"
        self._timeout = settings.gemini_timeout_seconds
        self._cache_ttl = settings.gemini_cache_ttl_seconds
        self._max_cache_entries = settings.gemini_max_cache_entries
        self._max_rpm = settings.gemini_max_requests_per_minute
        self._max_daily = settings.gemini_max_daily_requests
        self._transport = transport
        self._clock = clock

        self._cache: dict[str, tuple[float, GeminiParseOutput]] = {}
        self._vision_cache: dict[str, tuple[float, dict[str, Any]]] = {}
        self._minute_timestamps: deque[float] = deque()
        self._daily_timestamps: deque[float] = deque()

    @property
    def is_configured(self) -> bool:
        return self._enabled and bool(self._api_key)

    @property
    def model_name(self) -> str:
        return self._model

    def clear_cache(self) -> None:
        self._cache.clear()
        self._vision_cache.clear()
        self._minute_timestamps.clear()
        self._daily_timestamps.clear()

    async def parse_ingredients(
        self,
        *,
        ingredients_text: str,
        canonical_catalog: list[tuple[str, str]],
    ) -> GeminiClientResult:
        """Etiket metnini Gemini ile yapılandırılmış JSON'a çevirir.

        Bu metodun imzasında kullanıcı kısıtlamaları veya kişisel veri yoktur;
        gizlilik ilkesi gereği Gemini'ye yalnızca etiket metni gönderilir.
        """
        if not self._enabled:
            return GeminiClientResult(
                status="skipped",
                reason="gemini_disabled",
                model=self._model,
            )
        if not self._api_key:
            return GeminiClientResult(
                status="skipped",
                reason="gemini_api_key_missing",
                model=self._model,
            )

        cleaned_text = ingredients_text.strip()
        if not cleaned_text:
            return GeminiClientResult(
                status="skipped",
                reason="empty_ingredients_text",
                model=self._model,
            )

        cache_key = self._build_cache_key(cleaned_text)
        now = self._clock()
        cached_entry = self._cache.get(cache_key)
        if cached_entry is not None:
            expires_at, cached_output = cached_entry
            if now < expires_at:
                return GeminiClientResult(
                    status="used",
                    reason="gemini_cache_hit",
                    output=cached_output,
                    model=self._model,
                    cached=True,
                )
            del self._cache[cache_key]

        if not self._try_acquire_quota(now):
            return GeminiClientResult(
                status="failed",
                reason="gemini_rate_limited",
                model=self._model,
            )

        payload = self._build_request_payload(cleaned_text, canonical_catalog)
        url = f"{self._base_url}/v1beta/models/{self._model}:generateContent"
        headers = {
            "Content-Type": "application/json",
            "x-goog-api-key": self._api_key,
        }

        last_failure_reason = "gemini_request_failed"
        for attempt in range(2):
            try:
                async with httpx.AsyncClient(
                    timeout=self._timeout,
                    transport=self._transport,
                ) as client:
                    response = await client.post(url, headers=headers, json=payload)
            except httpx.TimeoutException:
                last_failure_reason = "gemini_timeout"
                if attempt == 0:
                    continue
                return GeminiClientResult(
                    status="failed",
                    reason=last_failure_reason,
                    model=self._model,
                )
            except httpx.HTTPError:
                last_failure_reason = "gemini_network_error"
                if attempt == 0:
                    continue
                return GeminiClientResult(
                    status="failed",
                    reason=last_failure_reason,
                    model=self._model,
                )

            if response.status_code == 429 or 500 <= response.status_code < 600:
                last_failure_reason = f"gemini_http_{response.status_code}"
                if attempt == 0:
                    continue
                return GeminiClientResult(
                    status="failed",
                    reason=last_failure_reason,
                    model=self._model,
                )

            if response.status_code != 200:
                error_detail = _extract_safe_error_message(response)
                logger.warning(
                    "Gemini isteği başarısız oldu (HTTP %s%s); deterministik moda dönülüyor.",
                    response.status_code,
                    f": {error_detail}" if error_detail else "",
                )
                return GeminiClientResult(
                    status="failed",
                    reason=f"gemini_http_{response.status_code}",
                    model=self._model,
                )

            parsed, error_reason = self._extract_and_validate_response(response)
            if parsed is None:
                return GeminiClientResult(
                    status="failed",
                    reason=error_reason,
                    model=self._model,
                )

            self._store_cache(cache_key, parsed, self._clock())
            return GeminiClientResult(
                status="used",
                reason="gemini_structured_parse",
                output=parsed,
                model=self._model,
                cached=False,
            )

        return GeminiClientResult(
            status="failed",
            reason=last_failure_reason,
            model=self._model,
        )

    async def precheck_submission(
        self,
        *,
        name: str,
        brand: str | None,
        category_tag: str,
        ingredients_text: str,
        nutrition_summary: dict[str, float | None],
    ) -> tuple[str, str | None, list[str]]:
        """Moderasyon kuyruğundaki ürün önerisi için isteğe bağlı Gemini ön-kontrolü.

        Gizlilik ilkesi: Yalnızca ürün bilgileri gönderilir, kişisel veri alınmaz.
        Herhangi bir hata durumunda istisna fırlatmaz; `(status, summary_tr, flags)` döner.
        """
        if not self._enabled or not self._api_key:
            return "skipped", None, []

        if not self._try_acquire_quota(self._clock()):
            return "failed", None, []

        prompt = (
            f"Ürün adı: {name}\n"
            f"Marka: {brand or '-'}\n"
            f"Kategori: {category_tag}\n"
            f"İçindekiler: {ingredients_text[:1500]}\n"
            f"Besin (100g/100ml): {json.dumps(nutrition_summary, ensure_ascii=False)}"
        )
        generation_config: dict = {
            "responseMimeType": "application/json",
            "responseSchema": _PRECHECK_RESPONSE_SCHEMA,
            "maxOutputTokens": 512,
        }
        if self._model.startswith("gemini-3"):
            generation_config["thinkingConfig"] = {"thinkingLevel": "low"}
        else:
            generation_config["temperature"] = 0.0

        payload = {
            "systemInstruction": {
                "parts": [{"text": _PRECHECK_SYSTEM_INSTRUCTION}],
            },
            "contents": [{"role": "user", "parts": [{"text": prompt}]}],
            "generationConfig": generation_config,
        }
        url = f"{self._base_url}/v1beta/models/{self._model}:generateContent"
        headers = {
            "Content-Type": "application/json",
            "x-goog-api-key": self._api_key,
        }

        try:
            async with httpx.AsyncClient(
                timeout=min(self._timeout, 12.0),
                transport=self._transport,
            ) as client:
                response = await client.post(url, headers=headers, json=payload)
        except (httpx.TimeoutException, httpx.HTTPError):
            return "failed", None, []

        if response.status_code != 200:
            return "failed", None, []

        try:
            data = response.json()
            text_out = (
                data["candidates"][0]["content"]["parts"][0]["text"]
            )
            parsed = json.loads(text_out)
            summary_tr = str(parsed.get("summary_tr") or "").strip()[:400] or None
            raw_flags = parsed.get("flags")
            flags = (
                [str(f).strip()[:200] for f in raw_flags if str(f).strip()][:6]
                if isinstance(raw_flags, list)
                else []
            )
            return "used", summary_tr, flags
        except (ValueError, KeyError, IndexError, TypeError):
            return "failed", None, []

    async def extract_label_from_image(
        self,
        *,
        image_bytes: bytes,
        mime_type: str,
        mode: str = "full_label",
    ) -> GeminiVisionResult:
        """Kırpılmış ürün paketi fotoğrafından yapılandırılmış etiket ve besin verisi çıkarır.

        Gizlilik ilkesi: Kişisel kısıtlamalar veya kullanıcı profili asla alınmaz/gönderilmez.
        Görsel kalıcı olarak saklanmaz; yalnızca SHA-256 hash ile kısa süreli bellek önbelleği tutulur.
        """
        if not self._enabled:
            return GeminiVisionResult(
                status="skipped",
                reason="gemini_disabled",
                model=self._model,
            )
        if not self._api_key:
            return GeminiVisionResult(
                status="skipped",
                reason="gemini_api_key_missing",
                model=self._model,
            )

        digest = hashlib.sha256(image_bytes).hexdigest()
        cache_key = f"vision:{self._model}:{mode}:{digest}"
        now = self._clock()
        cached_entry = self._vision_cache.get(cache_key)
        if cached_entry is not None:
            expires_at, cached_data = cached_entry
            if now < expires_at:
                return GeminiVisionResult(
                    status="used",
                    reason="gemini_vision_cache_hit",
                    data=cached_data,
                    model=self._model,
                    cached=True,
                )
            del self._vision_cache[cache_key]

        if not self._try_acquire_quota(now):
            return GeminiVisionResult(
                status="failed",
                reason="gemini_rate_limited",
                model=self._model,
            )

        mode_instruction = {
            "ingredients_only": "Focus on extracting the exact Turkish/English ingredients list and allergen/trace warnings.",
            "nutrition_only": "Focus on extracting the 100g or 100ml nutrition facts table and net quantity.",
        }.get(
            mode,
            "Extract barcode (if clearly visible), product name, brand, net quantity, verbatim ingredients list, trace warnings, and 100g/100ml nutrition facts table from this food label photo.",
        )

        generation_config: dict[str, Any] = {
            "responseMimeType": "application/json",
            "responseSchema": _VISION_OCR_RESPONSE_SCHEMA,
            "maxOutputTokens": 1536,
        }
        if self._model.startswith("gemini-3"):
            generation_config["thinkingConfig"] = {"thinkingLevel": "low"}
        else:
            generation_config["temperature"] = 0.0

        b64_data = base64.b64encode(image_bytes).decode("ascii")
        payload = {
            "systemInstruction": {
                "parts": [{"text": _VISION_OCR_SYSTEM_INSTRUCTION}],
            },
            "contents": [
                {
                    "role": "user",
                    "parts": [
                        {"text": mode_instruction},
                        {
                            "inlineData": {
                                "mimeType": mime_type,
                                "data": b64_data,
                            }
                        },
                    ],
                }
            ],
            "generationConfig": generation_config,
        }
        url = f"{self._base_url}/v1beta/models/{self._model}:generateContent"
        headers = {
            "Content-Type": "application/json",
            "x-goog-api-key": self._api_key,
        }

        last_reason = "gemini_vision_request_failed"
        for attempt in range(2):
            try:
                async with httpx.AsyncClient(
                    timeout=max(self._timeout, 25.0),
                    transport=self._transport,
                ) as client:
                    response = await client.post(url, headers=headers, json=payload)
            except httpx.TimeoutException:
                last_reason = "gemini_vision_timeout"
                if attempt == 0:
                    continue
                return GeminiVisionResult(
                    status="failed",
                    reason=last_reason,
                    model=self._model,
                )
            except httpx.HTTPError:
                last_reason = "gemini_vision_network_error"
                if attempt == 0:
                    continue
                return GeminiVisionResult(
                    status="failed",
                    reason=last_reason,
                    model=self._model,
                )

            if response.status_code == 429 or 500 <= response.status_code < 600:
                last_reason = f"gemini_vision_http_{response.status_code}"
                if attempt == 0:
                    continue
                return GeminiVisionResult(
                    status="failed",
                    reason=last_reason,
                    model=self._model,
                )

            if response.status_code != 200:
                detail = _extract_safe_error_message(response)
                logger.warning(
                    "Gemini Vision OCR başarısız (HTTP %s%s).",
                    response.status_code,
                    f": {detail}" if detail else "",
                )
                return GeminiVisionResult(
                    status="failed",
                    reason=f"gemini_vision_http_{response.status_code}",
                    model=self._model,
                )

            try:
                resp_json = response.json()
                text_out = resp_json["candidates"][0]["content"]["parts"][0]["text"]
                parsed = json.loads(text_out)
                if not isinstance(parsed, dict):
                    raise ValueError("JSON root is not object")
            except (ValueError, KeyError, IndexError, TypeError):
                return GeminiVisionResult(
                    status="failed",
                    reason="gemini_vision_invalid_json",
                    model=self._model,
                )

            if self._cache_ttl > 0 and self._max_cache_entries > 0:
                if (
                    len(self._vision_cache) >= self._max_cache_entries
                    and cache_key not in self._vision_cache
                ):
                    oldest = next(iter(self._vision_cache))
                    del self._vision_cache[oldest]
                self._vision_cache[cache_key] = (
                    self._clock() + self._cache_ttl,
                    parsed,
                )

            return GeminiVisionResult(
                status="used",
                reason="gemini_vision_extract",
                data=parsed,
                model=self._model,
                cached=False,
            )

        return GeminiVisionResult(
            status="failed",
            reason=last_reason,
            model=self._model,
        )

    def _build_cache_key(self, text: str) -> str:
        normalized = normalize_for_match(text)
        raw = f"{self._model}:{RULES_VERSION}:{normalized}"
        return hashlib.sha256(raw.encode("utf-8")).hexdigest()

    def _store_cache(
        self,
        key: str,
        value: GeminiParseOutput,
        now: float,
    ) -> None:
        if self._cache_ttl <= 0 or self._max_cache_entries <= 0:
            return
        if len(self._cache) >= self._max_cache_entries and key not in self._cache:
            # En eski girişi çıkar
            oldest_key = next(iter(self._cache))
            del self._cache[oldest_key]
        self._cache[key] = (now + self._cache_ttl, value)

    def _try_acquire_quota(self, now: float) -> bool:
        while self._minute_timestamps and (now - self._minute_timestamps[0]) >= 60.0:
            self._minute_timestamps.popleft()
        while self._daily_timestamps and (now - self._daily_timestamps[0]) >= 86400.0:
            self._daily_timestamps.popleft()

        if len(self._minute_timestamps) >= self._max_rpm:
            return False
        if len(self._daily_timestamps) >= self._max_daily:
            return False

        self._minute_timestamps.append(now)
        self._daily_timestamps.append(now)
        return True

    def _build_request_payload(
        self,
        ingredients_text: str,
        canonical_catalog: list[tuple[str, str]],
    ) -> dict[str, object]:
        catalog_lines = ", ".join(
            f"{key} ({name_tr})" for key, name_tr in canonical_catalog
        )
        user_prompt = (
            f"Allowed canonical_key catalog:\n{catalog_lines}\n\n"
            f"Label ingredients text:\n{ingredients_text}"
        )

        generation_config: dict[str, object] = {
            "responseMimeType": "application/json",
            "responseSchema": GEMINI_RESPONSE_SCHEMA,
            "maxOutputTokens": 2048,
        }
        lower_model = self._model.lower()
        is_gemini_3_plus = any(
            marker in lower_model
            for marker in ("gemini-3", "gemini-4")
        )
        if is_gemini_3_plus:
            # Gemini 3+ modellerinde temperature=0.0 takılma/döngüye yol açabilir;
            # Google dokümantasyonu gereği varsayılan bırakılır ve thinkingLevel="LOW" kullanılır.
            generation_config["thinkingConfig"] = {"thinkingLevel": "LOW"}
        elif "2.5" in lower_model:
            generation_config["temperature"] = 0.0
            generation_config["thinkingConfig"] = {"thinkingBudget": 0}
        else:
            generation_config["temperature"] = 0.0

        return {
            "systemInstruction": {
                "parts": [{"text": _SYSTEM_INSTRUCTION}],
            },
            "contents": [
                {
                    "role": "user",
                    "parts": [{"text": user_prompt}],
                }
            ],
            "generationConfig": generation_config,
        }

    def _extract_and_validate_response(
        self,
        response: httpx.Response,
    ) -> tuple[GeminiParseOutput | None, str]:
        try:
            body = response.json()
        except ValueError:
            return None, "gemini_invalid_json"

        candidates = body.get("candidates")
        if not isinstance(candidates, list) or not candidates:
            return None, "gemini_empty_candidates"

        first = candidates[0]
        if not isinstance(first, dict):
            return None, "gemini_invalid_candidate"

        content = first.get("content")
        parts = content.get("parts") if isinstance(content, dict) else None
        if not isinstance(parts, list) or not parts:
            return None, "gemini_empty_parts"

        text_chunks = [
            part.get("text", "")
            for part in parts
            if isinstance(part, dict) and isinstance(part.get("text"), str)
        ]
        raw_text = "".join(text_chunks).strip()
        if not raw_text:
            return None, "gemini_empty_text"

        # Olası ```json ... ``` sarmalayıcılarını temizle
        if raw_text.startswith("```"):
            lines = raw_text.splitlines()
            if len(lines) >= 3 and lines[-1].strip() == "```":
                raw_text = "\n".join(lines[1:-1]).strip()

        try:
            parsed_json = json.loads(raw_text)
        except json.JSONDecodeError:
            return None, "gemini_malformed_json"

        try:
            validated = GeminiParseOutput.model_validate(parsed_json)
        except ValidationError:
            return None, "gemini_schema_validation_failed"

        return validated, "ok"


def _extract_safe_error_message(response: httpx.Response) -> str:
    """Google API hata yanıtından yalnızca kısa mesajı çıkarır (anahtar içermez)."""
    try:
        data = response.json()
    except ValueError:
        return ""
    if isinstance(data, dict):
        err = data.get("error")
        if isinstance(err, dict) and isinstance(err.get("message"), str):
            return err["message"].strip()[:200]
    return ""
