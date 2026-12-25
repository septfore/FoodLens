"""Gerçek Open Food Facts Türkiye ürünleriyle marka bazlı aynı ürün
karşılaştırması, CSV doğrulama, içerik farkı ve öncelik sıralaması testleri."""

from __future__ import annotations

from pathlib import Path

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.routers.products import get_submission_gemini_client
from app.schemas.alternative import NutritionDiffOut, ProductGroupOut
from app.schemas.product import (
    NutritionFactsItem,
    ProductDataQuality,
    ProductQuantity,
    ProductResponse,
    ProductSourceInfo,
)
from app.services.alternatives import find_alternatives
from app.services.dictionary_loader import get_ingredient_dictionary
from app.services.gemini_client import GeminiClient
from app.services.ingredient_diff import compute_ingredient_diff
from app.services.product_store import (
    ProductCatalogStore,
    get_product_store,
    load_brand_products_csv,
)
from app.services.submission_store import SubmissionStore, get_submission_store

_TEST_ADMIN_KEY = "test-brand-admin-key"


def _make_brand_client() -> TestClient:
    settings = Settings(
        admin_api_key=_TEST_ADMIN_KEY,
        gemini_enabled=False,
        gemini_api_key="",
        api_rate_limit_per_minute=0,
    )
    store = ProductCatalogStore(supabase_db=None, include_brand_csv=True)
    sub_store = SubmissionStore(supabase_db=None)
    app = create_app(settings_override=settings)
    app.dependency_overrides[get_product_store] = lambda: store
    app.dependency_overrides[get_submission_store] = lambda: sub_store
    app.dependency_overrides[get_submission_gemini_client] = lambda: GeminiClient(settings)
    return TestClient(app)


def test_curated_brand_csv_loads_cleanly_with_full_dictionary_coverage() -> None:
    """`database/seed/curated_brand_products.csv` gerçek OFF Türkiye ürünleriyle hatasız yüklenir."""
    result = load_brand_products_csv()

    assert result.errors == []
    assert result.unknown_ingredients_by_barcode == {}
    assert len(result.groups) >= 6
    assert len(result.products) == 27

    group_keys = {g.key for g in result.groups}
    assert {
        "milk_plain_200ml",
        "milk_plain_1l",
        "milk_cocoa_200ml",
        "biscuit_cocoa_classic",
        "chocolate_dark",
        "cracker_bread",
    }.issubset(group_keys)


def test_brand_csv_validator_catches_inconsistent_nutrition_and_bad_barcode(
    tmp_path: Path,
) -> None:
    """Doymuş yağ > toplam yağ, şeker > karbonhidrat ve bozuk barkod yakalanır."""
    bad_csv = tmp_path / "bad_brands.csv"
    bad_csv.write_text(
        "\n".join(
            [
                "product_group_key,group_name_tr,parent_category_tag,brand,name,barcode,quantity_value,quantity_unit,ingredients_text,energy_kcal,fat_g,saturated_fat_g,carbohydrates_g,sugars_g,fiber_g,protein_g,salt_g,nutriscore_grade,nova_group",
                'milk_plain_200ml,200 ml Sade Süt,en:dairy,Test,Hatalı Süt,8690000990001,200,ml,"Pastörize inek sütü.",60,2.0,3.5,4.0,6.0,0,3.0,0.1,B,1',
                'milk_plain_200ml,200 ml Sade Süt,en:dairy,Test,Kısa Barkod,123,200,ml,"Pastörize inek sütü.",60,2.0,1.0,4.0,4.0,0,3.0,0.1,B,1',
            ]
        ),
        encoding="utf-8",
    )

    result = load_brand_products_csv(bad_csv)
    assert len(result.errors) >= 3
    joined = "\n".join(result.errors)
    assert "Doymuş yağ" in joined
    assert "Şeker" in joined
    assert "Geçersiz barkod" in joined


