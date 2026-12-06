"""Sistem sağlık kontrolü uç noktası (`/v1/health`).

Kimlik doğrulama gerektirmez. Flutter uygulamasının backend'e ulaşabildiğini
doğrulaması için kullanılır.
"""

from datetime import datetime, timezone
from fastapi import APIRouter, Depends

from app.config import Settings, get_settings
from app.schemas.health import HealthResponse

router = APIRouter(prefix="/v1", tags=["Sistem"])


@router.get(
    "/health",
    response_model=HealthResponse,
    summary="Backend sağlık kontrolü",
)
def get_health(settings: Settings = Depends(get_settings)) -> HealthResponse:
    return HealthResponse(
        status="ok",
        service=settings.app_name,
        version=settings.app_version,
        environment=settings.environment,
        timestamp_utc=datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
    )
