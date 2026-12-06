"""Aşama 3: Barkod sorgulama, OFF normalizasyonu, önbellek ve veri kalitesi testleri."""

from __future__ import annotations

import httpx
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.routers.products import get_off_client
from app.services.off_client import OpenFoodFactsClient
from app.services.off_normalizer import normalize_barcode, normalize_off_product


def _client_with_mock_off(
    handler,
    *,
    max_rpm: int = 12,
) -> tuple[TestClient, OpenFoodFactsClient]:
    settings = Settings(
        off_max_requests_per_minute=max_rpm,
        off_user_agent="FoodWiseTest/0.1 (test@example.com)",
    )
    off_client = OpenFoodFactsClient(
        settings,
        transport=httpx.MockTransport(handler),
    )
    test_app = create_app()
    test_app.dependency_overrides[get_off_client] = lambda: off_client
    return TestClient(test_app), off_client


def test_normalize_barcode_accepts_valid_and_rejects_invalid() -> None:
    assert normalize_barcode(" 869-0000 000001 ") == "8690000000001"
    assert normalize_barcode("12345678") == "12345678"
    assert normalize_barcode("12345") is None
    assert normalize_barcode("869abc12345") is None


def test_known_solid_product_normalized_and_cached() -> None:
    call_count = 0
    captured_user_agent = ""
    captured_fields = ""

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal call_count, captured_user_agent, captured_fields
        call_count += 1
        captured_user_agent = request.headers.get("User-Agent", "")
        captured_fields = request.url.params.get("fields", "")
        return httpx.Response(
            200,
            json={
                "status": 1,
                "product": {
                    "product_name_tr": "Kakaolu Bisküvi",
                    "brands": "Örnek Marka",
                    "quantity": "150 g",
                    "product_quantity": 150,
                    "product_quantity_unit": "g",
                    "categories_tags": ["en:snacks", "en:cocoa-biscuits"],
                    "ingredients_text_tr": "Buğday unu, şeker, kakao (%4), soya lesitini.",
                    "allergens_tags": ["en:gluten", "en:soybeans"],
                    "traces_tags": ["en:nuts", "en:milk"],
                    "nutrition_data_per": "100g",
                    "serving_size": "30 g",
                    "nutriments": {
                        "energy-kcal_100g": 480,
                        "fat_100g": 20,
                        "saturated-fat_100g": 9.5,
                        "carbohydrates_100g": 66,
                        "sugars_100g": 30,
                        "proteins_100g": 6,
                        "salt_100g": 0.6,
                        "energy-kcal_serving": 144,
                        "sugars_serving": 9,
                    },
                    "nutriscore_grade": "e",
                    "nova_group": 4,
                    "states_tags": ["en:ingredients-completed", "en:nutrition-facts-completed"],
                    "last_modified_t": 1773483600,
                },
            },
        )

    client, _ = _client_with_mock_off(handler)

    # 1. çağrı OFF'tan gelir
    first = client.get("/v1/products/8690000000001")
    assert first.status_code == 200
    body = first.json()

    assert "FoodWiseTest/0.1" in captured_user_agent
    assert "ingredients_text_tr" in captured_fields
    assert body["name"] == "Kakaolu Bisküvi"
    assert body["category_tag"] == "en:cocoa-biscuits"
    assert body["cached"] is False
    assert body["source"]["verification"] == "unverified"
    assert "ODbL" in body["source"]["attribution"]
    assert body["data_quality"]["ingredients"] == "sufficient"
    assert body["data_quality"]["nutrition"] == "sufficient"
    # 100 g ve porsiyon ayrı satırlar olarak dönmeli
    bases = [row["basis"] for row in body["nutrition"]]
    assert bases == ["per_100g", "per_serving"]
    assert body["nutrition"][1]["serving_label"] == "30 g"
    # Alerjen ve iz ayrımı korunmalı
    allergen_pairs = {(a["code"], a["type"]) for a in body["declared_allergens"]}
    assert ("gluten", "contains") in allergen_pairs
    assert ("nuts", "traces") in allergen_pairs

    # 2. çağrı önbellekten dönmeli (OFF'a tekrar gidilmemeli)
    second = client.get("/v1/products/8690000000001")
    assert second.status_code == 200
    assert second.json()["cached"] is True
    assert call_count == 1


