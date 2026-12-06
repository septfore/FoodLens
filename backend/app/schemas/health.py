"""Sağlık kontrolü (`/v1/health`) yanıt şeması."""

from pydantic import BaseModel


class HealthResponse(BaseModel):
    status: str
    service: str
    version: str
    environment: str
    timestamp_utc: str