def test_deterministic_ingredient_diff_highlights_absences_and_additives() -> None:
    """Karragenan (E407), ilave şeker, palm yağı ve katkı farkları deterministik çıkarılır."""
    dictionary = get_ingredient_dictionary()

    diff = compute_ingredient_diff(
        target_text=(
            "Yarım yağlı inek sütü, şeker, yağı azaltılmış kakao tozu, "
            "kıvam artırıcılar (mikrokristalin selüloz, sodyum karboksi metil selüloz, karragenan), "
            "aroma verici (vanilya)."
        ),
        candidate_text="İnek sütü, şeker, çikolata (%0,5), kakao tozu, kıvam artırıcı (jellan gam), Vitamin D.",
        dictionary=dictionary,
        nutrition_diff=NutritionDiffOut(fat_g=-0.3, protein_g=0.1),
    )

    assert diff is not None
    assert "Karragenan (E407) yok" in diff.absent_in_candidate_tr
    assert "Aroma verici yok" in diff.absent_in_candidate_tr
    assert "2 katkı maddesi daha az" in diff.absent_in_candidate_tr
    assert diff.additive_count_target == 3
    assert diff.additive_count_candidate == 1
    assert any("Jellan gam (E418)" in x for x in diff.extra_in_candidate_tr)


def test_real_milk_200ml_and_1l_brand_group_comparison_pack_scaling_and_sorting() -> None:
    """Gerçek Pınar/Dost/İçim 200 ml ve 1 L sütlerde paket ölçekleme ve sıralama çalışır."""
    client = _make_brand_client()

    # 1. Pınar Süt 200 ml (86903103, yağ 3.3 g) -> En az yağ sıralaması
    resp = client.post(
        "/v1/products/86903103/alternatives?limit=8",
        json={"restrictions": [], "sort_by": "fat"},
    )
    assert resp.status_code == 200
    body = resp.json()

    assert body["comparison_mode"] == "brand_group"
    assert body["product_group"]["key"] == "milk_plain_200ml"
    assert body["comparison_basis"] == "per_100ml"
    assert body["sort_by"] == "fat"
    assert body["target_brand"] == "Pınar"
    assert body["target_pack_label_tr"] == "1 paket (200 ml)"
    assert body["target_pack_nutrition"]["fat_g"] == 6.6  # 3.3 * 2
    assert "daha sağlıklı" not in body["ranking_criteria_tr"].lower()
    assert "güvenli" not in body["ranking_criteria_tr"].lower()

    alts = body["alternatives"]
    assert len(alts) == 2
    # İçim 200 ml (3.0 g) -> Dost 200 ml (3.1 g)
    assert alts[0]["barcode"] == "8690504096009"
    assert alts[0]["nutrition_diff"]["fat_g"] == -0.3
    assert alts[0]["pack_label_tr"] == "1 paket (200 ml)"
    assert alts[0]["pack_nutrition"]["fat_g"] == 6.0
    assert alts[0]["pack_nutrition_diff"]["fat_g"] == -0.6  # 2x kesin paket farkı!

    # 2. 1 L Sade Süt: Dost Tam Yağlı (8695077102010) -> en az yağ: İçim Light (0.1 g) 1., Pınar %1 (1.0 g) 2.
    milk1l_resp = client.post(
        "/v1/products/8695077102010/alternatives?limit=8",
        json={"restrictions": [], "sort_by": "fat"},
    )
    assert milk1l_resp.status_code == 200
    m1_body = milk1l_resp.json()
    assert m1_body["product_group"]["key"] == "milk_plain_1l"
    assert m1_body["alternatives"][0]["barcode"] == "8690504415602"  # İçim Light 1 L
    assert m1_body["alternatives"][1]["barcode"] == "8690565026335"  # Pınar %1 1 L

    # 3. Kullanıcı açıkça genel kategoriye (en:dairy) geçerse mode "category" olur
    cat_resp = client.post(
        "/v1/products/86903103/alternatives?limit=15",
        json={"restrictions": [], "category_tag": "en:dairy"},
    )
    assert cat_resp.status_code == 200
    assert cat_resp.json()["comparison_mode"] == "category"
    assert len(cat_resp.json()["alternatives"]) > 5


