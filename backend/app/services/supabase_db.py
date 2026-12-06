"""Supabase PostgreSQL (PostgREST) ortak veri istemcisi.

Mimari kural (Seçenek B — Gizlilik Öncelikli):
- Kişisel kullanıcı profilleri veya sağlık bilgileri bu veritabanında
  saklanmaz; yalnızca kullanıcının cihazında yerel olarak tutulur.
- Bu istemci yalnızca ortak ürün, besin değeri, kısıtlama kataloğu ve
  doğrulanmış içerik/kural tablolarına erişir.
- `SUPABASE_SECRET_KEY` yalnızca bu sunucu modülünde kullanılır.
"""

from __future__ import annotations

from functools import lru_cache
from typing import Any

import httpx

from app.config import Settings, get_settings
from app.errors import AppError
from app.schemas.restriction import RestrictionCatalogItem


class SupabaseDatabaseClient:
    """Ortak Supabase PostgreSQL tabloları için ince HTTPS istemcisi."""

    def __init__(
        self,
        settings: Settings,
        *,
        transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        self._base_url = settings.supabase_url.rstrip("/")
        self._secret_key = settings.supabase_secret_key.strip()
        self._timeout = settings.supabase_timeout_seconds
        self._transport = transport

    def _ensure_configured(self) -> None:
        if not self._base_url or not self._secret_key:
            raise AppError(
                status_code=503,
                code="DATABASE_NOT_CONFIGURED",
                message=(
                    "Supabase bağlantısı yapılandırılmamış. "
                    "`backend/.env` dosyasını kontrol edin."
                ),
            )

    def _headers(self, *, prefer: str | None = None) -> dict[str, str]:
        headers = {
            "apikey": self._secret_key,
            "Authorization": f"Bearer {self._secret_key}",
            "Accept": "application/json",
            "Content-Type": "application/json",
        }
        if prefer:
            headers["Prefer"] = prefer
        return headers

    async def _request(
        self,
        method: str,
        path: str,
        *,
        params: dict[str, str] | None = None,
        json_body: Any = None,
        prefer: str | None = None,
    ) -> httpx.Response:
        self._ensure_configured()
        url = f"{self._base_url}{path}"
        try:
            async with httpx.AsyncClient(
                timeout=self._timeout,
                transport=self._transport,
            ) as client:
                response = await client.request(
                    method,
                    url,
                    headers=self._headers(prefer=prefer),
                    params=params,
                    json=json_body,
                )
        except httpx.TimeoutException as exc:
            raise AppError(
                status_code=503,
                code="DATABASE_TIMEOUT",
                message="Veritabanı zamanında yanıt vermedi. Lütfen tekrar deneyin.",
            ) from exc
        except httpx.HTTPError as exc:
            raise AppError(
                status_code=503,
                code="DATABASE_UNAVAILABLE",
                message="Veritabanına şu an ulaşılamıyor.",
            ) from exc

        if response.status_code >= 400:
            detail_code = ""
            try:
                err_json = response.json()
                if isinstance(err_json, dict):
                    detail_code = str(err_json.get("code", ""))
            except ValueError:
                pass

            if detail_code == "PGRST205" or response.status_code == 404:
                raise AppError(
                    status_code=503,
                    code="SCHEMA_NOT_MIGRATED",
                    message=(
                        "Veritabanı tabloları henüz oluşturulmamış. "
                        "`database/migrations/001_initial_schema.sql` dosyasını "
                        "Supabase SQL Editor'de çalıştırın."
                    ),
                )

            raise AppError(
                status_code=502,
                code="DATABASE_ERROR",
                message="Veritabanı işlemi sırasında beklenmeyen bir hata oluştu.",
            )

        return response

    async def list_restrictions(self) -> list[RestrictionCatalogItem]:
        response = await self._request(
            "GET",
            "/rest/v1/restrictions",
            params={
                "select": "code,name_tr,group_type,default_kind,is_major_allergen",
                "order": "is_major_allergen.desc,name_tr.asc",
            },
        )
        rows = response.json()
        return [RestrictionCatalogItem.model_validate(row) for row in rows]


@lru_cache
def get_supabase_db() -> SupabaseDatabaseClient:
    return SupabaseDatabaseClient(get_settings())
