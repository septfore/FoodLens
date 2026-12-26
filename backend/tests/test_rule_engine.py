"""Aşama 5: Türkçe normalizasyon, deterministik kural motoru ve POST /v1/analyses testleri."""

from __future__ import annotations

from fastapi.testclient import TestClient
import httpx

from app.config import Settings
from app.main import create_app
from app.routers.products import get_off_client
from app.schemas.product import DeclaredAllergen
from app.schemas.restriction import UserRestrictionInput
from app.services.dictionary_loader import get_ingredient_dictionary
from app.services.off_client import OpenFoodFactsClient
from app.services.rule_engine import evaluate_product_ingredients
from app.services.text_normalizer import (
    fold_turkish,
    split_ingredients_and_traces,
    tr_lower,
)


def test_turkish_casing_and_ocr_accent_folding() -> None:
    assert tr_lower("İÇİNDEKİLER: İRMİK, IHLAMUR") == "içindekiler: irmik, ıhlamur"
    assert fold_turkish("BUĞDAY UNU, FINDIK, SÜT TOZU") == "bugday unu, findik, sut tozu"

    # OCR aksan kaybı ("bugday unu", "findik") yine de glüten ve fındık çelişkisini yakalamalı
    dictionary = get_ingredient_dictionary()
    result = evaluate_product_ingredients(
        ingredients_text="Icindekiler: bugday unu, seker, findik (%10), tuz",
        restrictions=[
            UserRestrictionInput(restriction_code="gluten", kind="medical", warn_traces=True),
            UserRestrictionInput(restriction_code="nuts", kind="allergy", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert result.overall_status == "CONFLICT"
    codes = {f.restriction_code for f in result.findings}
    assert codes == {"gluten", "nuts"}


def test_false_positive_traps_coconut_milk_and_cocoa_butter() -> None:
    """'Hindistan cevizi sütü' ve 'kakao yağı' asla süt/laktoz alerjeni tetiklememeli."""
    dictionary = get_ingredient_dictionary()
    result = evaluate_product_ingredients(
        ingredients_text="Hindistan cevizi sütü, kakao yağı, pirinç unu, şeker, tuz.",
        restrictions=[
            UserRestrictionInput(restriction_code="milk", kind="allergy", warn_traces=True),
            UserRestrictionInput(restriction_code="lactose", kind="intolerance", warn_traces=False),
            UserRestrictionInput(restriction_code="gluten", kind="medical", warn_traces=True),
            UserRestrictionInput(restriction_code="vegan", kind="preference", warn_traces=False),
        ],
        dictionary=dictionary,
    )
    assert result.overall_status == "NO_CONFLICT_FOUND"
    assert result.findings == []
    assert result.unknown_ingredients == []
    assert "Güvenli" not in result.status_label_tr


def test_lactose_free_milk_conflicts_milk_allergy_but_not_lactose_intolerance() -> None:
    dictionary = get_ingredient_dictionary()

    # Süt alerjisi → CONFLICT
    allergy_res = evaluate_product_ingredients(
        ingredients_text="Laktozsuz pastörize inek sütü, çilek püresi, kefir mayası.",
        restrictions=[
            UserRestrictionInput(restriction_code="milk", kind="allergy", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert allergy_res.overall_status == "CONFLICT"

    # Laktoz intoleransı → NO_CONFLICT_FOUND
    intolerance_res = evaluate_product_ingredients(
        ingredients_text="Laktozsuz pastörize inek sütü, çilek püresi, kefir mayası.",
        restrictions=[
            UserRestrictionInput(restriction_code="lactose", kind="intolerance", warn_traces=False),
        ],
        dictionary=dictionary,
    )
    assert intolerance_res.overall_status == "NO_CONFLICT_FOUND"


def test_possible_rules_oats_and_unspecified_lecithin_return_uncertain() -> None:
    dictionary = get_ingredient_dictionary()

    # Düz yulaf → çölyak için UNCERTAIN
    oats_res = evaluate_product_ingredients(
        ingredients_text="Hurma ezmesi, yulaf ezmesi, tuz.",
        restrictions=[
            UserRestrictionInput(restriction_code="gluten", kind="medical", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert oats_res.overall_status == "UNCERTAIN"
    assert oats_res.findings[0].status == "UNCERTAIN"

    # Sertifikalı glütensiz yulaf → NO_CONFLICT_FOUND
    gf_oats_res = evaluate_product_ingredients(
        ingredients_text="Hurma ezmesi, glütensiz yulaf ezmesi, tuz.",
        restrictions=[
            UserRestrictionInput(restriction_code="gluten", kind="medical", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert gf_oats_res.overall_status == "NO_CONFLICT_FOUND"

    # Kaynağı belirsiz lesitin / E322 → soya için UNCERTAIN
    lecithin_res = evaluate_product_ingredients(
        ingredients_text="Şeker, kakao, emülgatör (lesitin, E322).",
        restrictions=[
            UserRestrictionInput(restriction_code="soy", kind="allergy", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert lecithin_res.overall_status == "UNCERTAIN"

    # Ayçiçek lesitini + E322 → soya için NO_CONFLICT_FOUND
    sunflower_res = evaluate_product_ingredients(
        ingredients_text="Şeker, kakao, emülgatör (ayçiçek lesitini, E322).",
        restrictions=[
            UserRestrictionInput(restriction_code="soy", kind="allergy", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert sunflower_res.overall_status == "NO_CONFLICT_FOUND"


def test_trace_statements_vs_explicit_contains() -> None:
    main, traces = split_ingredients_and_traces(
        "Pirinç unu, şeker. Eser miktarda fındık ve süt içerebilir."
    )
    assert "Pirinç unu" in main
    assert len(traces) == 1 and "fındık" in traces[0]

    dictionary = get_ingredient_dictionary()
    # warn_traces=True → TRACE_WARNING
    warn_res = evaluate_product_ingredients(
        ingredients_text="Pirinç unu, şeker. Eser miktarda fındık içerebilir.",
        restrictions=[
            UserRestrictionInput(restriction_code="nuts", kind="allergy", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert warn_res.overall_status == "TRACE_WARNING"
    assert warn_res.has_cross_contamination_info is True

    # warn_traces=False → iz uyarısı tetiklenmez
    no_warn_res = evaluate_product_ingredients(
        ingredients_text="Pirinç unu, şeker. Eser miktarda fındık içerebilir.",
        restrictions=[
            UserRestrictionInput(restriction_code="nuts", kind="preference", warn_traces=False),
        ],
        dictionary=dictionary,
    )
    assert no_warn_res.overall_status == "NO_CONFLICT_FOUND"

    # Kesin "içerir" beyanı iz uyarısına düşürülmemeli → CONFLICT!
    explicit_res = evaluate_product_ingredients(
        ingredients_text="Pirinç unu, şeker. Alerjen uyarısı: Fındık içerir.",
        restrictions=[
            UserRestrictionInput(restriction_code="nuts", kind="allergy", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert explicit_res.overall_status == "CONFLICT"


def test_unknown_ingredient_and_unconfirmed_text_never_return_no_conflict() -> None:
    dictionary = get_ingredient_dictionary()

    # Bilinmeyen içerik + aktif kısıtlama → UNCERTAIN
    unknown_res = evaluate_product_ingredients(
        ingredients_text="Pirinç unu, gizemli bitkisel özüt X99, tuz.",
        restrictions=[
            UserRestrictionInput(restriction_code="gluten", kind="medical", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert unknown_res.overall_status == "UNCERTAIN"
    assert "gizemli bitkisel özüt X99" in unknown_res.unknown_ingredients

    # Onaylanmamış metin → tüm içerikler tanınsa bile UNCERTAIN
    unconfirmed_res = evaluate_product_ingredients(
        ingredients_text="Tam pirinç, deniz tuzu.",
        restrictions=[
            UserRestrictionInput(restriction_code="gluten", kind="medical", warn_traces=True),
        ],
        dictionary=dictionary,
        text_confirmed_by_user=False,
    )
    assert unconfirmed_res.overall_status == "UNCERTAIN"


def test_e_numbers_and_custom_terms_and_off_union() -> None:
    dictionary = get_ingredient_dictionary()

    # E120 (karmin) → vegan/vejetaryen çelişkisi; E224 → sülfit çelişkisi
    enum_res = evaluate_product_ingredients(
        ingredients_text="Su, şeker, renklendirici (E120), koruyucu (E224).",
        restrictions=[
            UserRestrictionInput(restriction_code="vegan", kind="preference", warn_traces=False),
            UserRestrictionInput(restriction_code="sulphites", kind="allergy", warn_traces=True),
            UserRestrictionInput(custom_term="şeker", kind="preference", warn_traces=False),
        ],
        dictionary=dictionary,
    )
    assert enum_res.overall_status == "CONFLICT"
    assert len(enum_res.findings) == 3

    # İçerik metni eksik ama OFF alerjen beyanı var → CONFLICT (kaynak birleşimi)
    union_res = evaluate_product_ingredients(
        ingredients_text=None,
        restrictions=[
            UserRestrictionInput(restriction_code="nuts", kind="allergy", warn_traces=True),
        ],
        dictionary=dictionary,
        declared_allergens=[
            DeclaredAllergen(
                code="nuts",
                label_tr="Sert Kabuklu Yemişler",
                type="contains",
                source="off_tags",
            )
        ],
    )
    assert union_res.overall_status == "CONFLICT"

    # İçerik metni eksik ve OFF beyanı da yok → UNCERTAIN (asla NO_CONFLICT_FOUND değil!)
    missing_res = evaluate_product_ingredients(
        ingredients_text=None,
        restrictions=[
            UserRestrictionInput(restriction_code="nuts", kind="allergy", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert missing_res.overall_status == "UNCERTAIN"


def test_post_analyses_manual_and_barcode_endpoints() -> None:
    def mock_off_handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "status": 1,
                "product": {
                    "product_name_tr": "Kakaolu Bisküvi",
                    "brands": "Örnek",
                    "quantity": "150 g",
                    "product_quantity": 150,
                    "product_quantity_unit": "g",
                    "ingredients_text_tr": (
                        "Buğday unu, şeker, kakao (%4), emülgatör (soya lesitini). "
                        "Eser miktarda fındık içerebilir."
                    ),
                    "allergens_tags": ["en:gluten", "en:soybeans"],
                    "traces_tags": ["en:nuts"],
                    "nutrition_data_per": "100g",
                    "nutriments": {
                        "energy-kcal_100g": 480,
                        "fat_g": 20,
                        "fat_100g": 20,
                        "saturated-fat_100g": 9.5,
                        "sugars_100g": 30,
                        "proteins_100g": 6,
                        "salt_100g": 0.6,
                    },
                },
            },
        )

    settings = Settings(off_user_agent="FoodWiseTest/0.1")
    off_client = OpenFoodFactsClient(
        settings,
        transport=httpx.MockTransport(mock_off_handler),
    )
    test_app = create_app()
    test_app.dependency_overrides[get_off_client] = lambda: off_client
    client = TestClient(test_app)

    # 1. Barkod analizi
    barcode_resp = client.post(
        "/v1/analyses",
        json={
            "input_type": "barcode",
            "barcode": "8690000000001",
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
                {"restriction_code": "nuts", "kind": "allergy", "warn_traces": True},
            ],
        },
    )
    assert barcode_resp.status_code == 200
    body = barcode_resp.json()
    assert body["overall_status"] == "CONFLICT"
    assert body["rules_version"]
    assert body["ai"]["status"] == "skipped"
    assert len(body["restriction_findings"]) == 2
    assert body["restriction_findings"][0]["status"] == "CONFLICT"
    assert body["restriction_findings"][1]["status"] == "TRACE_WARNING"

    # 2. Manuel analiz
    manual_resp = client.post(
        "/v1/analyses",
        json={
            "input_type": "manual",
            "product_name": "Sade Pirinç Patlağı",
            "ingredients_text": "Tam pirinç (%99), deniz tuzu (%1).",
            "text_confirmed_by_user": True,
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ],
        },
    )
    assert manual_resp.status_code == 200
    m_body = manual_resp.json()
    assert m_body["overall_status"] == "NO_CONFLICT_FOUND"
    assert m_body["has_cross_contamination_info"] is False
    assert m_body["unknown_ingredients"] == []

    # 3. Boş ürün adıyla etiket analizinde ilk içeriklerden ayırt edilebilir başlık üretilir
    nameless_resp = client.post(
        "/v1/analyses",
        json={
            "input_type": "label_photo",
            "product_name": "",
            "ingredients_text": "Pirinç unu, kakao yağı, deniz tuzu.",
            "text_confirmed_by_user": True,
            "restrictions": [],
        },
    )
    assert nameless_resp.status_code == 200
    assert nameless_resp.json()["product_name"] == "Etiket: Pirinç unu, kakao yağı"

    # 4. Boş metin → 400 EMPTY_INGREDIENTS
    empty_resp = client.post(
        "/v1/analyses",
        json={"input_type": "manual", "ingredients_text": "   ", "restrictions": []},
    )
    assert empty_resp.status_code == 400
    assert empty_resp.json()["error"]["code"] == "EMPTY_INGREDIENTS"


def test_whey_protein_concentrate_triggers_milk_and_lactose_conflict() -> None:
    """'Peyniraltı Suyu Protein Konsantresi' (bitişik yazım dahil) süt/laktoz yakalamalı."""
    dictionary = get_ingredient_dictionary()
    result = evaluate_product_ingredients(
        ingredients_text=(
            "Pirinç unu, Peyniraltı Suyu Protein Konsantresi, deniz tuzu."
        ),
        restrictions=[
            UserRestrictionInput(restriction_code="milk", kind="allergy", warn_traces=True),
            UserRestrictionInput(restriction_code="lactose", kind="intolerance", warn_traces=False),
            UserRestrictionInput(restriction_code="vegan", kind="preference", warn_traces=False),
        ],
        dictionary=dictionary,
    )
    assert result.overall_status == "CONFLICT"
    assert result.unknown_ingredients == []
    codes = {f.restriction_code for f in result.findings}
    assert codes == {"milk", "lactose", "vegan"}

    # İngilizce karşılığı da aynı şekilde yakalanmalı
    en_result = evaluate_product_ingredients(
        ingredients_text="Rice flour, Whey Protein Concentrate, sea salt.",
        restrictions=[
            UserRestrictionInput(restriction_code="milk", kind="allergy", warn_traces=True),
            UserRestrictionInput(restriction_code="lactose", kind="intolerance", warn_traces=False),
        ],
        dictionary=dictionary,
    )
    assert en_result.overall_status == "CONFLICT"
    assert en_result.unknown_ingredients == []
    assert {f.restriction_code for f in en_result.findings} == {"milk", "lactose"}


def test_parenthetical_vegetable_oils_with_conjunctions_and_bilingual_labels() -> None:
    """'Bitkisel Yağ (Ayciçek ve Pamuk)' ve 'Vegetable Oil (Sunflower and Cotton)' temiz çözülmeli."""
    dictionary = get_ingredient_dictionary()

    # 1. Çift dilli etiket (TR + EN) ve OCR cedilla kaybı ("Ayciçek")
    bilingual = evaluate_product_ingredients(
        ingredients_text=(
            "İÇİNDEKİLER: Pirinç unu, Bitkisel Yağ (Ayciçek ve Pamuk), "
            "Peyniraltı Suyu Protein Konsantresi, tuz. "
            "Ingredients: Rice flour, Vegetable Oil (Sunflower and Cotton), "
            "Whey Protein Concentrate, salt."
        ),
        restrictions=[
            UserRestrictionInput(restriction_code="palm_oil", kind="preference", warn_traces=False),
            UserRestrictionInput(restriction_code="milk", kind="allergy", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert bilingual.unknown_ingredients == []
    assert bilingual.overall_status == "CONFLICT"
    # Süt çelişmeli ama ayçiçek+pamuk belirtildiği için yanlış palm_oil uyarısı OLMAMALI
    assert [f.restriction_code for f in bilingual.findings] == ["milk"]

    # 2. Değişen miktarlarda ön eki + sadece palm_oil kısıtlaması → NO_CONFLICT_FOUND
    varying = evaluate_product_ingredients(
        ingredients_text="Pirinç unu, Bitkisel yağlar (değişen miktarlarda ayçiçek ve pamuk), tuz.",
        restrictions=[
            UserRestrictionInput(restriction_code="palm_oil", kind="preference", warn_traces=False),
        ],
        dictionary=dictionary,
    )
    assert varying.unknown_ingredients == []
    assert varying.overall_status == "NO_CONFLICT_FOUND"

    # 3. Parantez içinde palm varsa kesin CONFLICT
    with_palm = evaluate_product_ingredients(
        ingredients_text="Pirinç unu, Bitkisel yağ (ayçiçek ve palm), tuz.",
        restrictions=[
            UserRestrictionInput(restriction_code="palm_oil", kind="preference", warn_traces=False),
        ],
        dictionary=dictionary,
    )
    assert with_palm.unknown_ingredients == []
    assert with_palm.overall_status == "CONFLICT"
    assert with_palm.findings[0].restriction_code == "palm_oil"

    # 4. Parantezde bilinmeyen yağ varsa hala UNCERTAIN + unknown_ingredients korunmalı
    with_unknown_oil = evaluate_product_ingredients(
        ingredients_text="Pirinç unu, Bitkisel yağ (ayçiçek ve gizemli yağ), tuz.",
        restrictions=[
            UserRestrictionInput(restriction_code="palm_oil", kind="preference", warn_traces=False),
        ],
        dictionary=dictionary,
    )
    assert "gizemli yağ" in with_unknown_oil.unknown_ingredients
    assert with_unknown_oil.overall_status == "UNCERTAIN"

    # 5. Biri belirli diğeri belirsiz iki bitkisel yağ varsa belirsiz olan yakalanmalı
    mixed_oils = evaluate_product_ingredients(
        ingredients_text="Bitkisel yağ (ayçiçek ve pamuk), bitkisel yağ, tuz.",
        restrictions=[
            UserRestrictionInput(restriction_code="palm_oil", kind="preference", warn_traces=False),
        ],
        dictionary=dictionary,
    )
    assert mixed_oils.overall_status == "UNCERTAIN"
    assert mixed_oils.findings[0].restriction_code == "palm_oil"


def test_conjunction_split_does_not_break_mono_and_diglycerides() -> None:
    """'Yağ asitlerinin mono ve digliseritleri' içindeki 've' bağlacı eşleşmeyi bozmamalı."""
    dictionary = get_ingredient_dictionary()
    result = evaluate_product_ingredients(
        ingredients_text="Şeker, emülgatör (yağ asitlerinin mono ve digliseritleri), tuz.",
        restrictions=[
            UserRestrictionInput(restriction_code="vegan", kind="preference", warn_traces=False),
        ],
        dictionary=dictionary,
    )
    assert result.unknown_ingredients == []
    assert result.overall_status == "UNCERTAIN"
    assert result.findings[0].restriction_code == "vegan"


def test_parenthetical_percentages_and_ocr_percent_noise_ignored() -> None:
    """'(en az %65)', '(Yo65)', '(o/o12)', '(%6S)' gibi yüzde ifadeleri bilinmeyen madde olmamalı."""
    dictionary = get_ingredient_dictionary()
    result = evaluate_product_ingredients(
        ingredients_text=(
            "Pirinç unu (en az %65), kakao (Yo12), hurma ezmesi (o/o20), "
            "deniz tuzu (%3S)."
        ),
        restrictions=[
            UserRestrictionInput(restriction_code="gluten", kind="medical", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert result.unknown_ingredients == []
    assert result.overall_status == "NO_CONFLICT_FOUND"


def test_chips_label_ingredients_recognized_and_lactic_acid_not_false_dairy() -> None:
    """Kurutulmuş patates, maltodekstrin, laktik asit (E270), silikon dioksit (E551)
    ve çeşni bileşenleri sözlükte tanınmalı; yoğurt tozu süt/laktoz yakalarken
    laktik asit tek başına yanlış süt alerjisi vermemelidir."""
    dictionary = get_ingredient_dictionary()

    # 1. Tam Yoğurt & Soğanlı Cips etiketi: 0 bilinmeyen madde, yoğurt tozundan süt/laktoz CONFLICT
    chips_res = evaluate_product_ingredients(
        ingredients_text=(
            "Kurutulmuş patates, ayçiçek yağı, mısır unu, çeşni "
            "(yoğurt tozu, soğan tozu, sarımsak tozu, maltodekstrin, dekstroz, "
            "maya özütü, tuz, asitlik düzenleyiciler (laktik asit, sitrik asit), "
            "topaklanmayı önleyici (silikon dioksit), maydanoz, aroma vericiler)."
        ),
        restrictions=[
            UserRestrictionInput(restriction_code="milk", kind="allergy", warn_traces=True),
            UserRestrictionInput(restriction_code="lactose", kind="intolerance", warn_traces=True),
            UserRestrictionInput(restriction_code="gluten", kind="medical", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert chips_res.unknown_ingredients == []
    assert chips_res.overall_status == "CONFLICT"
    status_by_code = {f.restriction_code: f.status for f in chips_res.findings}
    assert status_by_code["milk"] == "CONFLICT"
    assert status_by_code["lactose"] == "CONFLICT"
    assert "gluten" not in status_by_code

    # 2. Sadece laktik asit (E270) + silikon dioksit (E551) + maltodekstrin -> süt alerjisi TETİKLEMEMELİ
    plain_res = evaluate_product_ingredients(
        ingredients_text=(
            "Kurutulmuş patates, ayçiçek yağı, maltodekstrin, tuz, "
            "asitlik düzenleyici (laktik asit, E270), topaklanmayı önleyici (E551)."
        ),
        restrictions=[
            UserRestrictionInput(restriction_code="milk", kind="allergy", warn_traces=True),
            UserRestrictionInput(restriction_code="lactose", kind="intolerance", warn_traces=True),
        ],
        dictionary=dictionary,
    )
    assert plain_res.unknown_ingredients == []
    assert plain_res.overall_status == "NO_CONFLICT_FOUND"

    # 3. Tüm seed CSV dosyalarında kayık sütun veya tekrar eden anahtar olmamalı
    import csv
    from pathlib import Path

    seed_dir = Path(__file__).resolve().parents[2] / "database" / "seed"
    for fname in ("ingredients.csv", "ingredient_aliases.csv", "ingredient_rules.csv"):
        with (seed_dir / fname).open("r", encoding="utf-8", newline="") as f:
            rows = list(csv.DictReader(f))
        assert rows, f"{fname} boş olmamalı"
        for idx, row in enumerate(rows, start=2):
            assert None not in row, f"{fname}:{idx} fazla virgül (tırnaksız alan) içeriyor: {row}"
            assert all(v is not None for v in row.values()), f"{fname}:{idx} eksik sütun içeriyor: {row}"
