"""Supabase PostgreSQL (PostgREST) ve Auth Admin sunucu tarafı istemcisi.

Neden doğrudan HTTPS (PostgREST) kullanıyoruz?
- Gerçek PostgreSQL tabloları ve RLS politikaları (`001_initial_schema.sql`)
  üzerinde çalışır.
- Port 443 kullandığı için üniversite ağlarında (eduroam) veya güvenlik
  duvarlarında port 5432 engeline takılmaz.
- `SUPABASE_SECRET_KEY` yalnızca bu sunucu modülünde kullanılır, mobil
  uygulamaya asla gönderilmez.
- Tüm kullanıcı sorguları doğrulanmış JWT'den gelen `user_id` ile filtrelenir.
"""

from __future__ import annotations

from datetime import datetime, timezone
from functools import lru_cache
from typing import Any

import httpx

from app.config import Settings, get_settings
from app.errors import AppError
from app.schemas.profile import (
    ProfileResponse,
    RestrictionCatalogItem,
    UserRestrictionInput,
    UserRestrictionItem,
)


class SupabaseDatabaseClient:
    """Profil, kısıtlama kataloğu, KVKK rıza ve hesap silme işlemleri."""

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

    async def get_or_create_profile(
        self,
        *,
        user_id: str,
        email: str | None,
    ) -> ProfileResponse:
        profile_row = await self._fetch_profile_row(user_id)
        if profile_row is None:
            default_name = email.split("@", 1)[0] if email and "@" in email else None
            create_resp = await self._request(
                "POST",
                "/rest/v1/profiles",
                params={"on_conflict": "id"},
                json_body={"id": user_id, "display_name": default_name},
                prefer="resolution=merge-duplicates,return=representation",
            )
            created_rows = create_resp.json()
            profile_row = (
                created_rows[0]
                if isinstance(created_rows, list) and created_rows
                else {"id": user_id, "display_name": default_name, "health_consent_at": None}
            )

        restrictions = await self._fetch_user_restrictions(user_id)
        return self._build_profile_response(
            profile_row=profile_row,
            email=email,
            restrictions=restrictions,
        )

    async def set_health_consent(
        self,
        *,
        user_id: str,
        email: str | None,
        granted: bool,
    ) -> ProfileResponse:
        # Profil satırının var olduğundan emin ol.
        await self.get_or_create_profile(user_id=user_id, email=email)

        consent_ts = (
            datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
            if granted
            else None
        )

        # KVKK gereği açık rıza geri çekildiğinde sağlık verisi niteliğindeki
        # kısıtlama kayıtları da temizlenir.
        if not granted:
            await self._request(
                "DELETE",
                "/rest/v1/user_restrictions",
                params={"user_id": f"eq.{user_id}"},
            )

        update_resp = await self._request(
            "PATCH",
            "/rest/v1/profiles",
            params={"id": f"eq.{user_id}"},
            json_body={"health_consent_at": consent_ts},
            prefer="return=representation",
        )
        rows = update_resp.json()
        profile_row = rows[0] if isinstance(rows, list) and rows else {"id": user_id, "health_consent_at": consent_ts}
        restrictions = await self._fetch_user_restrictions(user_id) if granted else []

        return self._build_profile_response(
            profile_row=profile_row,
            email=email,
            restrictions=restrictions,
        )

    async def replace_user_restrictions(
        self,
        *,
        user_id: str,
        email: str | None,
        items: list[UserRestrictionInput],
    ) -> ProfileResponse:
        profile = await self.get_or_create_profile(user_id=user_id, email=email)
        if not profile.has_health_consent:
            raise AppError(
                status_code=403,
                code="HEALTH_CONSENT_REQUIRED",
                message=(
                    "Beslenme kısıtlamalarınızı kaydetmek için önce KVKK sağlık "
                    "verisi açık rızasını onaylamanız gerekiyor."
                ),
            )

        catalog = await self.list_restrictions()
        valid_codes = {item.code for item in catalog}

        # Kod doğrulama ve tekilleştirme
        deduped_rows: list[dict[str, Any]] = []
        seen_codes: set[str] = set()
        seen_customs: set[str] = set()

        for item in items:
            if item.restriction_code is not None:
                if item.restriction_code not in valid_codes:
                    raise AppError(
                        status_code=400,
                        code="INVALID_RESTRICTION_CODE",
                        message=f"Geçersiz kısıtlama kodu: {item.restriction_code}",
                    )
                if item.restriction_code in seen_codes:
                    continue
                seen_codes.add(item.restriction_code)
            elif item.custom_term is not None:
                norm_custom = item.custom_term.casefold()
                if norm_custom in seen_customs:
                    continue
                seen_customs.add(norm_custom)

            deduped_rows.append(
                {
                    "user_id": user_id,
                    "restriction_code": item.restriction_code,
                    "custom_term": item.custom_term,
                    "kind": item.kind,
                    "warn_traces": item.warn_traces,
                }
            )

        await self._request(
            "DELETE",
            "/rest/v1/user_restrictions",
            params={"user_id": f"eq.{user_id}"},
        )

        if deduped_rows:
            await self._request(
                "POST",
                "/rest/v1/user_restrictions",
                json_body=deduped_rows,
                prefer="return=minimal",
            )

        return await self.get_or_create_profile(user_id=user_id, email=email)

    async def delete_account(self, *, user_id: str) -> None:
        """Supabase Auth Admin API ile hesabı kalıcı olarak siler.

        `profiles`, `user_restrictions`, `analyses` ve kullanıcıya özel
        `products` satırları `ON DELETE CASCADE` ile otomatik silinir.
        """
        await self._request("DELETE", f"/auth/v1/admin/users/{user_id}")

    async def _fetch_profile_row(self, user_id: str) -> dict[str, Any] | None:
        response = await self._request(
            "GET",
            "/rest/v1/profiles",
            params={
                "select": "id,display_name,health_consent_at",
                "id": f"eq.{user_id}",
                "limit": "1",
            },
        )
        rows = response.json()
        if isinstance(rows, list) and rows:
            return rows[0]
        return None

    async def _fetch_user_restrictions(
        self,
        user_id: str,
    ) -> list[UserRestrictionItem]:
        response = await self._request(
            "GET",
            "/rest/v1/user_restrictions",
            params={
                "select": "id,restriction_code,custom_term,kind,warn_traces,restrictions(name_tr)",
                "user_id": f"eq.{user_id}",
                "order": "created_at.asc",
            },
        )
        rows = response.json()
        result: list[UserRestrictionItem] = []
        for row in rows:
            rel = row.get("restrictions")
            catalog_name = rel.get("name_tr") if isinstance(rel, dict) else None
            display_name = (
                catalog_name
                or row.get("custom_term")
                or row.get("restriction_code")
                or "Kısıtlama"
            )
            result.append(
                UserRestrictionItem(
                    id=str(row["id"]),
                    restriction_code=row.get("restriction_code"),
                    custom_term=row.get("custom_term"),
                    display_name=display_name,
                    kind=row["kind"],
                    warn_traces=bool(row.get("warn_traces", False)),
                )
            )
        return result

    @staticmethod
    def _build_profile_response(
        *,
        profile_row: dict[str, Any],
        email: str | None,
        restrictions: list[UserRestrictionItem],
    ) -> ProfileResponse:
        consent_at = profile_row.get("health_consent_at")
        return ProfileResponse(
            user_id=str(profile_row["id"]),
            display_name=profile_row.get("display_name"),
            email=email,
            health_consent_at=consent_at,
            has_health_consent=consent_at is not None,
            restrictions=restrictions,
        )


@lru_cache
def get_supabase_db() -> SupabaseDatabaseClient:
    return SupabaseDatabaseClient(get_settings())
