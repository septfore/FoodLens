"""Dinamik OFF kategori araması (izole kota/önbellek/fallback) ve serbest
2 ürün yan yana karşılaştırma (`POST /v1/compare`) testleri."""

from __future__ import annotations

import httpx
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.routers.products import get_off_client
from app.services.off_client import OpenFoodFactsClient
from app.services.off_normalizer import normalize_off_product
from app.services.product_store import ProductCatalogStore, get_product_store


def _make_client_with_mock_off(
    handler,
    *,
    search_max_rpm: int = 8,
    barcode_max_rpm: int = 12,
    live_search_enabled: bool = True,
) -> tuple[TestClient, ProductCatalogStore, OpenFoodFactsClient]:
    settings = Settings(
        off_max_requests_per_minute=barcode_max_rpm,
        off_search_max_requests_per_minute=search_max_rpm,
        off_live_category_search_enabled=live_search_enabled,
        off_user_agent="FoodWiseTest/0.1 (test@example.com)",
        api_rate_limit_per_minute=0,
    )
    off_client = OpenFoodFactsClient(
        settings,
        transport=httpx.MockTransport(handler),
    )
    store = ProductCatalogStore(supabase_db=None, include_brand_csv=True)
    app = create_app(settings_override=settings)
    app.dependency_overrides[get_off_client] = lambda: off_client
    app.dependency_overrides[get_product_store] = lambda: store
    return TestClient(app), store, off_client


def test_normalizer_prefers_en_category_tag_over_trailing_tr_tag() -> None:
    product = normalize_off_product(
        "8690000123456",
        {
            "product_name_tr": "Kakaolu Fındık Kreması",
            "quantity": "400 g",
            "categories_tags": [
                "en:spreads",
                "en:hazelnut-spreads",
                "tr:kakaolu-findik-kremasi",
            ],
            "ingredients_text_tr": "Şeker, bitkisel yağ (palm), fındık (%13), kakao tozu.",
        },
    )
    assert product.category_tag == "en:hazelnut-spreads"


def test_live_off_category_search_enriches_unknown_category_and_caches() -> None:
    """Supabase'te olmayan bir kategoride (en:hazelnut-spreads) canlı OFF araması
    gerçek markaları çeker, filtreler ve önbellekler."""
    search_calls = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal search_calls
        if "/api/v2/product/3017620422003" in str(request.url):
            return httpx.Response(
                200,
                json={
                    "status": 1,
                    "product": {
                        "product_name_tr": "Nutella Fındık Kreması",
                        "brands": "Ferrero",
                        "quantity": "400 g",
                        "product_quantity": 400,
                        "product_quantity_unit": "g",
                        "categories_tags": ["en:spreads", "en:hazelnut-spreads"],
                        "ingredients_text_tr": "Şeker, bitkisel yağ (palm), fındık (%13), yağsız süt tozu, yağı azaltılmış kakao tozu, emülgatör (soya lesitini).",
                        "nutrition_data_per": "100g",
                        "nutriments": {
                            "energy-kcal_100g": 539,
                            "fat_100g": 30.9,
                            "saturated-fat_100g": 10.6,
                            "carbohydrates_100g": 57.5,
                            "sugars_100g": 56.3,
                            "proteins_100g": 6.3,
                            "salt_100g": 0.11,
                        },
                        "nutriscore_grade": "e",
                        "nova_group": 4,
                    },
                },
            )

        if "/api/v2/search" in str(request.url):
            search_calls += 1
            assert request.url.params.get("categories_tags_en") == "hazelnut-spreads"
            assert request.url.params.get("countries_tags_en") == "turkey"
            return httpx.Response(
                200,
                json={
                    "products": [
                        # Aday 1: Temiz, palm yağsız, şekersiz hurmalı krema (geçmeli!)
                        {
                            "code": "8699100000001",
                            "product_name_tr": "Palm Yağsız Kakao Fındık Kreması",
                            "brands": "Doğa Krema",
                            "quantity": "300 g",
                            "product_quantity": 300,
                            "product_quantity_unit": "g",
                            "categories_tags": ["en:hazelnut-spreads"],
                            "ingredients_text_tr": "Fındık (%40), hurma ezmesi, kakao tozu, ayçiçek yağı.",
                            "nutrition_data_per": "100g",
                            "nutriments": {
                                "energy-kcal_100g": 465,
                                "fat_100g": 24.0,
                                "saturated-fat_100g": 3.2,
                                "carbohydrates_100g": 45.0,
                                "sugars_100g": 28.0,
                                "proteins_100g": 9.5,
                                "salt_100g": 0.05,
                            },
                            "nutriscore_grade": "c",
                            "nova_group": 3,
                        },
                        # Aday 2: Yer fıstıklı krema -> peanut kısıtlamasında elenmeli!
                        {
                            "code": "8699100000002",
                            "product_name_tr": "Yer Fıstıklı Kakaolu Krema",
                            "brands": "Fıstık Evi",
                            "quantity": "300 g",
                            "product_quantity": 300,
                            "product_quantity_unit": "g",
                            "categories_tags": ["en:hazelnut-spreads"],
                            "ingredients_text_tr": "Yer fıstığı, şeker, kakao tozu.",
                            "nutrition_data_per": "100g",
                            "nutriments": {
                                "energy-kcal_100g": 520,
                                "fat_100g": 29.0,
                                "sugars_100g": 22.0,
                            },
                        },
                        # Aday 3: İçeriği boş -> otomatik atlanmalı!
                        {
                            "code": "8699100000003",
                            "product_name_tr": "İçeriksiz Krema",
                            "quantity": "300 g",
                            "nutriments": {"energy-kcal_100g": 500},
                        },
                    ]
                },
            )
        return httpx.Response(404)

    client, _, _ = _make_client_with_mock_off(handler)

    resp = client.post(
        "/v1/products/3017620422003/alternatives",
        json={
            "restrictions": [
                {"restriction_code": "peanut", "kind": "allergy", "warn_traces": True}
            ],
            "sort_by": "sugars",
        },
    )
    assert resp.status_code == 200
    body = resp.json()
    assert search_calls == 1
    assert body["comparison_mode"] == "category"
    assert body["category_tag"] == "en:hazelnut-spreads"
    assert body["excluded_count"]["conflict"] == 1
    assert len(body["alternatives"]) == 1
    alt = body["alternatives"][0]
    assert alt["barcode"] == "8699100000001"
    assert alt["source"]["verification"] == "unverified"
    assert "Palm yağı yok" in alt["ingredient_diff"]["absent_in_candidate_tr"]
    assert "İlave şeker yok" in alt["ingredient_diff"]["absent_in_candidate_tr"]
    assert alt["nutrition_diff"]["sugars_g"] == -28.3

    # 2. çağrıda arama önbellekten dönmeli (OFF'a tekrar istek atılmamalı!)
    resp2 = client.post(
        "/v1/products/3017620422003/alternatives",
        json={"restrictions": []},
    )
    assert resp2.status_code == 200
    assert search_calls == 1


