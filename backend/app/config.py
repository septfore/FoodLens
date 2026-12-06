"""Uygulama ayarlarını `.env` dosyasından ve ortam değişkenlerinden okur.

API anahtarları ve gizli bilgiler asla bu dosyaya yazılmaz; yalnızca yerel
`.env` dosyasından yüklenir (ve `.env` Git'e gönderilmez).
"""

from functools import lru_cache
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    app_name: str = "foodwise-api"
    app_version: str = "0.1.0"
    environment: str = "development"
    log_level: str = "INFO"

    # Yerel geliştirmede Android emülatörü veya tarayıcı testleri için izinli kaynaklar.
    cors_allowed_origins: list[str] = ["*"]

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )


@lru_cache
def get_settings() -> Settings:
    """Ayarları bir kez okuyup bellekte tutar."""
    return Settings()
