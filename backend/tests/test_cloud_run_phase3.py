"""Faz 3: Google Cloud Run HTTPS üretim hazırlığı, proxy IP hız sınırı,
CORS ortam ayrıştırması ve konteyner paketleme testleri."""

from __future__ import annotations

from pathlib import Path

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.services.product_store import ProductCatalogStore, get_product_store

REPO_ROOT = Path(__file__).resolve().parents[2]


def _client_with_settings(**kwargs) -> TestClient:
    settings = Settings(gemini_enabled=False, gemini_api_key="", **kwargs)
    store = ProductCatalogStore(supabase_db=None)
    app = create_app(settings_override=settings)
    app.dependency_overrides[get_product_store] = lambda: store
    return TestClient(app)


def test_cors_allowed_origins_parses_comma_separated_and_json_env(monkeypatch) -> None:
    monkeypatch.setenv(
        "CORS_ALLOWED_ORIGINS",
        "https://foodwise.app, https://admin.foodwise.app",
    )
    settings_csv = Settings(_env_file=None)
    assert settings_csv.cors_allowed_origins == [
        "https://foodwise.app",
        "https://admin.foodwise.app",
    ]

    monkeypatch.setenv("CORS_ALLOWED_ORIGINS", "*")
    settings_star = Settings(_env_file=None)
    assert settings_star.cors_allowed_origins == ["*"]

    monkeypatch.setenv(
        "CORS_ALLOWED_ORIGINS",
        '["https://a.example.com", "https://b.example.com"]',
    )
    settings_json = Settings(_env_file=None)
    assert settings_json.cors_allowed_origins == [
        "https://a.example.com",
        "https://b.example.com",
    ]

    monkeypatch.setenv("CORS_ALLOWED_ORIGINS", "   ")
    settings_empty = Settings(_env_file=None)
    assert settings_empty.cors_allowed_origins == ["*"]


def test_root_and_health_endpoints_reflect_production_environment() -> None:
    client = _client_with_settings(environment="production")

    root = client.get("/")
    assert root.status_code == 200
    assert root.json()["status"] == "ok"
    assert root.json()["health"] == "/v1/health"
    assert "max-age=" in root.headers.get("strict-transport-security", "")

    health = client.get("/v1/health")
    assert health.status_code == 200
    assert health.json()["environment"] == "production"
    assert "max-age=" in health.headers.get("strict-transport-security", "")


def test_hsts_not_sent_on_local_http_but_sent_when_proxied_https() -> None:
    client = _client_with_settings(environment="development", trust_proxy_headers=True)

    local_http = client.get("/v1/health")
    assert local_http.status_code == 200
    assert "strict-transport-security" not in local_http.headers

    proxied_https = client.get(
        "/v1/health",
        headers={"X-Forwarded-Proto": "https"},
    )
    assert proxied_https.status_code == 200
    assert "max-age=" in proxied_https.headers.get("strict-transport-security", "")


def test_rate_limiter_isolates_clients_behind_cloud_run_proxy() -> None:
    """Cloud Run yük dengeleyicisi arkasında farklı X-Forwarded-For IP'leri
    birbirinin hız sınırını tüketmemelidir."""
    client = _client_with_settings(
        api_rate_limit_per_minute=1,
        trust_proxy_headers=True,
    )
    payload = {
        "input_type": "manual",
        "ingredients_text": "Pirinç unu, tuz.",
        "restrictions": [],
    }

    user_a_first = client.post(
        "/v1/analyses",
        json=payload,
        headers={"X-Forwarded-For": "198.51.100.10, 35.191.0.1"},
    )
    assert user_a_first.status_code == 200

    # Aynı kullanıcı (198.51.100.10) ikinci istekte engellenir
    user_a_second = client.post(
        "/v1/analyses",
        json=payload,
        headers={"X-Forwarded-For": "198.51.100.10, 35.191.0.2"},
    )
    assert user_a_second.status_code == 429
    assert user_a_second.json()["error"]["code"] == "RATE_LIMITED"

    # Farklı kullanıcı (203.0.113.25) engellenmez
    user_b_first = client.post(
        "/v1/analyses",
        json=payload,
        headers={"X-Forwarded-For": "203.0.113.25, 35.191.0.1"},
    )
    assert user_b_first.status_code == 200


def test_dockerfile_and_dockerignore_meet_cloud_run_safety_requirements() -> None:
    dockerfile = (REPO_ROOT / "Dockerfile").read_text(encoding="utf-8")
    dockerignore = (REPO_ROOT / ".dockerignore").read_text(encoding="utf-8")

    # Cloud Run zorunlu $PORT bağlaması, ters vekil ve non-root güvenlik
    assert "PORT" in dockerfile
    assert "--host 0.0.0.0" in dockerfile
    assert "--proxy-headers" in dockerfile
    assert "exec uvicorn app.main:app" in dockerfile
    assert "USER appuser" in dockerfile
    assert "COPY database/seed /app/database/seed" in dockerfile
    assert "COPY backend/app /app/backend/app" in dockerfile

    # Hassas ve gereksiz dosyalar konteynere asla dahil edilmemeli
    for must_ignore in ("backend/.env", ".env", "mobile/", "backend/.venv/", "backend/tests/"):
        assert must_ignore in dockerignore


def test_seed_dir_env_override_resolves_dictionary_and_catalog(monkeypatch) -> None:
    from app.services.dictionary_loader import _default_seed_dir, load_dictionary
    from app.services.product_store import _default_brand_csv_path, load_brand_products_csv

    custom_seed = REPO_ROOT / "database" / "seed"
    monkeypatch.setenv("SEED_DIR", str(custom_seed))

    assert _default_seed_dir() == custom_seed
    assert _default_brand_csv_path() == custom_seed / "curated_brand_products.csv"

    dictionary = load_dictionary()
    catalog = load_brand_products_csv()
    assert len(dictionary.ingredients) > 50
    assert len(catalog.products) >= 20

