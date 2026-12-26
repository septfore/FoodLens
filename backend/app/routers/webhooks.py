"""RevenueCat abonelik webhook uç noktası (`POST /v1/webhooks/revenuecat`).

Güvenlik kuralları:
- `REVENUECAT_WEBHOOK_AUTH_HEADER` sunucuda boşsa tüm istekler güvenli biçimde
  `503` ile reddedilir (fail-closed).
- Gelen `Authorization` başlığı sabit zamanlı (`hmac.compare_digest`) doğrulanır.
- Olaylar `event.id` üzerinden idempotent işlenir; tekrar eden RevenueCat
  denemeleri çift güncelleme yapmaz.
"""

from __future__ import annotations

import hmac

from fastapi import APIRouter, Depends, Header, Request

from app.config import Settings, get_settings
from app.errors import AppError
from app.routers.entitlements import get_quota_service
from app.schemas.entitlement import (
    RevenueCatWebhookPayload,
    RevenueCatWebhookResponse,
)
from app.services.quota_service import QuotaService

router = APIRouter(prefix="/v1/webhooks", tags=["Webhooks"])


def _verify_revenuecat_auth(
    request: Request,
    authorization: str | None = Header(default=None, alias="Authorization"),
) -> None:
    settings: Settings = getattr(request.app.state, "settings", None) or get_settings()
    expected = settings.revenuecat_webhook_auth_header.strip()
    if not expected:
        raise AppError(
            status_code=503,
            code="WEBHOOK_NOT_CONFIGURED",
            message=(
                "RevenueCat webhook doğrulama anahtarı sunucuda tanımlanmamış "
                "(`REVENUECAT_WEBHOOK_AUTH_HEADER`)."
            ),
        )
    provided = (authorization or "").strip()
    if not provided or not hmac.compare_digest(
        provided.encode("utf-8"),
        expected.encode("utf-8"),
    ):
        raise AppError(
            status_code=401,
            code="WEBHOOK_UNAUTHORIZED",
            message="Geçersiz RevenueCat webhook yetkilendirme başlığı.",
        )


@router.post(
    "/revenuecat",
    response_model=RevenueCatWebhookResponse,
    dependencies=[Depends(_verify_revenuecat_auth)],
    summary="RevenueCat abonelik olaylarını al ve kullanıcı planını güncelle",
)
async def handle_revenuecat_webhook(
    payload: RevenueCatWebhookPayload,
    quota_service: QuotaService = Depends(get_quota_service),
) -> RevenueCatWebhookResponse:
    return await quota_service.process_revenuecat_webhook(payload)
