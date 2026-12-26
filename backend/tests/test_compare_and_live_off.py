"""Dinamik OFF kategori araması (izole kota/önbellek/fallback) ve serbest
2 ürün yan yana karşılaştırma (`POST /v1/compare`) testleri."""

from __future__ import annotations

import httpx
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.routers.products import get_off_client
from app.services.category_detector import detect_product_category
from app.services.off_client import OpenFoodFactsClient
from app.services.off_normalizer import normalize_off_product
from app.services.product_store import (
    ProductCatalogStore,
    get_product_store,
    resolve_category_family,
)


def _make_client_with_mock_off(
    handler,
    *,
    search_max_rpm: int = 8,
    barcode_max_rpm: int = 12,
    live_search_enabled: bool = True,
    background_warmup_enabled: bool = True,
    admin_api_key: str = "",
) -> tuple[TestClient, ProductCatalogStore, OpenFoodFactsClient]:
    settings = Settings(
        off_max_requests_per_minute=barcode_max_rpm,
        off_search_max_requests_per_minute=search_max_rpm,
        off_live_category_search_enabled=live_search_enabled,
        off_background_warmup_enabled=background_warmup_enabled,
        off_user_agent="FoodWiseTest/0.1 (test@example.com)",
        api_rate_limit_per_minute=0,
        admin_api_key=admin_api_key,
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
            slug = request.url.params.get("categories_tags_en")
            assert slug in ("hazelnut-spreads", "spreads")
            assert request.url.params.get("countries_tags_en") == "turkey"
            if slug != "hazelnut-spreads":
                return httpx.Response(200, json={"products": []})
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
    assert search_calls == 2  # hazelnut-spreads (< 3 aday) -> spreads üst dalı
    calls_after_first = search_calls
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
    assert search_calls == calls_after_first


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


def test_auto_category_detector_identifies_peanut_spread_and_blocks_family_leak() -> None:
    """Yer fıstığı kreması / sürülebilir çikolata otomatik tespit edilir; bisküvi/bitter havuzuna sızmaz."""
    detected = detect_product_category(
        product_name="Whey Proteinli Yer Fıstığı Kreması",
        ingredients_text="Kavrulmuş yer fıstığı (%70), peyniraltı suyu protein konsantresi, kakao tozu.",
    )
    assert detected is not None
    assert detected.category_tag == "en:peanut-butters"
    assert detected.label_tr == "Yer Fıstığı Ezmesi"
    assert "en:nut-butters" in detected.fallback_tags

    # Sürülebilir çikolata kreması yanlışlıkla bitter çikolata ailesine düşmemeli!
    assert resolve_category_family("en:chocolate-spreads") == "en:chocolate-spreads"
    assert resolve_category_family("en:peanut-butters") == "en:peanut-butters"
    assert resolve_category_family("en:yogurts") == "en:yogurts"

    # Barkodsuz analizde category_tag otomatik dolmalı
    client, _, _ = _make_client_with_mock_off(lambda _req: httpx.Response(404))
    an_resp = client.post(
        "/v1/analyses",
        json={
            "input_type": "manual",
            "product_name": "Whey Proteinli Yer Fıstığı Kreması",
            "ingredients_text": "Kavrulmuş yer fıstığı (%70), peyniraltı suyu protein konsantresi.",
            "restrictions": [],
        },
    )
    assert an_resp.status_code == 200
    assert an_resp.json()["category_tag"] == "en:peanut-butters"


def test_flavored_chips_and_snacks_do_not_misclassify_as_yogurt_cheese_or_honey() -> None:
    """'Yoğurt ve Soğan Aromalı Cips' yoğurt değil cips/patates cipsi olarak sınıflandırılmalıdır."""
    chips_with_potato = detect_product_category(
        product_name="Yoğurt ve Soğan Aromalı Cips",
        ingredients_text="Kurutulmuş patates, ayçiçek yağı, mısır unu, yoğurt tozu, soğan tozu, maltodekstrin, laktik asit, silikon dioksit.",
    )
    assert chips_with_potato is not None
    assert chips_with_potato.category_tag == "en:potato-chips"
    assert chips_with_potato.label_tr == "Patates Cipsi"
    assert "en:chips" in chips_with_potato.fallback_tags
    assert "en:salty-snacks" in chips_with_potato.fallback_tags

    chips_name_only = detect_product_category(
        product_name="Yoğurt ve Soğan Aromalı Cips",
        ingredients_text=None,
    )
    assert chips_name_only is not None
    assert chips_name_only.category_tag == "en:chips"
    assert "en:potato-chips" in chips_name_only.fallback_tags

    cheddar_corn = detect_product_category(
        product_name="Cheddar Peynirli Mısır Cipsi",
        ingredients_text="Mısır, ayçiçek yağı, peynir tozu.",
    )
    assert cheddar_corn is not None
    assert cheddar_corn.category_tag == "en:corn-chips"

    cheese_cracker = detect_product_category(
        product_name="Peynirli Kraker",
        ingredients_text="Buğday unu, peynir tozu.",
    )
    assert cheese_cracker is not None
    assert cheese_cracker.category_tag == "en:crackers"

    honey_biscuit = detect_product_category(
        product_name="Çiçek Ballı Bisküvi",
        ingredients_text="Buğday unu, bal.",
    )
    assert honey_biscuit is not None
    assert honey_biscuit.category_tag == "en:biscuits"

    choco_wafer = detect_product_category(
        product_name="Sütlü Çikolatalı Gofret",
        ingredients_text="Buğday unu, şeker, sütlü çikolata.",
    )
    assert choco_wafer is not None
    assert choco_wafer.category_tag == "en:wafers"

    # Gerçek yoğurt ve süt ürünleri hâlâ doğru eşleşmeli
    real_yogurt = detect_product_category(
        product_name="Süzme Yoğurt",
        ingredients_text="Pastörize inek sütü, yoğurt kültürü.",
    )
    assert real_yogurt is not None
    assert real_yogurt.category_tag == "en:yogurts"

    choco_milk = detect_product_category(
        product_name="Kakaolu Süt",
        ingredients_text="Pastörize inek sütü, şeker, kakao.",
    )
    assert choco_milk is not None
    assert choco_milk.category_tag == "en:chocolate-milks"


def test_barkodsuz_alternatives_auto_detects_and_expands_narrow_to_broad_off() -> None:
    """Barkodsuz yer fıstığı ezmesi için kategori sormadan önce dar, sonra üst dalda OFF arar; bisküvi getirmez."""
    searched_slugs: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if "/api/v2/search" in str(request.url):
            slug = request.url.params.get("categories_tags_en", "")
            searched_slugs.append(slug)
            if slug == "peanut-butters":
                return httpx.Response(
                    200,
                    json={
                        "products": [
                            {
                                "code": "8699300000001",
                                "product_name_tr": "Şekersiz %100 Yer Fıstığı Ezmesi",
                                "brands": "Fit Fıstık",
                                "quantity": "350 g",
                                "product_quantity": 350,
                                "product_quantity_unit": "g",
                                "categories_tags": ["en:nut-butters", "en:peanut-butters"],
                                "ingredients_text_tr": "Kavrulmuş yer fıstığı (%100).",
                                "nutrition_data_per": "100g",
                                "nutriments": {
                                    "energy-kcal_100g": 588,
                                    "fat_100g": 50.0,
                                    "saturated-fat_100g": 7.0,
                                    "sugars_100g": 4.0,
                                    "proteins_100g": 26.0,
                                    "salt_100g": 0.02,
                                },
                            }
                        ]
                    },
                )
            if slug == "nut-butters":
                return httpx.Response(
                    200,
                    json={
                        "products": [
                            {
                                "code": "8699300000002",
                                "product_name_tr": "Kavrulmuş Badem Ezmesi",
                                "brands": "Doğa Ezme",
                                "quantity": "300 g",
                                "product_quantity": 300,
                                "product_quantity_unit": "g",
                                "categories_tags": ["en:nut-butters"],
                                "ingredients_text_tr": "Badem (%100).",
                                "nutrition_data_per": "100g",
                                "nutriments": {
                                    "energy-kcal_100g": 614,
                                    "fat_100g": 55.0,
                                    "saturated-fat_100g": 4.2,
                                    "sugars_100g": 4.4,
                                    "proteins_100g": 21.0,
                                    "salt_100g": 0.01,
                                },
                            }
                        ]
                    },
                )
        return httpx.Response(404)

    client, _, _ = _make_client_with_mock_off(handler)
    resp = client.post(
        "/v1/alternatives",
        json={
            "target_name": "Whey Proteinli Yer Fıstığı Kreması",
            "target_ingredients_text": "Kavrulmuş yer fıstığı (%70), peyniraltı suyu protein konsantresi, şeker.",
            "restrictions": [],
            "sort_by": "protein",
        },
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["category_tag"] == "en:peanut-butters"
    assert body["category_label_tr"] == "Yer Fıstığı Ezmesi"
    assert searched_slugs == ["peanut-butters", "nut-butters"]
    barcodes = [a["barcode"] for a in body["alternatives"]]
    assert barcodes == ["8699300000001", "8699300000002"]


def test_off_search_uses_anonymous_safe_params_and_canonicalizes_subtags() -> None:
    """OFF sorgusu 503 tetikleyen hesap-kilitli parametreleri göndermez; alt/genel etiketleri kanonikleştirir."""
    captured_params: list[dict[str, str]] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if "/api/v2/search" in str(request.url):
            captured_params.append(dict(request.url.params))
            return httpx.Response(
                200,
                json={
                    "products": [
                        {
                            "code": "8699400000001",
                            "product_name_tr": "Yer Fıstığı Ezmesi 1",
                            "brands": "Marka 1",
                            "quantity": "315 g",
                            "product_quantity": 315,
                            "product_quantity_unit": "g",
                            "categories_tags": [
                                "en:spreads",
                                "en:nut-butters",
                                "en:peanut-butters",
                                "en:pure-peanut-butters",
                            ],
                            "ingredients_text_tr": "Kavrulmuş yer fıstığı (%100).",
                            "nutrition_data_per": "100g",
                            "nutriments": {
                                "energy-kcal_100g": 590,
                                "fat_100g": 50.0,
                                "saturated-fat_100g": 7.0,
                                "sugars_100g": 4.2,
                                "proteins_100g": 26.0,
                                "salt_100g": 0.02,
                            },
                        },
                        {
                            "code": "8699400000002",
                            "product_name_tr": "Yer Fıstığı Ezmesi 2",
                            "brands": "Marka 2",
                            "quantity": "315 g",
                            "product_quantity": 315,
                            "product_quantity_unit": "g",
                            "categories_tags": ["en:peanut-butters", "en:nut-butters"],
                            "ingredients_text_tr": "Kavrulmuş yer fıstığı (%90), bal (%10).",
                            "nutrition_data_per": "100g",
                            "nutriments": {
                                "energy-kcal_100g": 580,
                                "fat_100g": 46.0,
                                "saturated-fat_100g": 6.5,
                                "sugars_100g": 9.0,
                                "proteins_100g": 24.0,
                                "salt_100g": 0.02,
                            },
                        },
                        {
                            "code": "8699400000003",
                            "product_name_tr": "Yer Fıstığı Ezmesi 3",
                            "brands": "Marka 3",
                            "quantity": "1000 g",
                            "product_quantity": 1000,
                            "product_quantity_unit": "g",
                            "categories_tags": ["en:peanut-butters", "en:groceries"],
                            "ingredients_text_tr": "Kavrulmuş yer fıstığı (%100).",
                            "nutrition_data_per": "100g",
                            "nutriments": {
                                "energy-kcal_100g": 592,
                                "fat_100g": 51.0,
                                "saturated-fat_100g": 7.1,
                                "sugars_100g": 4.0,
                                "proteins_100g": 26.5,
                                "salt_100g": 0.01,
                            },
                        },
                    ]
                },
            )
        return httpx.Response(404)

    client, store, _ = _make_client_with_mock_off(handler)
    resp1 = client.post(
        "/v1/alternatives",
        json={
            "target_name": "Whey Proteinli Yer Fıstığı Kreması",
            "target_ingredients_text": "Yer fıstığı, peyniraltı suyu proteini.",
            "restrictions": [],
        },
    )
    assert resp1.status_code == 200
    assert len(resp1.json()["alternatives"]) == 3
    assert len(captured_params) == 1
    assert "sort_by" not in captured_params[0]
    assert "states_tags" not in captured_params[0]
    assert captured_params[0]["countries_tags_en"] == "turkey"

    # Önbellekteki tüm alt-etiketli ürünler kanonik `en:peanut-butters` olarak saklanmalı
    import asyncio

    cached_items = asyncio.run(store.list_candidates_for_category("en:peanut-butters"))
    assert len(cached_items) == 3
    assert all(p.category_tag == "en:peanut-butters" for p in cached_items)

    # 2. istekte doğrudan store'dan (>= 3) dönmeli, OFF'a hiç gitmemeli
    resp2 = client.post(
        "/v1/alternatives",
        json={
            "target_name": "Whey Proteinli Yer Fıstığı Kreması",
            "target_ingredients_text": "Yer fıstığı.",
            "restrictions": [],
        },
    )
    assert resp2.status_code == 200
    assert len(resp2.json()["alternatives"]) == 3
    assert len(captured_params) == 1


def test_off_search_falls_back_to_global_when_turkey_returns_zero() -> None:
    """Türkiye filtresi 0 tam ürün döndüğünde aynı dar kategori ülke filtresiz (global) aranır."""
    queries: list[tuple[str, str | None]] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if "/api/v2/search" in str(request.url):
            slug = request.url.params.get("categories_tags_en", "")
            country = request.url.params.get("countries_tags_en")
            queries.append((slug, country))
            if country == "turkey":
                return httpx.Response(200, json={"products": []})
            return httpx.Response(
                200,
                json={
                    "products": [
                        {
                            "code": f"869950000000{idx}",
                            "product_name_tr": f"Global Fıstık Ezmesi {idx}",
                            "brands": f"FıstıkCo {idx}",
                            "quantity": "350 g",
                            "product_quantity": 350,
                            "product_quantity_unit": "g",
                            "categories_tags": ["en:peanut-butters"],
                            "ingredients_text_tr": "Kavrulmuş yer fıstığı (%100).",
                            "nutrition_data_per": "100g",
                            "nutriments": {
                                "energy-kcal_100g": 595,
                                "fat_100g": 49.0,
                                "saturated-fat_100g": 6.8,
                                "sugars_100g": 4.5,
                                "proteins_100g": 27.0,
                                "salt_100g": 0.01,
                            },
                        }
                        for idx in (1, 2, 3)
                    ]
                },
            )
        return httpx.Response(404)

    client, _, _ = _make_client_with_mock_off(handler)
    resp = client.post(
        "/v1/alternatives",
        json={
            "target_name": "Whey Proteinli Yer Fıstığı Kreması",
            "target_ingredients_text": "Yer fıstığı.",
            "restrictions": [],
        },
    )
    assert resp.status_code == 200
    assert queries == [("peanut-butters", "turkey"), ("peanut-butters", None)]
    assert len(resp.json()["alternatives"]) == 3


def test_timeout_triggers_silent_background_warmup_without_user_error() -> None:
    """Canlı OFF zaman aşımında kullanıcıya teknik hata gösterilmez; arka plan ısıtma havuzu doldurur."""
    import asyncio

    calls = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal calls
        if "/api/v2/search" in str(request.url):
            calls += 1
            if calls == 1:
                raise httpx.ReadTimeout("Simulated live OFF timeout")
            return httpx.Response(
                200,
                json={
                    "products": [
                        {
                            "code": "8699600000001",
                            "product_name_tr": "Arka Plan Isıtmalı Fıstık Ezmesi",
                            "brands": "Züber",
                            "quantity": "315 g",
                            "product_quantity": 315,
                            "product_quantity_unit": "g",
                            "categories_tags": ["en:peanut-butters"],
                            "ingredients_text_tr": "Kavrulmuş yer fıstığı (%100).",
                            "nutrition_data_per": "100g",
                            "nutriments": {
                                "energy-kcal_100g": 598,
                                "fat_100g": 48.0,
                                "saturated-fat_100g": 7.2,
                                "sugars_100g": 5.0,
                                "proteins_100g": 25.0,
                                "salt_100g": 0.01,
                            },
                        }
                    ]
                },
            )
        return httpx.Response(404)

    async def _run_async_flow() -> None:
        settings = Settings(
            off_live_category_search_enabled=True,
            off_background_warmup_enabled=True,
            off_search_max_requests_per_minute=8,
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

        async with httpx.AsyncClient(
            transport=httpx.ASGITransport(app=app),
            base_url="http://testserver",
        ) as async_client:
            # 1) İlk canlı istek zaman aşımına düşer ama kullanıcıya teknik hata GÖSTERİLMEZ
            resp1 = await async_client.post(
                "/v1/alternatives",
                json={
                    "target_name": "Whey Proteinli Yer Fıstığı Kreması",
                    "target_ingredients_text": "Yer fıstığı.",
                    "restrictions": [],
                },
            )
            assert resp1.status_code == 200
            body1 = resp1.json()
            assert body1["alternatives"] == []
            msg_lower = body1["message_tr"].lower()
            assert "zaman aşımı" not in msg_lower
            assert "timeout" not in msg_lower
            assert "open food facts" not in msg_lower

            # Arka plan ısıtma görevlerinin tamamlanmasını bekle
            if off_client._warmup_tasks:
                await asyncio.gather(*list(off_client._warmup_tasks))

            # 2) Havuz arkada dolduğu için sonraki istekte ürün artık hazır!
            cached = await store.list_candidates_for_category("en:peanut-butters")
            assert len(cached) == 1
            assert cached[0].barcode == "8699600000001"

            metrics = off_client.get_search_metrics()
            assert metrics["counters"]["timeout_count"] == 1
            assert metrics["counters"]["warmup_scheduled_count"] == 1
            assert metrics["counters"]["warmup_succeeded_count"] == 1
            assert metrics["in_flight_warmups"] == []

    asyncio.run(_run_async_flow())


def test_admin_off_metrics_endpoint_auth_and_telemetry() -> None:
    """/v1/admin/off-metrics yalnızca geçerli X-Admin-Key ile açılır ve telemetri döner."""

    def handler(request: httpx.Request) -> httpx.Response:
        if "/api/v2/search" in str(request.url):
            raise httpx.ReadTimeout("timeout")
        return httpx.Response(404)

    # 1) ADMIN_API_KEY tanımlı değilse 503
    client_no_key, _, _ = _make_client_with_mock_off(
        handler,
        background_warmup_enabled=False,
        admin_api_key="",
    )
    r_503 = client_no_key.get("/v1/admin/off-metrics")
    assert r_503.status_code == 503

    # 2) Yanlış anahtar -> 403, doğru anahtar -> 200 + no-store + telemetri
    client, _, _ = _make_client_with_mock_off(
        handler,
        background_warmup_enabled=False,
        admin_api_key="super-secret-admin-key",
    )
    assert client.get("/v1/admin/off-metrics").status_code == 403
    assert (
        client.get(
            "/v1/admin/off-metrics", headers={"X-Admin-Key": "wrong"}
        ).status_code
        == 403
    )

    client.post(
        "/v1/alternatives",
        json={"category_tag": "en:peanut-butters", "restrictions": []},
    )
    r_ok = client.get(
        "/v1/admin/off-metrics",
        headers={"X-Admin-Key": "super-secret-admin-key"},
    )
    assert r_ok.status_code == 200
    assert r_ok.headers.get("cache-control") == "no-store"
    metrics = r_ok.json()
    assert metrics["counters"]["timeout_count"] == 1
    assert metrics["empty_or_failed_by_category"]["en:peanut-butters"] == 1
    assert len(metrics["recent_events"]) == 1
    assert metrics["recent_events"][0]["status"] == "timeout"