def test_live_off_search_isolated_rate_limit_and_graceful_fallback_on_timeout() -> None:
    """Arama kotası barkod kotasını tüketmez, birim-duyarlı tetiklenir ve zaman aşımında 503 patlatmaz."""
    search_attempts = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal search_attempts
        if "/api/v2/search" in str(request.url):
            search_attempts += 1
            raise httpx.ReadTimeout("OFF search timed out")
        if "/api/v2/product/8699200000001" in str(request.url):
            return httpx.Response(
                200,
                json={
                    "status": 1,
                    "product": {
                        "product_name_tr": "Test Yoğurt",
                        "quantity": "500 g",
                        "product_quantity": 500,
                        "product_quantity_unit": "g",
                        "categories_tags": ["en:yogurts"],
                        "ingredients_text_tr": "Pastörize inek sütü, yoğurt kültürü.",
                        "nutrition_data_per": "100g",
                        "nutriments": {"energy-kcal_100g": 65, "fat_g": 3.5},
                    },
                },
            )
        return httpx.Response(404)

    client, _, _ = _make_client_with_mock_off(
        handler,
        search_max_rpm=1,
        barcode_max_rpm=2,
    )

    # 1) Katı yoğurt (per_100g) arandığında sıvı sütler (per_100ml) sayacı doldurmamalı;
    #    canlı OFF araması tetiklenip zaman aşımında bile 200 + boş liste dönmeli.
    alt_resp = client.post(
        "/v1/alternatives",
        json={
            "category_tag": "en:yogurts",
            "comparison_basis": "per_100g",
            "restrictions": [],
        },
    )
    assert alt_resp.status_code == 200
    assert alt_resp.json()["alternatives"] == []
    assert search_attempts == 1

    # 2) search_max_rpm=1 dolduğu için ikinci farklı kategori araması OFF'a gitmeden atlanmalı
    alt_resp_2 = client.post(
        "/v1/alternatives",
        json={"category_tag": "en:potato-chips", "restrictions": []},
    )
    assert alt_resp_2.status_code == 200
    assert search_attempts == 1

    # 3) Barkod kotası arama kotasından tamamen izole kalmalı
    prod_resp = client.get("/v1/products/8699200000001")
    assert prod_resp.status_code == 200
    assert prod_resp.json()["name"] == "Test Yoğurt"


def test_live_off_search_never_overwrites_curated_products() -> None:
    """OFF araması mevcut küratörlü bir barkodu döndürse bile küratörlü kayıt korunur."""
    import asyncio

    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(404)

    _, store, _ = _make_client_with_mock_off(handler)
    original = asyncio.run(store.get_by_barcode("86903103"))
    assert original is not None
    assert original.source.type == "curated"

    off_duplicate = normalize_off_product(
        "86903103",
        {
            "product_name_tr": "Bozulmuş OFF Kopyası",
            "quantity": "200 ml",
            "ingredients_text_tr": "Su.",
        },
    )
    asyncio.run(store.cache_off_products([off_duplicate]))

    after = asyncio.run(store.get_by_barcode("86903103"))
    assert after is not None
    assert after.source.type == "curated"
    assert after.name == original.name


