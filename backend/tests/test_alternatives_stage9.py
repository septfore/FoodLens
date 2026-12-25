"""Aşama 9: Alternatif ürün önerisi, birim karışmaması, yetersiz veri koruması
ve ortak ürün/besin katkısı (`POST /v1/products`) testleri."""

from __future__ import annotations

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.routers.products import get_submission_gemini_client
from app.schemas.product import (
    NutritionFactsItem,
    ProductDataQuality,
    ProductQuantity,
    ProductResponse,
    ProductSourceInfo,
)
from app.schemas.restriction import UserRestrictionInput
from app.services.alternatives import (
    NO_ALTERNATIVES_MESSAGE_TR,
    NO_CATEGORY_MESSAGE_TR,
    find_alternatives,
)
from app.services.dictionary_loader import get_ingredient_dictionary
from app.services.gemini_client import GeminiClient
from app.services.product_store import ProductCatalogStore, get_product_store
from app.services.submission_store import SubmissionStore, get_submission_store

_TEST_ADMIN_KEY = "test-admin-secret-key"


def _make_app_client() -> TestClient:
    # Aşama 9 birim testleri izole demo_products.json test fixture'ı ile çalışır;
    # canlı uygulama (varsayılan) yalnızca gerçek OFF Türkiye CSV + Supabase kullanır.
    settings = Settings(
        admin_api_key=_TEST_ADMIN_KEY,
        gemini_enabled=False,
        gemini_api_key="",
        api_rate_limit_per_minute=0,
    )
    store = ProductCatalogStore(
        supabase_db=None,
        include_demo_products=True,
        include_brand_csv=False,
    )
    sub_store = SubmissionStore(supabase_db=None)
    app = create_app(settings_override=settings)
    app.dependency_overrides[get_product_store] = lambda: store
    app.dependency_overrides[get_submission_store] = lambda: sub_store
    app.dependency_overrides[get_submission_gemini_client] = lambda: GeminiClient(settings)
    return TestClient(app)


def test_unit_mismatch_and_per_serving_are_never_mixed() -> None:
    """100 g ürünle 100 ml veya yalnızca porsiyon verili aday asla karşılaştırılmaz."""
    dictionary = get_ingredient_dictionary()
    liquid_candidate = ProductResponse(
        barcode="8699000000001",
        name="Sıvı Bisküvi İçecek (100 ml)",
        category_tag="en:biscuits",
        quantity=ProductQuantity(value=250, unit="ml", raw="250 ml"),
        ingredients_text="Su, pirinç unu, şeker, tuz.",
        nutrition=[
            NutritionFactsItem(basis="per_100ml", energy_kcal=80, sugars_g=5.0)
        ],
        data_quality=ProductDataQuality(
            ingredients="sufficient", nutrition="sufficient"
        ),
        source=ProductSourceInfo(
            type="curated",
            label_tr="Katalog",
            verification="curated",
            attribution="Test",
        ),
    )
    serving_only_candidate = ProductResponse(
        barcode="8699000000002",
        name="Yalnızca Porsiyon Verili Bisküvi",
        category_tag="en:biscuits",
        quantity=ProductQuantity(value=120, unit="g", raw="120 g"),
        ingredients_text="Pirinç unu, şeker, tuz.",
        nutrition=[
            NutritionFactsItem(
                basis="per_serving",
                serving_label="30 g",
                energy_kcal=120,
                sugars_g=4.0,
            )
        ],
        data_quality=ProductDataQuality(
            ingredients="sufficient", nutrition="partial"
        ),
        source=ProductSourceInfo(
            type="curated",
            label_tr="Katalog",
            verification="curated",
            attribution="Test",
        ),
    )
    insufficient_candidate = ProductResponse(
        barcode="8699000000003",
        name="İçeriği Eksik Bisküvi",
        category_tag="en:biscuits",
        quantity=ProductQuantity(value=100, unit="g", raw="100 g"),
        ingredients_text=None,
        nutrition=[
            NutritionFactsItem(basis="per_100g", energy_kcal=400, sugars_g=10.0)
        ],
        data_quality=ProductDataQuality(
            ingredients="insufficient", nutrition="sufficient"
        ),
        source=ProductSourceInfo(
            type="curated",
            label_tr="Katalog",
            verification="curated",
            attribution="Test",
        ),
    )

    result = find_alternatives(
        category_tag="en:biscuits",
        candidates=[
            liquid_candidate,
            serving_only_candidate,
            insufficient_candidate,
        ],
        restrictions=[
            UserRestrictionInput(restriction_code="gluten", kind="medical", warn_traces=True),
        ],
        dictionary=dictionary,
        comparison_basis="per_100g",
        target_nutrition=NutritionFactsItem(basis="per_100g", sugars_g=30.0),
    )

    assert result.alternatives == []
    assert result.excluded_count.insufficient_data == 3
    assert result.message_tr == NO_ALTERNATIVES_MESSAGE_TR


