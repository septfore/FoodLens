"""Open Food Facts API v2 istemcisi, önbellek ve hız sınırı koruyucusu.

Politika gereklilikleri:
- Her istekte tanımlayıcı `User-Agent` başlığı gönderilir.
- Yalnızca gereken alanlar (`fields`) istenir.
- Tekrarlı barkod ve kategori sorguları bellek önbelleğinden döner.
- Barkod okuma (`12 istek/dk`) ve dinamik kategori araması (`8 istek/dk`)
  birbirinin kotasını tüketmeyecek şekilde ayrı hız sınırı pencereleri kullanır.
"""

from __future__ import annotations

import asyncio
from collections import deque
from dataclasses import dataclass, field
from datetime import datetime, timezone
import logging
import re
import time
from typing import Any, Callable, Literal

import httpx

from app.config import Settings
from app.errors import AppError
from app.schemas.product import ProductResponse
from app.services.category_detector import canonicalize_category_tag
from app.services.off_normalizer import normalize_barcode, normalize_off_product

logger = logging.getLogger(__name__)

_SAFE_SEARCH_TAG_RE = re.compile(r"^[a-z0-9:_-]{2,80}$")

OffCategorySearchStatus = Literal[
    "ok",
    "cached",
    "timeout",
    "http_error",
    "rate_limited",
    "invalid_response",
    "disabled",
]


@dataclass(frozen=True)
class OffCategorySearchResult:
    """OFF canlı kategori aramasının iç telemetri ve sonuç nesnesi."""

    products: list[ProductResponse] = field(default_factory=list)
    status: OffCategorySearchStatus = "ok"
    category_tag: str = ""
    country: str = ""
    raw_count: int = 0
    usable_count: int = 0
    dropped_no_ingredients: int = 0
    dropped_no_nutrition: int = 0
    latency_ms: int = 0
    is_warmup: bool = False

OFF_REQUESTED_FIELDS = ",".join(
    [
        "product_name",
        "product_name_tr",
        "brands",
        "quantity",
        "product_quantity",
        "product_quantity_unit",
        "categories_tags",
        "ingredients_text_tr",
        "ingredients_text",
        "ingredients_text_en",
        "allergens_tags",
        "traces_tags",
        "nutriments",
        "nutrition_data_per",
        "serving_size",
        "nutriscore_grade",
        "nova_group",
        "states_tags",
        "last_modified_t",
    ]
)