def test_real_cocoa_milk_biscuit_dark_chocolate_and_cracker_diffs() -> None:
    """Gerçek OFF Türkiye ürünlerinde katkı, palm yağı, süt alerjisi ve şeker farkları."""
    client = _make_brand_client()

    # 1. Dost Kakaolu Süt (3 katkı: E460, E466, E407) vs Sek (1 katkı) & İçim İçimino (E407 yok!)
    cocoa_resp = client.post(
        "/v1/products/8695077002563/alternatives",
        json={"restrictions": [], "sort_by": "additives"},
    )
    assert cocoa_resp.status_code == 200
    c_body = cocoa_resp.json()
    assert c_body["comparison_mode"] == "brand_group"
    assert c_body["target_additive_count"] == 3
    by_bc = {a["barcode"]: a for a in c_body["alternatives"]}
    assert "8692971478791" in by_bc  # İçim İçimino 180 ml
    icimino = by_bc["8692971478791"]
    assert icimino["additive_count"] == 1
    assert "Karragenan (E407) yok" in icimino["ingredient_diff"]["absent_in_candidate_tr"]
    assert "2 katkı maddesi daha az" in icimino["ingredient_diff"]["absent_in_candidate_tr"]

    # 2. Ülker Biskrem (palm + soya lesitini + süt) vs Eti Hoşbeş (palm yok, soya lesitini yok) & Eti Kakaolu (süt yok)
    biscuit_resp = client.post(
        "/v1/products/8690504114598/alternatives",
        json={"restrictions": [], "sort_by": "fat"},
    )
    assert biscuit_resp.status_code == 200
    b_alts = biscuit_resp.json()["alternatives"]
    assert b_alts[0]["barcode"] == "8690526061092"  # Eti Kakaolu (15.8 g yağ)
    b_by_bc = {a["barcode"]: a for a in b_alts}
    assert "Palm yağı yok" in b_by_bc["8690526095202"]["ingredient_diff"]["absent_in_candidate_tr"]
    assert "Soya lesitini yok" in b_by_bc["8690526095202"]["ingredient_diff"]["absent_in_candidate_tr"]
    assert "Süt ürünü yok" in b_by_bc["8690526061092"]["ingredient_diff"]["absent_in_candidate_tr"]

    # 3. Ülker %60 Bitter Çikolata + süt alerjisi (iz açık): Godiva (süt var) ve Buono (süt izi var) elenir,
    #    Eti Karam ve Wefood Hurma Özlü (ilave şeker yok, 0 katkı!) kalır.
    choc_resp = client.post(
        "/v1/products/8690504142973/alternatives",
        json={
            "restrictions": [
                {"restriction_code": "milk", "kind": "allergy", "warn_traces": True}
            ],
            "sort_by": "sugars",
        },
    )
    assert choc_resp.status_code == 200
    ch_body = choc_resp.json()
    assert ch_body["excluded_count"]["conflict"] == 1  # Godiva
    assert ch_body["excluded_count"]["trace_warning"] == 1  # Buono (%85 süt izi)
    ch_barcodes = [a["barcode"] for a in ch_body["alternatives"]]
    assert ch_barcodes == ["8682392174686", "8690526028040"]  # Wefood (15g) -> Eti Karam (31g)
    wefood = ch_body["alternatives"][0]
    assert wefood["additive_count"] == 0
    assert "İlave şeker yok" in wefood["ingredient_diff"]["absent_in_candidate_tr"]
    assert "Süt ürünü yok" in wefood["ingredient_diff"]["absent_in_candidate_tr"]
    assert "PGPR (E476) yok" in wefood["ingredient_diff"]["absent_in_candidate_tr"]

    # 4. Eti Crax Kraker -> en az yağ: Eti Form Çok Tahıllı Buğday Patlağı (2.4 g yağ, palm yağı yok)
    cracker_resp = client.post(
        "/v1/products/8690526070100/alternatives",
        json={"restrictions": [], "sort_by": "fat"},
    )
    assert cracker_resp.status_code == 200
    cr_first = cracker_resp.json()["alternatives"][0]
    assert cr_first["barcode"] == "8690526064741"
    assert "Palm yağı yok" in cr_first["ingredient_diff"]["absent_in_candidate_tr"]


