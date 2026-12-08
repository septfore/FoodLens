"""FoodWise FastAPI uygulamasının ana giriş noktası."""

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.config import get_settings
from app.errors import AppError
from app.routers.alternatives import router as alternatives_router
from app.routers.analyses import router as analyses_router
from app.routers.health import router as health_router
from app.routers.products import router as products_router
from app.routers.restrictions import router as restrictions_router
from app.schemas.common import ErrorDetail, ErrorResponse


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


def create_app() -> FastAPI:
    """FastAPI uygulama örneğini oluşturur ve yapılandırır."""
    settings = get_settings()

    app = FastAPI(
        title="FoodWise API",
        version=settings.app_version,
        description=(
            "Gıda içerik analizi ve beslenme kısıtlaması değerlendirmesi için "
            "tek kapı backend servisi."
        ),
    )

    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_allowed_origins,
        allow_credentials=False,
        allow_methods=["GET", "POST", "PUT", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type"],
    )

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
    app.include_router(alternatives_router)
    app.include_router(restrictions_router)
    app.include_router(analyses_router)
    return app


app = create_app()
