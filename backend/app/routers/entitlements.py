"""Abonelik durumu, satın alma geri yükleme ve Apple Review hesap silme uçları (Faz 4).

Uç noktalar:
- `GET /v1/me/entitlement`: Misafir veya oturum açmış kullanıcı için mevcut plan,
  haftalık akıllı işlem kotası ve yasal bağlantı bilgilerini döndürür.
- `POST /v1/me/restore`: Oturum açmış kullanıcının abonelik durumunu RevenueCat
  REST API (yapılandırıldıysa) ve veritabanıyla senkronize eder.
- `DELETE /v1/me/account`: Apple Guideline 5.1.1(v) zorunluluğu — kullanıcının
  Supabase Auth hesabını ve sunucudaki tüm abonelik/kota kayıtlarını kalıcı siler.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends, Header, Request

from app.config import Settings, get_settings
from app.errors import AppError
from app.schemas.entitlement import (
    DeleteAccountResponse,
    EntitlementStatusResponse,
    RestorePurchaseResponse,
)
from app.services.auth_verifier import (
    AuthenticatedUser,
    SupabaseAuthVerifier,
    get_auth_verifier,
)
from app.services.quota_service import QuotaService
from app.services.supabase_db import SupabaseDatabaseClient

router = APIRouter(prefix="/v1/me", tags=["Abonelik ve Hesap"])


def extract_client_ip(request: Request) -> str:
    settings: Settings = getattr(request.app.state, "settings", None) or get_settings()
    if settings.trust_proxy_headers:
        forwarded_for = request.headers.get("x-forwarded-for", "").strip()
        if forwarded_for:
            first_ip = forwarded_for.split(",", 1)[0].strip()
            if first_ip:
                return first_ip
    return request.client.host if request.client else "unknown"


def get_request_auth_verifier(request: Request) -> SupabaseAuthVerifier:
    verifier = getattr(request.app.state, "auth_verifier", None)
    if isinstance(verifier, SupabaseAuthVerifier):
        return verifier
    return get_auth_verifier()


def get_quota_service(request: Request) -> QuotaService:
    service = getattr(request.app.state, "quota_service", None)
    if isinstance(service, QuotaService):
        return service
    settings: Settings = getattr(request.app.state, "settings", None) or get_settings()
    db = (
        SupabaseDatabaseClient(settings)
        if (settings.supabase_url and settings.supabase_secret_key)
        else None
    )
    service = QuotaService(settings, supabase_db=db)
    request.app.state.quota_service = service
    return service


async def get_optional_authenticated_user(
    authorization: str | None = Header(default=None, alias="Authorization"),
    verifier: SupabaseAuthVerifier = Depends(get_request_auth_verifier),
) -> AuthenticatedUser | None:
    """Bearer başlığı yoksa misafir (`None`), varsa doğrulanmış kullanıcı döndürür."""
    if not authorization or not authorization.strip():
        return None
    token = verifier.extract_bearer_token(authorization)
    if token is None:
        raise AppError(
            status_code=401,
            code="AUTH_INVALID_HEADER",
            message="Authorization başlığı `Bearer <token>` biçiminde olmalıdır.",
        )
    return await verifier.verify_token(token)


async def require_authenticated_user(
    user: AuthenticatedUser | None = Depends(get_optional_authenticated_user),
) -> AuthenticatedUser:
    if user is None:
        raise AppError(
            status_code=401,
            code="AUTH_REQUIRED",
            message="Bu işlem için Apple ile Giriş yaparak oturum açmanız gerekiyor.",
            suggested_action="SIGN_IN",
        )
    return user


@router.get(
    "/entitlement",
    response_model=EntitlementStatusResponse,
    summary="Güncel abonelik planı ve haftalık kullanım kotasını getir",
)
async def get_my_entitlement(
    request: Request,
    user: AuthenticatedUser | None = Depends(get_optional_authenticated_user),
    x_guest_id: str | None = Header(default=None, alias="X-Guest-Id"),
    quota_service: QuotaService = Depends(get_quota_service),
) -> EntitlementStatusResponse:
    return await quota_service.get_entitlement_status(
        user=user,
        guest_id=x_guest_id,
        client_ip=extract_client_ip(request),
    )


@router.post(
    "/restore",
    response_model=RestorePurchaseResponse,
    summary="Satın Alımları Geri Yükle (RevenueCat + veritabanı senkronizasyonu)",
)
async def restore_my_purchases(
    request: Request,
    user: AuthenticatedUser = Depends(require_authenticated_user),
    quota_service: QuotaService = Depends(get_quota_service),
) -> RestorePurchaseResponse:
    return await quota_service.sync_entitlement_from_revenuecat(
        user=user,
        client_ip=extract_client_ip(request),
    )


@router.delete(
    "/account",
    response_model=DeleteAccountResponse,
    summary="Hesabımı Kalıcı Sil (Apple App Store zorunluluğu)",
)
async def delete_my_account(
    user: AuthenticatedUser = Depends(require_authenticated_user),
    quota_service: QuotaService = Depends(get_quota_service),
    verifier: SupabaseAuthVerifier = Depends(get_request_auth_verifier),
) -> DeleteAccountResponse:
    """Kullanıcının abonelik/kota kayıtlarını ve Supabase Auth hesabını kalıcı siler.

    Not: Kişisel sağlık/alerji verileri zaten sunucuda tutulmadığı için mobil
    uygulama bu yanıtın ardından cihazdaki yerel profili ve geçmişi temizler.
    """
    entitlement_deleted = await quota_service.delete_user_data(user.user_id)
    auth_deleted = await verifier.delete_user(user.user_id)
    return DeleteAccountResponse(
        deleted=True,
        user_id=user.user_id,
        auth_user_deleted=auth_deleted,
        entitlement_data_deleted=entitlement_deleted,
        message_tr=(
            "Hesabınız ve sunucudaki tüm abonelik/kota kayıtlarınız kalıcı "
            "olarak silindi. Cihazdaki yerel profil verileriniz temizleniyor."
        ),
    )