class OpenFoodFactsClient:
    """Open Food Facts'ten ürün ve kategori adayı sorgulayan servis."""

    def __init__(
        self,
        settings: Settings,
        *,
        transport: httpx.AsyncBaseTransport | None = None,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self._base_url = settings.off_base_url.rstrip("/")
        self._user_agent = settings.off_user_agent
        self._timeout = settings.off_timeout_seconds
        self._cache_ttl = settings.off_cache_ttl_seconds
        self._max_rpm = settings.off_max_requests_per_minute

        self._live_search_enabled = settings.off_live_category_search_enabled
        self._search_timeout = settings.off_search_timeout_seconds
        self._search_cache_ttl = settings.off_search_cache_ttl_seconds
        self._search_max_rpm = settings.off_search_max_requests_per_minute
        self._background_warmup_enabled = settings.off_background_warmup_enabled
        self._background_warmup_timeout = settings.off_background_warmup_timeout_seconds

        self._transport = transport
        self._clock = clock

        self._cache: dict[str, tuple[float, ProductResponse]] = {}
        self._request_timestamps: deque[float] = deque()

        self._search_cache: dict[str, tuple[float, list[ProductResponse]]] = {}
        self._search_request_timestamps: deque[float] = deque()

        # Arka plan kategori ısıtma durumu ve dahili gözlemlenebilirlik sayaçları
        self._in_flight_warmups: set[str] = set()
        self._warmup_tasks: set[asyncio.Task[Any]] = set()
        self._search_metrics: dict[str, int] = {
            "total_requests": 0,
            "cache_hits": 0,
            "ok_count": 0,
            "empty_ok_count": 0,
            "timeout_count": 0,
            "http_error_count": 0,
            "rate_limited_count": 0,
            "invalid_response_count": 0,
            "warmup_scheduled_count": 0,
            "warmup_succeeded_count": 0,
            "warmup_failed_count": 0,
        }
        self._empty_or_failed_by_category: dict[str, int] = {}
        self._recent_search_events: deque[dict[str, Any]] = deque(maxlen=30)

    def clear_cache(self) -> None:
        self._cache.clear()
        self._request_timestamps.clear()
        self._search_cache.clear()
        self._search_request_timestamps.clear()
        self._in_flight_warmups.clear()
        for key in self._search_metrics:
            self._search_metrics[key] = 0
        self._empty_or_failed_by_category.clear()
        self._recent_search_events.clear()

    def get_search_metrics(self) -> dict[str, Any]:
        """Yalnızca yönetici/iç izleme amaçlı OFF arama telemetrisi özeti döner."""
        return {
            "live_search_enabled": self._live_search_enabled,
            "background_warmup_enabled": self._background_warmup_enabled,
            "search_timeout_seconds": self._search_timeout,
            "background_warmup_timeout_seconds": self._background_warmup_timeout,
            "counters": dict(self._search_metrics),
            "in_flight_warmups": sorted(self._in_flight_warmups),
            "empty_or_failed_by_category": dict(
                sorted(
                    self._empty_or_failed_by_category.items(),
                    key=lambda kv: (-kv[1], kv[0]),
                )[:20]
            ),
            "recent_events": list(self._recent_search_events),
        }

    async def fetch_product(self, raw_barcode: str) -> ProductResponse:
        barcode = normalize_barcode(raw_barcode)
        if barcode is None:
            raise AppError(
                status_code=400,
                code="INVALID_BARCODE",
                message="Geçersiz barkod biçimi. 8 ile 14 hane arasında rakam girin.",
            )

        now = self._clock()
        cached_entry = self._cache.get(barcode)
        if cached_entry is not None:
            expires_at, product = cached_entry
            if now < expires_at:
                return product.model_copy(update={"cached": True})
            del self._cache[barcode]

        self._enforce_rate_limit(now)

        url = f"{self._base_url}/api/v2/product/{barcode}"
        headers = {
            "User-Agent": self._user_agent,
            "Accept": "application/json",
        }
        params = {"fields": OFF_REQUESTED_FIELDS}

        try:
            async with httpx.AsyncClient(
                timeout=self._timeout,
                transport=self._transport,
            ) as client:
                response = await client.get(url, headers=headers, params=params)
        except httpx.TimeoutException as exc:
            raise AppError(
                status_code=503,
                code="OFF_TIMEOUT",
                message=(
                    "Open Food Facts zamanında yanıt vermedi. "
                    "Etiketi fotoğraflayarak devam edebilirsiniz."
                ),
                suggested_action="SCAN_LABEL",
            ) from exc
        except httpx.HTTPError as exc:
            raise AppError(
                status_code=503,
                code="OFF_UNAVAILABLE",
                message=(
                    "Open Food Facts servisine şu an ulaşılamıyor. "
                    "Etiketi fotoğraflayarak devam edebilirsiniz."
                ),
                suggested_action="SCAN_LABEL",
            ) from exc

        if response.status_code == 404:
            raise AppError(
                status_code=404,
                code="PRODUCT_NOT_FOUND",
                message="Ürün Open Food Facts veritabanında bulunamadı.",
                suggested_action="SCAN_LABEL",
            )

        if response.status_code in (429, 503):
            raise AppError(
                status_code=503,
                code="OFF_RATE_LIMITED",
                message=(
                    "Open Food Facts şu an yoğun. Biraz sonra tekrar deneyin "
                    "veya etiketi fotoğraflayın."
                ),
                suggested_action="SCAN_LABEL",
            )

        if response.status_code >= 400:
            raise AppError(
                status_code=502,
                code="OFF_UPSTREAM_ERROR",
                message="Open Food Facts servisinden beklenmeyen bir hata alındı.",
                suggested_action="SCAN_LABEL",
            )

        try:
            payload = response.json()
        except ValueError as exc:
            raise AppError(
                status_code=502,
                code="OFF_INVALID_RESPONSE",
                message="Open Food Facts yanıtı okunamadı.",
                suggested_action="SCAN_LABEL",
            ) from exc

        if (
            not isinstance(payload, dict)
            or payload.get("status") == 0
            or not isinstance(payload.get("product"), dict)
        ):
            raise AppError(
                status_code=404,
                code="PRODUCT_NOT_FOUND",
                message="Ürün Open Food Facts veritabanında bulunamadı.",
                suggested_action="SCAN_LABEL",
            )

        product = normalize_off_product(
            barcode,
            payload["product"],
            cached=False,
        )
        self._cache[barcode] = (self._clock() + self._cache_ttl, product)
        return product

    async def search_by_category(
        self,
        category_tag: str | None,
        *,
        limit: int = 12,
        country: str = "turkey",
    ) -> list[ProductResponse]:
        """Verilen OFF kategorisindeki gerçek ürünleri izole kota + önbellekle çeker.

        Ağ hatası, zaman aşımı veya hız sınırında asla hata fırlatmaz; boş liste
        dönerek eldeki yerel/Supabase adaylarıyla güvenli devam edilmesini sağlar.
        """
        result = await self.search_by_category_detailed(
            category_tag,
            limit=limit,
            country=country,
        )
        return list(result.products)

    async def search_by_category_detailed(
        self,
        category_tag: str | None,
        *,
        limit: int = 12,
        country: str = "turkey",
        timeout_override: float | None = None,
        is_warmup: bool = False,
        bypass_cache: bool = False,
    ) -> OffCategorySearchResult:
        """OFF kategori aramasını anonim API uyumlu sorgu ve yapılandırılmış telemetri ile çalıştırır.

        Not: Open Food Facts `/api/v2/search` anonim çağrılarda `sort_by` veya
        `states_tags` parametreleriyle HTTP 503 (hesap zorunlu) döndüğü için
        yalnızca anonim olarak izinli standart parametreler gönderilir; OFF
        varsayılan olarak zaten popüler ürünleri öne sıralar.
        """
        country_clean = (country or "").strip().lower()
        country_label = country_clean or "global"

        if not self._live_search_enabled or not category_tag:
            return OffCategorySearchResult(
                status="disabled",
                category_tag=(category_tag or "").strip().lower(),
                country=country_label,
                is_warmup=is_warmup,
            )

        cleaned = category_tag.strip().lower()
        if not _SAFE_SEARCH_TAG_RE.fullmatch(cleaned):
            return OffCategorySearchResult(
                status="disabled",
                category_tag=cleaned,
                country=country_label,
                is_warmup=is_warmup,
            )

        slug = cleaned.removeprefix("en:")
        if ":" in slug:
            # Yalnızca standart İngilizce OFF taksonomi etiketleriyle arama yapılır
            return OffCategorySearchResult(
                status="disabled",
                category_tag=cleaned,
                country=country_label,
                is_warmup=is_warmup,
            )

        canonical_query_tag = f"en:{slug}"
        now = self._clock()
        cache_key = f"{country_label}:{slug}"
        if not bypass_cache:
            cached_entry = self._search_cache.get(cache_key)
            if cached_entry is not None:
                expires_at, products = cached_entry
                if now < expires_at:
                    self._search_metrics["cache_hits"] += 1
                    sliced = list(products[:limit])
                    return OffCategorySearchResult(
                        products=sliced,
                        status="cached",
                        category_tag=canonical_query_tag,
                        country=country_label,
                        raw_count=len(sliced),
                        usable_count=len(sliced),
                        is_warmup=is_warmup,
                    )
                del self._search_cache[cache_key]

        self._search_metrics["total_requests"] += 1
        started_at = self._clock()

        if not self._consume_search_rate_slot(now):
            result = OffCategorySearchResult(
                status="rate_limited",
                category_tag=canonical_query_tag,
                country=country_label,
                is_warmup=is_warmup,
            )
            self._record_search_outcome(result)
            return result

        url = f"{self._base_url}/api/v2/search"
        headers = {
            "User-Agent": self._user_agent,
            "Accept": "application/json",
        }
        params: dict[str, str] = {
            "categories_tags_en": slug,
            "page_size": str(max(12, min(limit * 2, 24))),
            "fields": f"code,{OFF_REQUESTED_FIELDS}",
        }
        if country_clean:
            params["countries_tags_en"] = country_clean

        effective_timeout = (
            timeout_override
            if timeout_override is not None and timeout_override > 0
            else self._search_timeout
        )

        try:
            async with httpx.AsyncClient(
                timeout=effective_timeout,
                transport=self._transport,
            ) as client:
                response = await client.get(url, headers=headers, params=params)
        except httpx.TimeoutException:
            result = OffCategorySearchResult(
                status="timeout",
                category_tag=canonical_query_tag,
                country=country_label,
                latency_ms=self._elapsed_ms(started_at),
                is_warmup=is_warmup,
            )
            self._record_search_outcome(result)
            return result
        except httpx.HTTPError:
            result = OffCategorySearchResult(
                status="http_error",
                category_tag=canonical_query_tag,
                country=country_label,
                latency_ms=self._elapsed_ms(started_at),
                is_warmup=is_warmup,
            )
            self._record_search_outcome(result)
            return result

        if response.status_code != 200:
            result = OffCategorySearchResult(
                status="http_error",
                category_tag=canonical_query_tag,
                country=country_label,
                latency_ms=self._elapsed_ms(started_at),
                is_warmup=is_warmup,
            )
            self._record_search_outcome(result, http_status=response.status_code)
            return result

        try:
            payload = response.json()
        except ValueError:
            result = OffCategorySearchResult(
                status="invalid_response",
                category_tag=canonical_query_tag,
                country=country_label,
                latency_ms=self._elapsed_ms(started_at),
                is_warmup=is_warmup,
            )
            self._record_search_outcome(result)
            return result

        raw_products = payload.get("products")
        if not isinstance(raw_products, list):
            result = OffCategorySearchResult(
                status="invalid_response",
                category_tag=canonical_query_tag,
                country=country_label,
                latency_ms=self._elapsed_ms(started_at),
                is_warmup=is_warmup,
            )
            self._record_search_outcome(result)
            return result

        normalized: list[ProductResponse] = []
        seen_barcodes: set[str] = set()
        dropped_no_ingredients = 0
        dropped_no_nutrition = 0

        for raw in raw_products:
            if not isinstance(raw, dict):
                continue
            barcode = normalize_barcode(str(raw.get("code") or ""))
            if not barcode or barcode in seen_barcodes:
                continue
            seen_barcodes.add(barcode)

            product = normalize_off_product(barcode, raw, cached=False)
            if not product.ingredients_text:
                dropped_no_ingredients += 1
                continue
            if not product.nutrition:
                dropped_no_nutrition += 1
                continue

            # OFF bu ürünü `canonical_query_tag` (ör. en:peanut-butters) sorgusuyla
            # döndürdüğü için, alt etiket (`en:pure-peanut-butters`) ya da aşırı genel
            # etiket (`en:groceries`, `en:nut-butters`) yerine aranan kanonik etiketi
            # sakla ki Supabase önbelleği bir sonraki aramada ürünü kayıpsız bulsun.
            if product.category_tag != canonical_query_tag:
                canonical_tag = canonicalize_category_tag(
                    canonical_query_tag,
                    product.category_tags,
                    fallback_tag=canonical_query_tag,
                )
                product = product.model_copy(
                    update={"category_tag": canonical_tag or canonical_query_tag}
                )

            normalized.append(product)
            if len(normalized) >= limit:
                break

        # Yalnızca temiz HTTP 200 yanıtları önbelleğe alınır; boş yanıt kısa (60 sn) tutulur.
        ttl = self._search_cache_ttl if normalized else min(60, self._search_cache_ttl)
        self._search_cache[cache_key] = (self._clock() + ttl, normalized)

        result = OffCategorySearchResult(
            products=list(normalized),
            status="ok",
            category_tag=canonical_query_tag,
            country=country_label,
            raw_count=len(raw_products),
            usable_count=len(normalized),
            dropped_no_ingredients=dropped_no_ingredients,
            dropped_no_nutrition=dropped_no_nutrition,
            latency_ms=self._elapsed_ms(started_at),
            is_warmup=is_warmup,
        )
        self._record_search_outcome(result)
        return result

    def schedule_category_warmup(
        self,
        category_tag: str | None,
        *,
        product_store: Any,
    ) -> bool:
        """Zaman aşımına düşen kategoriyi kullanıcıyı bekletmeden arka planda ısıtır.

        Kategori başına tekil (deduplicated) çalışır; kullanıcıya teknik hata
        yansıtmadan bir sonraki istek için Supabase/yerel önbelleği doldurur.
        """
        if (
            not self._background_warmup_enabled
            or not self._live_search_enabled
            or not category_tag
        ):
            return False

        cleaned = category_tag.strip().lower()
        if not _SAFE_SEARCH_TAG_RE.fullmatch(cleaned):
            return False
        slug = cleaned.removeprefix("en:")
        if ":" in slug:
            return False
        canonical = f"en:{slug}"

        if canonical in self._in_flight_warmups:
            return False

        try:
            loop = asyncio.get_running_loop()
        except RuntimeError:
            return False

        self._in_flight_warmups.add(canonical)
        self._search_metrics["warmup_scheduled_count"] += 1

        async def _run_warmup() -> None:
            cached_total = 0
            try:
                tr_res = await self.search_by_category_detailed(
                    canonical,
                    limit=12,
                    country="turkey",
                    timeout_override=self._background_warmup_timeout,
                    is_warmup=True,
                    bypass_cache=True,
                )
                items = list(tr_res.products)
                if not items and tr_res.status == "ok":
                    global_res = await self.search_by_category_detailed(
                        canonical,
                        limit=12,
                        country="",
                        timeout_override=self._background_warmup_timeout,
                        is_warmup=True,
                        bypass_cache=True,
                    )
                    items = list(global_res.products)

                if items:
                    await product_store.cache_off_products(items)
                    cached_total = len(items)
                    self._search_metrics["warmup_succeeded_count"] += 1
                    logger.info(
                        "off_category_warmup category=%s status=ok cached=%d",
                        canonical,
                        cached_total,
                    )
                else:
                    self._search_metrics["warmup_failed_count"] += 1
                    logger.warning(
                        "off_category_warmup category=%s status=empty_or_failed",
                        canonical,
                    )
            except asyncio.CancelledError:
                return
            except Exception as exc:  # pragma: no cover - savunmacı arka plan koruması
                self._search_metrics["warmup_failed_count"] += 1
                logger.warning(
                    "off_category_warmup category=%s status=error detail=%s",
                    canonical,
                    exc,
                )
            finally:
                self._in_flight_warmups.discard(canonical)

        task = loop.create_task(_run_warmup())
        self._warmup_tasks.add(task)
        task.add_done_callback(self._warmup_tasks.discard)
        return True

    def _elapsed_ms(self, started_at: float) -> int:
        return max(0, int((self._clock() - started_at) * 1000))

    def _record_search_outcome(
        self,
        result: OffCategorySearchResult,
        *,
        http_status: int | None = None,
    ) -> None:
        if result.status == "ok":
            self._search_metrics["ok_count"] += 1
            if result.usable_count == 0:
                self._search_metrics["empty_ok_count"] += 1
                self._empty_or_failed_by_category[result.category_tag] = (
                    self._empty_or_failed_by_category.get(result.category_tag, 0) + 1
                )
        elif result.status == "timeout":
            self._search_metrics["timeout_count"] += 1
            self._empty_or_failed_by_category[result.category_tag] = (
                self._empty_or_failed_by_category.get(result.category_tag, 0) + 1
            )
        elif result.status == "http_error":
            self._search_metrics["http_error_count"] += 1
            self._empty_or_failed_by_category[result.category_tag] = (
                self._empty_or_failed_by_category.get(result.category_tag, 0) + 1
            )
        elif result.status == "rate_limited":
            self._search_metrics["rate_limited_count"] += 1
        elif result.status == "invalid_response":
            self._search_metrics["invalid_response_count"] += 1

        event: dict[str, Any] = {
            "timestamp": datetime.now(timezone.utc)
            .isoformat()
            .replace("+00:00", "Z"),
            "category_tag": result.category_tag,
            "country": result.country,
            "status": result.status,
            "raw_count": result.raw_count,
            "usable_count": result.usable_count,
            "dropped_no_ingredients": result.dropped_no_ingredients,
            "dropped_no_nutrition": result.dropped_no_nutrition,
            "latency_ms": result.latency_ms,
            "is_warmup": result.is_warmup,
        }
        if http_status is not None:
            event["http_status"] = http_status
        self._recent_search_events.append(event)

        log_fn = (
            logger.info
            if result.status == "ok" and result.usable_count > 0
            else logger.warning
        )
        log_fn(
            "off_category_search category=%s country=%s status=%s raw=%d usable=%d "
            "dropped_ingredients=%d dropped_nutrition=%d latency_ms=%d warmup=%s%s",
            result.category_tag,
            result.country,
            result.status,
            result.raw_count,
            result.usable_count,
            result.dropped_no_ingredients,
            result.dropped_no_nutrition,
            result.latency_ms,
            result.is_warmup,
            f" http_status={http_status}" if http_status is not None else "",
        )

    def _consume_search_rate_slot(self, now: float) -> bool:
        if self._search_max_rpm <= 0:
            return True
        window_start = now - 60.0
        while (
            self._search_request_timestamps
            and self._search_request_timestamps[0] < window_start
        ):
            self._search_request_timestamps.popleft()
        if len(self._search_request_timestamps) >= self._search_max_rpm:
            return False
        self._search_request_timestamps.append(now)
        return True

    def _enforce_rate_limit(self, now: float) -> None:
        window_start = now - 60.0
        while self._request_timestamps and self._request_timestamps[0] < window_start:
            self._request_timestamps.popleft()

        if len(self._request_timestamps) >= self._max_rpm:
            raise AppError(
                status_code=429,
                code="RATE_LIMITED",
                message=(
                    "Çok sık barkod sorgusu yapıldı. Lütfen biraz bekleyin "
                    "veya etiketi fotoğraflayın."
                ),
                suggested_action="SCAN_LABEL",
            )
        self._request_timestamps.append(now)