def test_liquid_product_uses_per_100ml_not_per_100g() -> None:
    product = normalize_off_product(
        "8690000000002",
        {
            "product_name": "Çilekli Kefir",
            "quantity": "1 L",
            "product_quantity": 1000,
            "product_quantity_unit": "ml",
            "ingredients_text_tr": "Pastörize inek sütü, çilek püresi, kefir mayası.",
            "nutrition_data_per": "100g",  # OFF sıvılarda bile bazen 100g yazar
            "nutriments": {
                "energy-kcal_100g": 62,
                "fat_100g": 1.8,
                "saturated-fat_100g": 1.1,
                "sugars_100g": 7.5,
                "proteins_100g": 3.1,
                "salt_100g": 0.1,
            },
        },
    )
    assert len(product.nutrition) == 1
    assert product.nutrition[0].basis == "per_100ml"


def test_ambiguous_unit_is_never_guessed() -> None:
    product = normalize_off_product(
        "8690000000003",
        {
            "product_name": "Birimsiz Ürün",
            "ingredients_text_tr": "Su, şeker, aroma verici.",
            "nutriments": {
                "energy-kcal_100g": 45,
                "sugars_100g": 10,
            },
        },
    )
    assert product.nutrition == []
    assert product.data_quality.nutrition == "insufficient"
    assert any("100 g mı yoksa 100 ml" in msg for msg in product.data_quality.issues)


def test_missing_ingredients_marks_insufficient_quality() -> None:
    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "status": 1,
                "product": {
                    "product_name": "İçeriksiz Ürün",
                    "brands": "Test",
                    "quantity": "100 g",
                },
            },
        )

    client, _ = _client_with_mock_off(handler)
    response = client.get("/v1/products/8690000000009")

    assert response.status_code == 200
    body = response.json()
    assert body["ingredients_text"] is None
    assert body["data_quality"]["ingredients"] == "insufficient"
    assert body["data_quality"]["nutrition"] == "insufficient"


def test_unknown_product_returns_404_with_scan_label_suggestion() -> None:
    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(200, json={"status": 0, "status_verbose": "product not found"})

    client, _ = _client_with_mock_off(handler)
    response = client.get("/v1/products/8699999999999")

    assert response.status_code == 404
    err = response.json()["error"]
    assert err["code"] == "PRODUCT_NOT_FOUND"
    assert err["suggested_action"] == "SCAN_LABEL"


def test_invalid_barcode_returns_400() -> None:
    def handler(_request: httpx.Request) -> httpx.Response:
        raise AssertionError("Geçersiz barkodda OFF çağrılmamalı")

    client, _ = _client_with_mock_off(handler)
    response = client.get("/v1/products/abc-12")

    assert response.status_code == 400
    assert response.json()["error"]["code"] == "INVALID_BARCODE"


def test_off_timeout_returns_503_with_scan_label_suggestion() -> None:
    def handler(_request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("timeout")

    client, _ = _client_with_mock_off(handler)
    response = client.get("/v1/products/8690000000010")

    assert response.status_code == 503
    err = response.json()["error"]
    assert err["code"] == "OFF_TIMEOUT"
    assert err["suggested_action"] == "SCAN_LABEL"


def test_rate_limit_guard_blocks_excessive_requests() -> None:
    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(200, json={"status": 0})

    client, _ = _client_with_mock_off(handler, max_rpm=2)
    assert client.get("/v1/products/8690000000011").status_code == 404
    assert client.get("/v1/products/8690000000012").status_code == 404
    third = client.get("/v1/products/8690000000013")
    assert third.status_code == 429
    assert third.json()["error"]["code"] == "RATE_LIMITED"
