"""Supabase Auth JWT doğrulama ve Apple Review hesap silme istemcisi (Faz 4).

Güvenlik kuralları:
- Gizlilik koruyan hibrit model gereği bu modül yalnızca Supabase Auth kimlik
  doğrulaması (`sub` UUID) ve kalıcı hesap silme (`DELETE /auth/v1/admin/users/{id}`)
  işlemlerini yürütür; hiçbir sağlık/alerji verisi işlemez.
- JWT doğrulama sırası:
  1. Asimetrik token (ES256 / RS256): `{SUPABASE_URL}/auth/v1/.well-known/jwks.json`
     önbellekli JWKS doğrulaması (ağ gecikmesi olmadan yerel doğrulama).
  2. Simetrik token (HS256): `SUPABASE_JWT_SECRET` tanımlıysa yerel doğrulama.
  3. Yedek / iptal kontrolü: `{SUPABASE_URL}/auth/v1/user` üzerinden canlı doğrulama.
- Geçersiz veya süresi dolmuş Bearer token gönderildiğinde sessizce misafire düşülmez;
  açıkça `401 AUTH_INVALID_TOKEN` döndürülür.
"""

from __future__ import annotations

from dataclasses import dataclass
from functools import lru_cache
import logging
import re
import time
from typing import Any

import httpx
import jwt

from app.config import Settings, get_settings
from app.errors import AppError

logger = logging.getLogger(__name__)

_UUID_RE = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
)


@dataclass(frozen=True)
class AuthenticatedUser:
    user_id: str
    email: str | None = None
    provider: str | None = None
    is_anonymous: bool = False


