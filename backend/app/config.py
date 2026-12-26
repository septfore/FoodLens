"""Uygulama ayarlarını `.env` dosyasından ve ortam değişkenlerinden okur.

API anahtarları ve gizli bilgiler asla bu dosyaya yazılmaz; yalnızca yerel
`.env` dosyasından yüklenir (ve `.env` Git'e gönderilmez).
"""

from functools import lru_cache
import json
from typing import Annotated, Any

from pydantic import field_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict


class Settings(BaseSettings):
    app_name: str = "foodwise-api"
    app_version: str = "0.1.0"
    environment: str = "development"
    log_level: str = "INFO"

    # Yerel geliştirmede Android emülatörü/tarayıcı, Cloud Run'da ise hem JSON dizi
    # hem virgülle ayrılmış metin ("https://a.com,https://b.com" veya "*") destekler.
    cors_allowed_origins: Annotated[list[str], NoDecode] = ["*"]
    # Cloud Run / reverse proxy arkasında X-Forwarded-For ve X-Forwarded-Proto başlıklarına güven.
    trust_proxy_headers: bool = True
    # İsteğe bağlı özel seed klasörü (boşsa repo kökündeki database/seed kullanılır).
    seed_dir: str = ""
    # Temel API hız sınırı (dakikada istemci başına en fazla POST isteği; 0 = kapalı).
    api_rate_limit_per_minute: int = 60

    # Open Food Facts API v2 ayarları (her istekte tanımlayıcı User-Agent zorunludur).
    off_base_url: str = "https://world.openfoodfacts.org"
    off_user_agent: str = (
        "FoodWise/0.1.0 (Android university project; contact@foodwise.local)"
    )
    off_timeout_seconds: float = 8.0
    off_cache_ttl_seconds: int = 3600
    # OFF ürün okuma sınırı 15 istek/dk; güvenlik payı ile 12 istek/dk uyguluyoruz.
    off_max_requests_per_minute: int = 12
    # Dinamik OFF kategori araması (Supabase'te yeterli aday yoksa devreye girer)
    off_live_category_search_enabled: bool = True
    off_search_timeout_seconds: float = 10.0
    off_search_cache_ttl_seconds: int = 1800
    off_search_max_requests_per_minute: int = 8
    off_background_warmup_enabled: bool = True
    off_background_warmup_timeout_seconds: float = 20.0

    # Supabase ayarları (yalnızca .env'den okunur)
    supabase_url: str = ""
    supabase_publishable_key: str = ""
    supabase_secret_key: str = ""
    supabase_jwt_secret: str = ""
    supabase_timeout_seconds: float = 8.0

    # Faz 4: Haftalık akıllı kullanım kotası ve RevenueCat abonelik ayarları
    quota_enforcement_enabled: bool = True
    free_weekly_smart_limit: int = 3
    guest_weekly_smart_limit: int = 3
    revenuecat_webhook_auth_header: str = ""
    revenuecat_secret_api_key: str = ""
    revenuecat_entitlement_id: str = "pro"
    legal_privacy_url: str = "https://septfore.github.io/FoodLens/legal/privacy.html"
    legal_terms_url: str = "https://septfore.github.io/FoodLens/legal/terms.html"

    # Yönetici moderasyon anahtarı (Faz 1 — yalnızca sunucu .env dosyasından okunur;
    # boş bırakılırsa admin onay/red uçları güvenli biçimde 503 döner)
    admin_api_key: str = ""

    # Gemini API ayarları (isteğe bağlı — boş veya kapalıysa sistem deterministik çalışır)
    gemini_enabled: bool = True
    gemini_api_key: str = ""
    gemini_base_url: str = "https://generativelanguage.googleapis.com"
    gemini_model: str = "gemini-3.5-flash-lite"
    gemini_timeout_seconds: float = 20.0
    gemini_cache_ttl_seconds: int = 3600
    gemini_max_cache_entries: int = 256
    gemini_max_requests_per_minute: int = 15
    gemini_max_daily_requests: int = 200

    @field_validator("cors_allowed_origins", mode="before")
    @classmethod
    def _parse_cors_origins(cls, value: Any) -> list[str]:
        if isinstance(value, list):
            cleaned = [str(item).strip() for item in value if str(item).strip()]
            return cleaned or ["*"]
        if isinstance(value, str):
            raw = value.strip()
            if not raw:
                return ["*"]
            if raw.startswith("["):
                try:
                    parsed = json.loads(raw)
                    if isinstance(parsed, list):
                        cleaned = [str(item).strip() for item in parsed if str(item).strip()]
                        return cleaned or ["*"]
                except json.JSONDecodeError:
                    pass
            cleaned = [part.strip() for part in raw.split(",") if part.strip()]
            return cleaned or ["*"]
        return ["*"]

    @field_validator("supabase_url")
    @classmethod
    def _normalize_supabase_url(cls, value: str) -> str:
        cleaned = value.strip().rstrip("/")
        if cleaned.endswith("/rest/v1"):
            cleaned = cleaned[: -len("/rest/v1")]
        return cleaned

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )


@lru_cache
def get_settings() -> Settings:
    """Ayarları bir kez okuyup bellekte tutar."""
    return Settings()
