"""Open Food Facts API v2 istemcisi, önbellek ve hız sınırı koruyucusu.

Politika gereklilikleri:
- Her istekte tanımlayıcı `User-Agent` başlığı gönderilir.
- Yalnızca gereken alanlar (`fields`) istenir.
- Tekrarlı barkod ve kategori sorguları bellek önbelleğinden döner.
- Barkod okuma (`12 istek/dk`) ve dinamik kategori araması (`8 istek/dk`)
  birbirinin kotasını tüketmeyecek şekilde ayrı hız sınırı pencereleri kullanır.
"""

from __future__ import annotations

from collections import deque
import logging
import re
import time
from typing import Callable

import httpx

from app.config import Settings
from app.errors import AppError
from app.schemas.product import ProductResponse
from app.services.off_normalizer import normalize_barcode, normalize_off_product

logger = logging.getLogger(__name__)

_SAFE_SEARCH_TAG_RE = re.compile(r"^[a-z0-9:_-]{2,80}$")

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

        self._transport = transport
        self._clock = clock

        self._cache: dict[str, tuple[float, ProductResponse]] = {}
        self._request_timestamps: deque[float] = deque()

        self._search_cache: dict[str, tuple[float, list[ProductResponse]]] = {}
        self._search_request_timestamps: deque[float] = deque()

    def clear_cache(self) -> None:
        self._cache.clear()
        self._request_timestamps.clear()
        self._search_cache.clear()
        self._search_request_timestamps.clear()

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
        if not self._live_search_enabled or not category_tag:
            return []

        cleaned = category_tag.strip().lower()
        if not _SAFE_SEARCH_TAG_RE.fullmatch(cleaned):
            return []

        slug = cleaned.removeprefix("en:")
        if ":" in slug:
            # Yalnızca standart İngilizce OFF taksonomi etiketleriyle arama yapılır
            return []

        now = self._clock()
        cache_key = f"{country}:{slug}"
        cached_entry = self._search_cache.get(cache_key)
        if cached_entry is not None:
            expires_at, products = cached_entry
            if now < expires_at:
                return list(products[:limit])
            del self._search_cache[cache_key]

        if not self._consume_search_rate_slot(now):
            logger.info("OFF kategori arama kotası dolu; canlı arama atlandı (%s).", slug)
            return []

        url = f"{self._base_url}/api/v2/search"
        headers = {
            "User-Agent": self._user_agent,
            "Accept": "application/json",
        }
        params: dict[str, str] = {
            "categories_tags_en": slug,
            "page_size": str(max(6, min(limit * 2, 24))),
            "fields": f"code,{OFF_REQUESTED_FIELDS}",
        }
        if country:
            params["countries_tags_en"] = country

        try:
            async with httpx.AsyncClient(
                timeout=self._search_timeout,
                transport=self._transport,
            ) as client:
                response = await client.get(url, headers=headers, params=params)
        except (httpx.TimeoutException, httpx.HTTPError) as exc:
            logger.warning("OFF canlı kategori araması atlandı (%s): %s", slug, exc)
            return []

        if response.status_code != 200:
            logger.warning(
                "OFF canlı kategori araması HTTP %s döndü (%s).",
                response.status_code,
                slug,
            )
            return []

        try:
            payload = response.json()
        except ValueError:
            return []

        raw_products = payload.get("products")
        if not isinstance(raw_products, list):
            return []

        normalized: list[ProductResponse] = []
        seen_barcodes: set[str] = set()
        for raw in raw_products:
            if not isinstance(raw, dict):
                continue
            barcode = normalize_barcode(str(raw.get("code") or ""))
            if not barcode or barcode in seen_barcodes:
                continue
            seen_barcodes.add(barcode)

            product = normalize_off_product(barcode, raw, cached=False)
            if not product.ingredients_text or not product.nutrition:
                continue
            if not product.category_tag:
                product = product.model_copy(update={"category_tag": f"en:{slug}"})
            normalized.append(product)
            if len(normalized) >= limit:
                break

        ttl = self._search_cache_ttl if normalized else min(300, self._search_cache_ttl)
        self._search_cache[cache_key] = (self._clock() + ttl, normalized)
        return list(normalized)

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