def test_missing_category_returns_empty_alternatives_with_clear_message() -> None:
    dictionary = get_ingredient_dictionary()
    result = find_alternatives(
        category_tag=None,
        candidates=[],
        restrictions=[],
        dictionary=dictionary,
    )
    assert result.alternatives == []
    assert result.message_tr == NO_CATEGORY_MESSAGE_TR


def test_biscuit_alternatives_filter_allergens_and_compute_nutrition_diff() -> None:
    """Glüten + fındık kısıtlamalı kullanıcıya buğday/fındık elenir, farklar hesaplanır."""
    client = _make_app_client()

    resp = client.post(
        "/v1/products/8690000001000/alternatives?limit=5",
        json={
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
                {"restriction_code": "nuts", "kind": "allergy", "warn_traces": True},
            ]
        },
    )
    assert resp.status_code == 200
    body = resp.json()

    assert body["category_tag"] == "en:biscuits"
    assert body["comparison_basis"] == "per_100g"
    assert body["excluded_count"]["conflict"] >= 1  # Fındıklı tam buğdaylı elendi
    assert "karşılaştırmadır" in body["message_tr"]
    assert "daha sağlıklı" not in body["message_tr"].lower()

    alts = body["alternatives"]
    assert len(alts) == 2
    # Nutri-Score B (8690000001001) önce, C (8690000001002) sonra gelmeli
    assert alts[0]["barcode"] == "8690000001001"
    assert alts[0]["status_for_user"] == "NO_CONFLICT_FOUND"
    assert alts[0]["nutrition_diff"]["sugars_g"] == -14.0
    assert alts[0]["nutrition_diff"]["saturated_fat_g"] == -7.4
    assert alts[0]["nutrition_diff"]["energy_kcal"] == -60.0
    assert any(
        "çapraz bulaşma bilgisi bulunamadı" in note for note in alts[0]["notes_tr"]
    )
    assert alts[1]["barcode"] == "8690000001002"


def test_dairy_100ml_alternatives_respect_lactose_vs_milk_and_trace_warnings() -> None:
    """Sıvı 100 ml süt kategorisinde laktoz vs süt alerjisi ve iz uyarısı doğru ayrışır."""
    client = _make_app_client()

    # 1. Laktoz intoleransı + fındık alerjisi (iz açık):
    #    - Çilekli Kefir (fındık izi var) elenir (trace_warning)
    #    - Laktozsuz Süt + Hindistan Cevizi İçeceği + Pirinç İçeceği kalır
    lactose_resp = client.post(
        "/v1/products/8690000003001/alternatives",
        json={
            "restrictions": [
                {"restriction_code": "lactose", "kind": "intolerance", "warn_traces": False},
                {"restriction_code": "nuts", "kind": "allergy", "warn_traces": True},
            ]
        },
    )
    assert lactose_resp.status_code == 200
    l_body = lactose_resp.json()
    assert l_body["comparison_basis"] == "per_100ml"
    assert l_body["excluded_count"]["trace_warning"] == 1
    l_barcodes = {a["barcode"] for a in l_body["alternatives"]}
    assert "8690000003002" in l_barcodes  # Laktozsuz süt laktoz intoleransı için kalır
    assert "8690000003003" in l_barcodes  # Hindistan cevizi içeceği kalır
    assert "8690000003005" not in l_barcodes  # Kefir fındık izi yüzünden elendi

    # 2. Süt alerjisi: Laktozsuz süt de süt proteini içerdiği için elenmeli!
    milk_resp = client.post(
        "/v1/products/8690000003001/alternatives",
        json={
            "restrictions": [
                {"restriction_code": "milk", "kind": "allergy", "warn_traces": True},
            ]
        },
    )
    assert milk_resp.status_code == 200
    m_barcodes = {a["barcode"] for a in milk_resp.json()["alternatives"]}
    assert "8690000003002" not in m_barcodes
    assert m_barcodes == {"8690000003003", "8690000003004"}


