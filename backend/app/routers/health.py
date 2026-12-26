"""Sistem sağlık kontrolü uç noktası (`/v1/health`).

Kimlik doğrulama gerektirmez. Flutter uygulamasının backend'e ulaşabildiğini
doğrulaması için kullanılır.
"""

from datetime import datetime, timezone
from fastapi import APIRouter, Depends, Request

from app.config import Settings, get_settings
from app.schemas.health import HealthResponse

router = APIRouter(tags=["Sistem"])


def _resolve_settings(request: Request, fallback: Settings) -> Settings:
    return getattr(request.app.state, "settings", None) or fallback


@router.get("/", include_in_schema=False)
def get_root(
    request: Request,
    settings: Settings = Depends(get_settings),
) -> dict[str, str]:
    """Cloud Run kök URL kontrolü ve hızlı durum yanıtı."""
    resolved = _resolve_settings(request, settings)
    return {
        "status": "ok",
        "service": resolved.app_name,
        "version": resolved.app_version,
        "health": "/v1/health",
    }


@router.get(
    "/v1/health",
    response_model=HealthResponse,
    summary="Backend sağlık kontrolü",
)
def get_health(
    request: Request,
    settings: Settings = Depends(get_settings),
) -> HealthResponse:
    resolved = _resolve_settings(request, settings)
    return HealthResponse(
        status="ok",
        service=resolved.app_name,
        version=resolved.app_version,
        environment=resolved.environment,
        timestamp_utc=datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
    )
