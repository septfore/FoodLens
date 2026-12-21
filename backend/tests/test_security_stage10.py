"""Aşama 10: Güvenlik başlıkları, hız sınırı, girdi doğrulama, enjeksiyon koruması
ve uç hata senaryoları testleri."""

from __future__ import annotations

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.services.product_store import (
    ProductCatalogStore,
    get_product_store,
    load_brand_products_csv,
)


def _client_with_settings(**kwargs) -> TestClient:
    settings = Settings(gemini_enabled=False, gemini_api_key="", **kwargs)
    store = ProductCatalogStore(supabase_db=None)
    app = create_app(settings_override=settings)
    app.dependency_overrides[get_product_store] = lambda: store
    return TestClient(app)


def test_security_headers_and_no_store_on_analyses() -> None:
    client = _client_with_settings()

    health = client.get("/v1/health")
    assert health.status_code == 200
    assert health.headers.get("x-content-type-options") == "nosniff"
    assert health.headers.get("x-frame-options") == "DENY"
    assert health.headers.get("referrer-policy") == "no-referrer"

    analysis = client.post(
        "/v1/analyses",
        json={
            "input_type": "manual",
            "ingredients_text": "Pirinç unu, deniz tuzu.",
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ],
        },
    )
    assert analysis.status_code == 200
    assert analysis.headers.get("cache-control") == "no-store"
    assert analysis.headers.get("x-content-type-options") == "nosniff"


def test_api_post_rate_limiter_returns_standard_429() -> None:
    client = _client_with_settings(api_rate_limit_per_minute=2)
    payload = {
        "input_type": "manual",
        "ingredients_text": "Pirinç unu, tuz.",
        "restrictions": [],
    }

    assert client.post("/v1/analyses", json=payload).status_code == 200
    assert client.post("/v1/analyses", json=payload).status_code == 200

    blocked = client.post("/v1/analyses", json=payload)
    assert blocked.status_code == 429
    assert blocked.headers.get("retry-after") == "60"
    assert blocked.json()["error"]["code"] == "RATE_LIMITED"


def test_postgrest_filter_injection_in_category_tag_rejected() -> None:
    client = _client_with_settings()

    bad_alt = client.post(
        "/v1/alternatives",
        json={
            "category_tag": "en:biscuits),source.eq.anything(",
            "restrictions": [],
        },
    )
    assert bad_alt.status_code == 422
    assert bad_alt.json()["error"]["code"] == "VALIDATION_ERROR"

    bad_contrib = client.post(
        "/v1/products",
        json={
            "barcode": "8690000088888",
            "name": "Test Ürün",
            "category_tag": "en:biscuits;DROP TABLE products",
            "quantity_unit": "g",
            "ingredients_text": "Pirinç unu, tuz.",
        },
    )
    assert bad_contrib.status_code == 422
    assert bad_contrib.json()["error"]["code"] == "VALIDATION_ERROR"


def test_oversized_inputs_and_invalid_restrictions_rejected() -> None:
    client = _client_with_settings()

    # 8000 karakter sınırı aşımı → 422
    huge = client.post(
        "/v1/analyses",
        json={
            "input_type": "manual",
            "ingredients_text": "a" * 8001,
            "restrictions": [],
        },
    )
    assert huge.status_code == 422

    # Hem restriction_code hem custom_term birlikte verilemez → 422
    both = client.post(
        "/v1/analyses",
        json={
            "input_type": "manual",
            "ingredients_text": "Pirinç unu, tuz.",
            "restrictions": [
                {
                    "restriction_code": "gluten",
                    "custom_term": "buğday",
                    "kind": "medical",
                }
            ],
        },
    )
    assert both.status_code == 422

    # Barkod analizinde barkod boş → 400 BARCODE_REQUIRED
    missing_barcode = client.post(
        "/v1/analyses",
        json={"input_type": "barcode", "barcode": "   ", "restrictions": []},
    )
    assert missing_barcode.status_code == 400
    assert missing_barcode.json()["error"]["code"] == "BARCODE_REQUIRED"


def test_no_catalog_product_response_uses_forbidden_safety_claims() -> None:
    """Tüm gerçek katalog ürünlerinde durum etiketi asla 'Güvenli' veya 'daha sağlıklı' içermez."""
    client = _client_with_settings(api_rate_limit_per_minute=0)
    catalog_products = load_brand_products_csv().products
    assert len(catalog_products) >= 20

    for product in catalog_products:
        resp = client.post(
            "/v1/analyses",
            json={
                "input_type": "barcode",
                "barcode": product.barcode,
                "restrictions": [
                    {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
                ],
            },
        )
        assert resp.status_code == 200
        body = resp.json()
        assert "güvenli" not in body["status_label_tr"].lower()
        assert "daha sağlıklı" not in body["status_label_tr"].lower()
        assert body["disclaimer_tr"]