def test_compare_two_real_barcodes_same_unit_and_pack_diff() -> None:
    """POST /v1/compare aynı ölçü temelindeki iki gerçek ürünü 100 ml + 1 paket farkıyla kıyaslar."""

    def handler(_request: httpx.Request) -> httpx.Response:
        raise AssertionError("Küratörlü ürünlerde OFF'a gidilmemeli")

    client, _, _ = _make_client_with_mock_off(handler)

    resp = client.post(
        "/v1/compare",
        json={
            "product_a": {"barcode": "86903103"},  # Pınar Süt 200 ml (yağ 3.3 g)
            "product_b": {"barcode": "8690504096009"},  # İçim Süt 200 ml (yağ 3.0 g)
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True}
            ],
        },
    )
    assert resp.status_code == 200
    assert resp.headers.get("cache-control") == "no-store"

    body = resp.json()
    assert body["units_compatible"] is True
    assert body["comparison_basis"] == "per_100ml"
    assert body["product_a"]["brand"] == "Pınar"
    assert body["product_b"]["brand"] == "İçim"
    assert body["product_a"]["overall_status"] == "NO_CONFLICT_FOUND"
    assert body["product_b"]["overall_status"] == "NO_CONFLICT_FOUND"
    assert body["nutrition_diff_b_minus_a"]["fat_g"] == -0.3
    assert body["pack_nutrition_diff_b_minus_a"]["fat_g"] == -0.6
    assert "güvenli" not in body["product_a"]["status_label_tr"].lower()
    assert "daha sağlıklı" not in body["disclaimer_tr"].lower()


def test_compare_incompatible_units_never_computes_numeric_diff() -> None:
    """100 g ürün ile 100 ml ürün yan yana kıyaslandığında sayısal fark ASLA hesaplanmaz."""

    def handler(_request: httpx.Request) -> httpx.Response:
        raise AssertionError("Küratörlü ürünlerde OFF'a gidilmemeli")

    client, _, _ = _make_client_with_mock_off(handler)

    resp = client.post(
        "/v1/compare",
        json={
            "product_a": {"barcode": "8690504114598"},  # Ülker Biskrem 184 g (100 g)
            "product_b": {"barcode": "86903103"},  # Pınar Süt 200 ml (100 ml)
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True}
            ],
        },
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["units_compatible"] is False
    assert body["comparison_basis"] is None
    assert body["nutrition_diff_b_minus_a"] is None
    assert body["pack_nutrition_diff_b_minus_a"] is None
    assert "Ölçü birimleri farklı" in body["unit_compatibility_note_tr"]
    assert body["product_a"]["overall_status"] == "CONFLICT"
    assert body["product_b"]["overall_status"] == "NO_CONFLICT_FOUND"
    assert "Palm yağı yok" in body["ingredient_diff_b_vs_a"]["absent_in_candidate_tr"]


def test_compare_two_barkodsuz_ocr_labels_computes_symmetrical_diffs() -> None:
    """Barkodsuz ve besin tablosuz iki OCR etiketi simetrik içerik ve kısıtlama farkıyla kıyaslanır."""

    def handler(_request: httpx.Request) -> httpx.Response:
        raise AssertionError("Barkodsuz kıyaslamada OFF'a gidilmemeli")

    client, _, _ = _make_client_with_mock_off(handler)

    resp = client.post(
        "/v1/compare",
        json={
            "product_a": {
                "name": "Etiket A (Palm Yağlı)",
                "ingredients_text": "Buğday unu, şeker, bitkisel yağ (palm), emülgatör (yağ asitlerinin mono ve digliseritleri, E471), tuz.",
                "source_label_tr": "Etiket Fotoğrafı (Onaylı Metin)",
            },
            "product_b": {
                "name": "Etiket B (Hurmalı)",
                "ingredients_text": "Pirinç unu, hurma ezmesi, zeytinyağı, kakao tozu, deniz tuzu.",
                "source_label_tr": "Etiket Fotoğrafı (Onaylı Metin)",
            },
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True}
            ],
        },
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["units_compatible"] is False
    assert body["nutrition_diff_b_minus_a"] is None
    assert body["product_a"]["overall_status"] == "CONFLICT"
    assert body["product_b"]["overall_status"] == "NO_CONFLICT_FOUND"
    assert body["product_a"]["additive_count"] == 1
    assert body["product_b"]["additive_count"] == 0
    absent_in_b = body["ingredient_diff_b_vs_a"]["absent_in_candidate_tr"]
    assert "Palm yağı yok" in absent_in_b
    assert "İlave şeker yok" in absent_in_b
    assert "Emülgatör (E471) yok" in absent_in_b
    assert "Glüten kaynağı yok" in absent_in_b


def test_compare_validation_rejects_empty_product_slot() -> None:
    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(404)

    client, _, _ = _make_client_with_mock_off(handler)
    resp = client.post(
        "/v1/compare",
        json={
            "product_a": {"name": "Sadece İsim"},
            "product_b": {"barcode": "86903103"},
            "restrictions": [],
        },
    )
    assert resp.status_code == 422
    assert resp.json()["error"]["code"] == "VALIDATION_ERROR"