class SupabaseAuthVerifier:
    """Supabase Auth JWT doğrulayıcı ve hesap silme yardımcısı."""

    def __init__(
        self,
        settings: Settings,
        *,
        transport: httpx.AsyncBaseTransport | None = None,
        jwks_ttl_seconds: float = 600.0,
    ) -> None:
        self._base_url = settings.supabase_url.rstrip("/")
        self._publishable_key = settings.supabase_publishable_key.strip()
        self._secret_key = settings.supabase_secret_key.strip()
        self._jwt_secret = settings.supabase_jwt_secret.strip()
        self._timeout = settings.supabase_timeout_seconds
        self._transport = transport
        self._jwks_ttl = jwks_ttl_seconds
        self._jwks_cache: dict[str, Any] | None = None
        self._jwks_fetched_at: float = 0.0

    @property
    def is_configured(self) -> bool:
        return bool(
            self._jwt_secret
            or (self._base_url and (self._publishable_key or self._secret_key))
        )

    @staticmethod
    def extract_bearer_token(authorization: str | None) -> str | None:
        if not authorization:
            return None
        parts = authorization.strip().split(None, 1)
        if len(parts) != 2 or parts[0].lower() != "bearer":
            return None
        token = parts[1].strip()
        return token or None

    async def verify_token(self, token: str) -> AuthenticatedUser:
        cleaned = token.strip()
        if not cleaned:
            raise AppError(
                status_code=401,
                code="AUTH_REQUIRED",
                message="Bu işlem için oturum açmanız gerekiyor.",
            )

        try:
            header = jwt.get_unverified_header(cleaned)
        except jwt.PyJWTError as exc:
            raise AppError(
                status_code=401,
                code="AUTH_INVALID_TOKEN",
                message="Oturum belirteci geçersiz. Lütfen yeniden oturum açın.",
            ) from exc

        alg = str(header.get("alg") or "").upper()
        kid = header.get("kid")

        # 1. Yerel HS256 doğrulama
        if alg == "HS256" and self._jwt_secret:
            return self._decode_and_build_user(
                cleaned,
                key=self._jwt_secret,
                algorithms=["HS256"],
            )

        # 2. Yerel JWKS (ES256 / RS256) doğrulama
        if alg in ("ES256", "RS256") and self._base_url:
            jwk_key = await self._find_jwk(kid)
            if jwk_key is not None:
                return self._decode_and_build_user(
                    cleaned,
                    key=jwk_key,
                    algorithms=[alg],
                )

        # 3. Supabase Auth `/auth/v1/user` canlı doğrulama yedeği
        if self._base_url and (self._publishable_key or self._secret_key):
            return await self._verify_via_supabase_api(cleaned)

        raise AppError(
            status_code=503,
            code="AUTH_NOT_CONFIGURED",
            message=(
                "Kimlik doğrulama servisi sunucuda yapılandırılmamış. "
                "Supabase Auth ayarlarını kontrol edin."
            ),
        )

    def _decode_and_build_user(
        self,
        token: str,
        *,
        key: Any,
        algorithms: list[str],
    ) -> AuthenticatedUser:
        try:
            payload = jwt.decode(
                token,
                key,
                algorithms=algorithms,
                options={"verify_aud": False},
            )
        except jwt.ExpiredSignatureError as exc:
            raise AppError(
                status_code=401,
                code="AUTH_TOKEN_EXPIRED",
                message="Oturumunuzun süresi doldu. Lütfen yeniden giriş yapın.",
            ) from exc
        except jwt.PyJWTError as exc:
            raise AppError(
                status_code=401,
                code="AUTH_INVALID_TOKEN",
                message="Oturum doğrulanamadı. Lütfen yeniden giriş yapın.",
            ) from exc

        sub = str(payload.get("sub") or "").strip()
        if not sub or not _UUID_RE.fullmatch(sub):
            raise AppError(
                status_code=401,
                code="AUTH_INVALID_TOKEN",
                message="Oturum kimliği geçersiz.",
            )

        app_meta = payload.get("app_metadata")
        provider = (
            str(app_meta.get("provider"))
            if isinstance(app_meta, dict) and app_meta.get("provider")
            else None
        )
        email = str(payload.get("email")).strip() if payload.get("email") else None
        is_anon = bool(payload.get("is_anonymous", False))
        return AuthenticatedUser(
            user_id=sub.lower(),
            email=email,
            provider=provider,
            is_anonymous=is_anon,
        )

    async def _find_jwk(self, kid: str | None) -> Any | None:
        now = time.monotonic()
        if (
            self._jwks_cache is None
            or (now - self._jwks_fetched_at) > self._jwks_ttl
        ):
            try:
                async with httpx.AsyncClient(
                    timeout=self._timeout,
                    transport=self._transport,
                ) as client:
                    resp = await client.get(
                        f"{self._base_url}/auth/v1/.well-known/jwks.json",
                        headers={"Accept": "application/json"},
                    )
                if resp.status_code == 200:
                    data = resp.json()
                    if isinstance(data, dict) and isinstance(data.get("keys"), list):
                        self._jwks_cache = data
                        self._jwks_fetched_at = now
            except (httpx.HTTPError, ValueError) as exc:
                logger.warning("Supabase JWKS alınamadı: %s", exc)
                return None

        if not self._jwks_cache:
            return None

        keys = self._jwks_cache.get("keys", [])
        for entry in keys:
            if not isinstance(entry, dict):
                continue
            if kid and entry.get("kid") != kid:
                continue
            try:
                return jwt.PyJWK.from_dict(entry).key
            except jwt.PyJWTError:
                continue
        return None

    async def _verify_via_supabase_api(self, token: str) -> AuthenticatedUser:
        api_key = self._publishable_key or self._secret_key
        try:
            async with httpx.AsyncClient(
                timeout=self._timeout,
                transport=self._transport,
            ) as client:
                resp = await client.get(
                    f"{self._base_url}/auth/v1/user",
                    headers={
                        "apikey": api_key,
                        "Authorization": f"Bearer {token}",
                        "Accept": "application/json",
                    },
                )
        except httpx.HTTPError as exc:
            raise AppError(
                status_code=503,
                code="AUTH_UNAVAILABLE",
                message="Kimlik doğrulama servisine şu an ulaşılamıyor.",
            ) from exc

        if resp.status_code in (401, 403):
            raise AppError(
                status_code=401,
                code="AUTH_INVALID_TOKEN",
                message="Oturum geçersiz veya süresi dolmuş. Lütfen yeniden giriş yapın.",
            )
        if resp.status_code >= 400:
            raise AppError(
                status_code=502,
                code="AUTH_UPSTREAM_ERROR",
                message="Kimlik doğrulama sırasında geçici bir hata oluştu.",
            )

        data = resp.json()
        if not isinstance(data, dict):
            raise AppError(
                status_code=401,
                code="AUTH_INVALID_TOKEN",
                message="Geçersiz oturum yanıtı.",
            )
        sub = str(data.get("id") or "").strip()
        if not sub or not _UUID_RE.fullmatch(sub):
            raise AppError(
                status_code=401,
                code="AUTH_INVALID_TOKEN",
                message="Oturum kullanıcı kimliği alınamadı.",
            )
        app_meta = data.get("app_metadata")
        provider = (
            str(app_meta.get("provider"))
            if isinstance(app_meta, dict) and app_meta.get("provider")
            else None
        )
        return AuthenticatedUser(
            user_id=sub.lower(),
            email=str(data.get("email")).strip() if data.get("email") else None,
            provider=provider,
            is_anonymous=bool(data.get("is_anonymous", False)),
        )

    async def delete_user(self, user_id: str) -> bool:
        """Apple Review zorunluluğu: kullanıcıyı Supabase Auth'tan kalıcı siler."""
        cleaned = user_id.strip().lower()
        if not _UUID_RE.fullmatch(cleaned):
            raise AppError(
                status_code=400,
                code="INVALID_USER_ID",
                message="Geçersiz kullanıcı kimliği.",
            )
        if not self._base_url or not self._secret_key:
            return False

        headers = {
            "apikey": self._secret_key,
            "Authorization": f"Bearer {self._secret_key}",
            "Accept": "application/json",
        }
        try:
            async with httpx.AsyncClient(
                timeout=self._timeout,
                transport=self._transport,
            ) as client:
                resp = await client.delete(
                    f"{self._base_url}/auth/v1/admin/users/{cleaned}",
                    headers=headers,
                )
        except httpx.HTTPError as exc:
            raise AppError(
                status_code=503,
                code="AUTH_DELETE_UNAVAILABLE",
                message="Hesap silme servisi şu an yanıt veremiyor. Lütfen tekrar deneyin.",
            ) from exc

        if resp.status_code in (200, 204, 404):
            return True

        logger.warning(
            "Supabase Auth kullanıcı silme başarısız (HTTP %s): %s",
            resp.status_code,
            resp.text[:200],
        )
        raise AppError(
            status_code=502,
            code="AUTH_DELETE_FAILED",
            message="Hesabınız kalıcı olarak silinirken beklenmeyen bir hata oluştu.",
        )


@lru_cache(maxsize=1)
def get_auth_verifier() -> SupabaseAuthVerifier:
    return SupabaseAuthVerifier(get_settings())
