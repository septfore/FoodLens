"""Tüm uç noktalarda kullanılan ortak hata yanıt şeması."""

from pydantic import BaseModel


class ErrorDetail(BaseModel):
    code: str
    message: str
    suggested_action: str | None = None


class ErrorResponse(BaseModel):
    error: ErrorDetail