def test_brand_group_enforces_pack_size_tolerance() -> None:
    """200 ml grubuna yanlışlıkla eklenen 1000 ml aile boy süt tolerans dışından elenir."""
    dictionary = get_ingredient_dictionary()
    group = ProductGroupOut(
        key="milk_plain_200ml",
        name_tr="200 ml Sade Süt",
        parent_category_tag="en:dairy",
        expected_unit="ml",
        target_pack_value=200,
        pack_tolerance_pct=25,
    )
    carton_1l = ProductResponse(
        barcode="8699000111111",
        name="Aile Boy Süt 1000 ml",
        brand="Test",
        category_tag="en:dairy",
        product_group_key="milk_plain_200ml",
        quantity=ProductQuantity(value=1000, unit="ml", raw="1000 ml"),
        ingredients_text="Pastörize inek sütü.",
        nutrition=[
            NutritionFactsItem(basis="per_100ml", energy_kcal=46, fat_g=1.5, sugars_g=4.8)
        ],
        data_quality=ProductDataQuality(ingredients="sufficient", nutrition="sufficient"),
        source=ProductSourceInfo(
            type="curated",
            label_tr="Katalog",
            verification="curated",
            attribution="Test",
        ),
    )

    result = find_alternatives(
        category_tag="en:dairy",
        candidates=[carton_1l],
        restrictions=[],
        dictionary=dictionary,
        comparison_mode="brand_group",
        product_group=group,
        comparison_basis="per_100ml",
    )
    assert result.alternatives == []
    assert result.excluded_count.insufficient_data == 1


def test_product_groups_endpoint_and_group_contribution_flow() -> None:
    """GET /v1/product-groups, POST /v1/products (gruplu) ve POST /v1/alternatives çalışır."""
    client = _make_brand_client()

    groups_resp = client.get("/v1/product-groups")
    assert groups_resp.status_code == 200
    keys = {g["key"] for g in groups_resp.json()["groups"]}
    assert {"milk_plain_200ml", "milk_plain_1l", "milk_cocoa_200ml"}.issubset(keys)

    # Yeni bir 200 ml sade süt ürünü ekleyelim (en düşük yağ 0.5 g!)
    create_resp = client.post(
        "/v1/products",
        json={
            "barcode": "8690000019999",
            "name": "Light UHT Süt 200 ml",
            "brand": "Test Marka",
            "category_tag": "en:dairy",
            "product_group_key": "milk_plain_200ml",
            "quantity_value": 200,
            "quantity_unit": "ml",
            "ingredients_text": "Pastörize yağsız inek sütü.",
            "energy_kcal": 35,
            "fat_g": 0.5,
            "saturated_fat_g": 0.3,
            "carbohydrates_g": 4.8,
            "sugars_g": 4.8,
            "fiber_g": 0.0,
            "protein_g": 3.4,
            "salt_g": 0.11,
            "nutriscore_grade": "A",
            "nova_group": 1,
        },
    )
    assert create_resp.status_code == 200
    c_body = create_resp.json()
    assert c_body["moderation_status"] == "pending"
    assert c_body["product"]["product_group_key"] == "milk_plain_200ml"

    # Yönetici onayı ile canlı kataloğa eklensin
    approve_resp = client.post(
        f"/v1/admin/submissions/{c_body['submission_id']}/approve",
        headers={"X-Admin-Key": _TEST_ADMIN_KEY},
    )
    assert approve_resp.status_code == 200

    # Barkod analizinde product_group_key geri dönmeli
    an_resp = client.post(
        "/v1/analyses",
        json={
            "input_type": "barcode",
            "barcode": "8690000019999",
            "restrictions": [],
        },
    )
    assert an_resp.status_code == 200
    assert an_resp.json()["product_group_key"] == "milk_plain_200ml"

    # POST /v1/alternatives ile doğrudan product_group_key + sort_by="fat" sorgusu
    alt_resp = client.post(
        "/v1/alternatives?limit=10",
        json={
            "product_group_key": "milk_plain_200ml",
            "sort_by": "fat",
            "restrictions": [],
        },
    )
    assert alt_resp.status_code == 200
    body = alt_resp.json()
    assert body["comparison_mode"] == "brand_group"
    assert body["alternatives"][0]["barcode"] == "8690000019999"


def test_live_catalog_excludes_synthetic_demo_products() -> None:
    """Varsayılan canlı katalog sentetik demo_products.json barkodlarını YÜKLEMEZ."""
    client = _make_brand_client()

    # Genel kategori karşılaştırmalarında eski sentetik barkodlar asla görünmemeli
    for cat_tag in ("en:biscuits", "en:dairy", "en:chocolates", "en:breads"):
        resp = client.post(
            "/v1/alternatives?limit=20",
            json={"category_tag": cat_tag, "restrictions": []},
        )
        assert resp.status_code == 200
        barcodes = {a["barcode"] for a in resp.json()["alternatives"]}
        assert not any(bc.startswith("869000000") for bc in barcodes), (
            f"Sentetik demo barkod sızdı ({cat_tag}): {barcodes}"
        )
        assert len(barcodes) >= 3

