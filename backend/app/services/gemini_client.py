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
import hashlib
import json
import logging
import time
from typing import Callable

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