def test_product_contribution_updates_catalog_analysis_and_alternatives_pool() -> None:
    """POST /v1/products ile eklenen ürün barkodla bulunur, analizlenir ve alternatiflere girer."""
    client = _make_app_client()

    create_resp = client.post(
        "/v1/products",
        json={
            "barcode": "8690000099999",
            "name": "Özel Glütensiz Pirinç Bisküvisi",
            "brand": "Ev Yapımı Katalog",
            "category_tag": "en:biscuits",
            "quantity_value": 100,
            "quantity_unit": "g",
            "ingredients_text": "Pirinç unu, hurma ezmesi, zeytinyağı, deniz tuzu.",
            "energy_kcal": 380,
            "fat_g": 8.0,
            "saturated_fat_g": 1.2,
            "carbohydrates_g": 68.0,
            "sugars_g": 9.0,
            "fiber_g": 6.0,
            "protein_g": 6.5,
            "salt_g": 0.2,
            "nutriscore_grade": "A",
            "nova_group": 2,
        },
    )
    assert create_resp.status_code == 200
    c_body = create_resp.json()
    assert c_body["moderation_status"] == "pending"
    assert c_body["submission_id"]
    assert c_body["product"]["barcode"] == "8690000099999"
    assert c_body["product"]["data_quality"]["ingredients"] == "sufficient"
    assert c_body["product"]["data_quality"]["nutrition"] == "sufficient"

    # Yönetici onayından sonra ortak kataloğa (`curated`) terfi etmeli
    approve_resp = client.post(
        f"/v1/admin/submissions/{c_body['submission_id']}/approve",
        headers={"X-Admin-Key": _TEST_ADMIN_KEY},
        json={"reviewer_note": "Ambalaj doğrulandı."},
    )
    assert approve_resp.status_code == 200
    assert approve_resp.json()["submission"]["status"] == "approved"

    # 1. Barkodla geri okunabilmeli
    get_resp = client.get("/v1/products/8690000099999")
    assert get_resp.status_code == 200
    assert get_resp.json()["name"] == "Özel Glütensiz Pirinç Bisküvisi"

    # 2. Analizde besin kalitesi sufficient ve kategori korunmalı
    analysis_resp = client.post(
        "/v1/analyses",
        json={
            "input_type": "barcode",
            "barcode": "8690000099999",
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ],
        },
    )
    assert analysis_resp.status_code == 200
    a_body = analysis_resp.json()
    assert a_body["overall_status"] == "NO_CONFLICT_FOUND"
    assert a_body["category_tag"] == "en:biscuits"
    assert a_body["data_quality"]["nutrition"] == "sufficient"

    # 3. Klasik bisküvi için alternatiflerde 1. sırada (Nutri-Score A, en düşük şeker!) çıkmalı
    alt_resp = client.post(
        "/v1/products/8690000001000/alternatives",
        json={
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ]
        },
    )
    assert alt_resp.status_code == 200
    assert alt_resp.json()["alternatives"][0]["barcode"] == "8690000099999"


def test_category_alternatives_and_categories_list_endpoints() -> None:
    """Barkodsuz etiket analizleri için GET /v1/categories ve POST /v1/alternatives çalışır."""
    client = _make_app_client()

    cat_resp = client.get("/v1/categories")
    assert cat_resp.status_code == 200
    tags = {c["tag"] for c in cat_resp.json()["categories"]}
    assert {"en:biscuits", "en:chocolates", "en:dairy", "en:breads"}.issubset(tags)

    alt_resp = client.post(
        "/v1/alternatives",
        json={
            "category_tag": "en:breads",
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ],
        },
    )
    assert alt_resp.status_code == 200
    body = alt_resp.json()
    assert body["comparison_basis"] == "per_100g"
    barcodes = {a["barcode"] for a in body["alternatives"]}
    assert "8690000004001" not in barcodes  # Tam buğday ekmeği elendi
    assert {"8690000004002", "8690000004003"}.issubset(barcodes)
