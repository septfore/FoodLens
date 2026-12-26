"""FoodWise FastAPI uygulamasının ana giriş noktası."""

from collections import deque
import time

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.config import Settings, get_settings
from app.errors import AppError
from app.routers.admin_metrics import router as admin_metrics_router
from app.routers.admin_panel import router as admin_panel_router
from app.routers.admin_submissions import router as admin_submissions_router
from app.routers.alternatives import router as alternatives_router
from app.routers.analyses import router as analyses_router
from app.routers.compare import router as compare_router
from app.routers.entitlements import router as entitlements_router
from app.routers.health import router as health_router
from app.routers.ocr import router as ocr_router
from app.routers.products import router as products_router
from app.routers.restrictions import router as restrictions_router
from app.routers.webhooks import router as webhooks_router
from app.schemas.common import ErrorDetail, ErrorResponse
from app.services.auth_verifier import SupabaseAuthVerifier
from app.services.quota_service import QuotaService
from app.services.supabase_db import SupabaseDatabaseClient


def _error_json(
    *,
    status_code: int,
    code: str,
    message: str,
    suggested_action: str | None = None,
) -> JSONResponse:
    payload = ErrorResponse(
        error=ErrorDetail(
            code=code,
            message=message,
            suggested_action=suggested_action,
        )
    )
    return JSONResponse(status_code=status_code, content=payload.model_dump())


def _extract_client_ip(request: Request, *, trust_proxy_headers: bool) -> str:
    """Cloud Run / ters vekil arkasında gerçek istemci IP adresini çıkarır."""
    if trust_proxy_headers:
        forwarded_for = request.headers.get("x-forwarded-for", "").strip()
        if forwarded_for:
            first_ip = forwarded_for.split(",", 1)[0].strip()
            if first_ip:
                return first_ip
    return request.client.host if request.client else "unknown"


def create_app(settings_override: Settings | None = None) -> FastAPI:
    """FastAPI uygulama örneğini oluşturur ve yapılandırır."""
    settings = settings_override or get_settings()

    app = FastAPI(
        title="FoodWise API",
        version=settings.app_version,
        description=(
            "Gıda içerik analizi ve beslenme kısıtlaması değerlendirmesi için "
            "tek kapı backend servisi."
        ),
    )
    app.state.settings = settings
    app.state.auth_verifier = SupabaseAuthVerifier(settings)
    quota_db = (
        SupabaseDatabaseClient(settings)
        if (settings.supabase_url and settings.supabase_secret_key)
        else None
    )
    app.state.quota_service = QuotaService(settings, supabase_db=quota_db)

    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_allowed_origins,
        allow_credentials=False,
        allow_methods=["GET", "POST", "PUT", "DELETE", "OPTIONS"],
        allow_headers=[
            "Authorization",
            "Content-Type",
            "X-Admin-Key",
            "X-Guest-Id",
        ],
    )

    # Temel istemci bazlı POST hız sınırı + HTTP güvenlik başlıkları
    post_request_windows: dict[str, deque[float]] = {}
    max_post_rpm = settings.api_rate_limit_per_minute
    trust_proxy = settings.trust_proxy_headers
    is_production = settings.environment.strip().lower() == "production"

    @app.middleware("http")
    async def security_headers_and_rate_limit(request: Request, call_next):
        is_https = is_production or (
            trust_proxy
            and request.headers.get("x-forwarded-proto", "").strip().lower() == "https"
        )
        if max_post_rpm > 0 and request.method == "POST":
            client_ip = _extract_client_ip(request, trust_proxy_headers=trust_proxy)
            now = time.monotonic()
            # Uzun ömürlü Cloud Run örneklerinde bellek şişmesini önlemek için eski kovaları temizle
            if len(post_request_windows) > 1000:
                stale_ips = [
                    ip
                    for ip, dq in post_request_windows.items()
                    if not dq or (now - dq[-1]) >= 60.0
                ]
                for ip in stale_ips:
                    post_request_windows.pop(ip, None)
            window = post_request_windows.setdefault(client_ip, deque())
            while window and (now - window[0]) >= 60.0:
                window.popleft()
            if len(window) >= max_post_rpm:
                resp = _error_json(
                    status_code=429,
                    code="RATE_LIMITED",
                    message=(
                        "Çok fazla istek gönderildi. Lütfen bir dakika sonra "
                        "tekrar deneyin."
                    ),
                )
                resp.headers["Retry-After"] = "60"
                resp.headers["X-Content-Type-Options"] = "nosniff"
                resp.headers["X-Frame-Options"] = "DENY"
                resp.headers["Referrer-Policy"] = "no-referrer"
                if is_https:
                    resp.headers["Strict-Transport-Security"] = (
                        "max-age=31536000; includeSubDomains"
                    )
                return resp
            window.append(now)

        response = await call_next(request)
        response.headers.setdefault("X-Content-Type-Options", "nosniff")
        response.headers.setdefault("X-Frame-Options", "DENY")
        response.headers.setdefault("Referrer-Policy", "no-referrer")
        if is_https:
            response.headers.setdefault(
                "Strict-Transport-Security",
                "max-age=31536000; includeSubDomains",
            )
        if (
            request.url.path.startswith("/v1/analyses")
            or request.url.path.startswith("/v1/compare")
            or request.url.path.startswith("/v1/admin")
            or request.url.path.startswith("/v1/ocr")
            or request.url.path.startswith("/v1/me")
            or request.url.path.startswith("/v1/webhooks")
            or request.url.path == "/admin"
            or request.url.path.startswith("/admin/")
        ):
            response.headers["Cache-Control"] = "no-store"
        return response

    @app.exception_handler(AppError)
    async def handle_app_error(_request: Request, exc: AppError) -> JSONResponse:
        return _error_json(
            status_code=exc.status_code,
            code=exc.code,
            message=exc.message,
            suggested_action=exc.suggested_action,
        )

    @app.exception_handler(StarletteHTTPException)
    async def handle_http_exception(
        _request: Request,
        exc: StarletteHTTPException,
    ) -> JSONResponse:
        code = "NOT_FOUND" if exc.status_code == 404 else f"HTTP_{exc.status_code}"
        message = (
            "İstenen uç nokta bulunamadı."
            if exc.status_code == 404
            else str(exc.detail)
        )
        return _error_json(
            status_code=exc.status_code,
            code=code,
            message=message,
        )

    @app.exception_handler(RequestValidationError)
    async def handle_validation_error(
        _request: Request,
        _exc: RequestValidationError,
    ) -> JSONResponse:
        return _error_json(
            status_code=422,
            code="VALIDATION_ERROR",
            message="İstek verisi beklenen biçime uymuyor.",
        )

    @app.exception_handler(Exception)
    async def handle_unexpected_error(
        _request: Request,
        _exc: Exception,
    ) -> JSONResponse:
        return _error_json(
            status_code=500,
            code="INTERNAL_ERROR",
            message="Sunucuda beklenmeyen bir hata oluştu.",
        )

    app.include_router(health_router)
    app.include_router(products_router)
    app.include_router(admin_submissions_router)
    app.include_router(admin_metrics_router)
    app.include_router(admin_panel_router)
    app.include_router(alternatives_router)
    app.include_router(compare_router)
    app.include_router(restrictions_router)
    app.include_router(analyses_router)
    app.include_router(ocr_router)
    app.include_router(entitlements_router)
    app.include_router(webhooks_router)
    return app


app = create_app()
