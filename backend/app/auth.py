"""Supabase Auth JWT doğrulama katmanı (JWKS / ES256-RS256).

Güvenlik kuralları:
- Kullanıcının kimliği (`user_id`) yalnızca imzası doğrulanmış JWT'nin `sub`
  alanından okunur; istemcinin gönderdiği herhangi bir `user_id`'ye güvenilmez.
- JWT metni asla loglanmaz.
"""

from __future__ import annotations

from dataclasses import dataclass
from functools import lru_cache
import time
from typing import Any, Callable

from fastapi import Depends
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
import httpx
import jwt

from app.config import Settings, get_settings
from app.errors import AppError

_bearer_scheme = HTTPBearer(auto_error=False)


@dataclass(frozen=True)
class AuthenticatedUser:
    user_id: str
    email: str | None = None


class SupabaseJwtVerifier:
    """Supabase JWKS açık anahtarlarını önbellekleyip JWT imzasını doğrular."""

    def __init__(
        self,
        settings: Settings,
        *,
        transport: httpx.AsyncBaseTransport | None = None,
        clock: Callable[[], float] = time.monotonic,
        jwks_ttl_seconds: int = 600,
    ) -> None:
        self._supabase_url = settings.supabase_url.rstrip("/")
        self._timeout = settings.supabase_timeout_seconds
        self._transport = transport
        self._clock = clock
        self._jwks_ttl = jwks_ttl_seconds

        self._keys_by_kid: dict[str, dict[str, Any]] = {}
        self._jwks_expires_at: float = 0.0

    @property
    def _issuer(self) -> str:
        return f"{self._supabase_url}/auth/v1"

    @property
    def _jwks_url(self) -> str:
        return f"{self._issuer}/.well-known/jwks.json"

    async def verify_token(self, token: str) -> AuthenticatedUser:
        if not self._supabase_url:
            raise AppError(
                status_code=503,
                code="AUTH_NOT_CONFIGURED",
                message="Kimlik doğrulama servisi yapılandırılmamış.",
            )

        try:
            header = jwt.get_unverified_header(token)
        except jwt.InvalidTokenError as exc:
            raise AppError(
                status_code=401,
                code="INVALID_TOKEN",
                message="Oturum belirteci geçersiz. Lütfen tekrar giriş yapın.",
            ) from exc

        kid = header.get("kid")
        alg = header.get("alg")
        if alg not in ("ES256", "RS256"):
            raise AppError(
                status_code=401,
                code="UNSUPPORTED_TOKEN_ALG",
                message="Oturum belirteci desteklenmeyen bir imza biçimine sahip.",
            )

        jwk_dict = await self._resolve_jwk(kid)
        if jwk_dict is None:
            raise AppError(
                status_code=401,
                code="UNKNOWN_SIGNING_KEY",
                message="Oturum doğrulanamadı. Lütfen tekrar giriş yapın.",
            )

        try:
            signing_key = jwt.PyJWK.from_dict(jwk_dict).key
            payload = jwt.decode(
                token,
                signing_key,
                algorithms=[alg],
                issuer=self._issuer,
                audience="authenticated",
                options={
                    "require": ["sub", "exp", "iss"],
                },
            )
        except jwt.ExpiredSignatureError as exc:
            raise AppError(
                status_code=401,
                code="TOKEN_EXPIRED",
                message="Oturumunuzun süresi doldu. Lütfen tekrar giriş yapın.",
            ) from exc
        except jwt.InvalidTokenError as exc:
            raise AppError(
                status_code=401,
                code="INVALID_TOKEN",
                message="Oturum doğrulanamadı. Lütfen tekrar giriş yapın.",
            ) from exc

        user_id = payload.get("sub")
        if not isinstance(user_id, str) or not user_id.strip():
            raise AppError(
                status_code=401,
                code="INVALID_TOKEN",
                message="Oturum kimliği eksik.",
            )

        email = payload.get("email")
        return AuthenticatedUser(
            user_id=user_id,
            email=email if isinstance(email, str) else None,
        )

    async def _resolve_jwk(self, kid: str | None) -> dict[str, Any] | None:
        now = self._clock()
        if now >= self._jwks_expires_at or (kid and kid not in self._keys_by_kid):
            await self._refresh_jwks()

        if kid and kid in self._keys_by_kid:
            return self._keys_by_kid[kid]
        if not kid and len(self._keys_by_kid) == 1:
            return next(iter(self._keys_by_kid.values()))
        return None

    async def _refresh_jwks(self) -> None:
        try:
            async with httpx.AsyncClient(
                timeout=self._timeout,
                transport=self._transport,
            ) as client:
                response = await client.get(self._jwks_url)
        except httpx.HTTPError as exc:
            raise AppError(
                status_code=503,
                code="AUTH_UNAVAILABLE",
                message="Kimlik doğrulama sunucusuna şu an ulaşılamıyor.",
            ) from exc

        if response.status_code != 200:
            raise AppError(
                status_code=503,
                code="AUTH_UNAVAILABLE",
                message="Kimlik doğrulama anahtarları alınamadı.",
            )

        try:
            data = response.json()
        except ValueError as exc:
            raise AppError(
                status_code=503,
                code="AUTH_UNAVAILABLE",
                message="Kimlik doğrulama anahtarları okunamadı.",
            ) from exc

        keys = data.get("keys")
        if not isinstance(keys, list):
            return

        updated: dict[str, dict[str, Any]] = {}
        for item in keys:
            if isinstance(item, dict) and isinstance(item.get("kid"), str):
                updated[item["kid"]] = item

        self._keys_by_kid = updated
        self._jwks_expires_at = self._clock() + self._jwks_ttl


@lru_cache
def get_jwt_verifier() -> SupabaseJwtVerifier:
    return SupabaseJwtVerifier(get_settings())


async def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer_scheme),
    verifier: SupabaseJwtVerifier = Depends(get_jwt_verifier),
) -> AuthenticatedUser:
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise AppError(
            status_code=401,
            code="UNAUTHORIZED",
            message="Bu işlem için giriş yapmanız gerekiyor.",
        )
    return await verifier.verify_token(credentials.credentials)
