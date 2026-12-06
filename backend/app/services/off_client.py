"""Open Food Facts API v2 istemcisi, önbellek ve hız sınırı koruyucusu.

Politika gereklilikleri:
- Her istekte tanımlayıcı `User-Agent` başlığı gönderilir.
- Yalnızca gereken alanlar (`fields`) istenir.
- Tekrarlı barkod sorguları bellek önbelleğinden döner (Aşama 4'te PostgreSQL'e taşınacak).
- Dakikalık istek sınırı korunur (OFF limiti 15 istek/dk; varsayılan 12 istek/dk).
"""

from __future__ import annotations

from collections import deque
import time
from typing import Callable

import httpx

from app.config import Settings
from app.errors import AppError
from app.schemas.product import ProductResponse
from app.services.off_normalizer import normalize_barcode, normalize_off_product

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
    """Open Food Facts'ten ürün sorgulayan, önbellekleyen ve normalize eden servis."""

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
        self._transport = transport
        self._clock = clock

        self._cache: dict[str, tuple[float, ProductResponse]] = {}
        self._request_timestamps: deque[float] = deque()

    def clear_cache(self) -> None:
        self._cache.clear()
        self._request_timestamps.clear()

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
