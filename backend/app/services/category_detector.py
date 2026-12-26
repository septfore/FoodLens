"""Otomatik ürün türü / Open Food Facts kategori tespitçisi.

Kullanıcıya 4–5 sabit kategori seçtirmek yerine, taranan veya etiketi okutulan
ürünün adından ve baskın ilk içeriklerinden (etikette ağırlık sırasına göre
yazılır) gerçek OFF kategori etiketini (`en:peanut-butters`, `en:hazelnut-spreads`,
`en:yogurts`, `en:chips` vb.), Türkçe adını ve dar→geniş üst kategori zincirini
deterministik olarak çıkarır.
"""

from __future__ import annotations

from dataclasses import dataclass
import re

from app.schemas.product import NutritionBasis
from app.services.text_normalizer import normalize_for_match

# Standart OFF `en:` etiketlerinin okunaklı Türkçe karşılıkları
CATEGORY_LABELS_TR: dict[str, str] = {
    "en:peanut-butters": "Yer Fıstığı Ezmesi",
    "en:hazelnut-spreads": "Kakaolu Fındık Kreması",
    "en:chocolate-spreads": "Sürülebilir Çikolata Kreması",
    "en:nut-butters": "Kuruyemiş Ezmesi",
    "en:sweet-spreads": "Sürülebilir Tatlılar",
    "en:spreads": "Sürülebilir Ürünler",
    "en:tahini": "Tahin",
    "en:jams": "Reçel ve Marmelat",
    "en:honeys": "Bal",
    "en:chocolate-milks": "Kakaolu / Çikolatalı Süt",
    "en:flavored-milks": "Aromalı Süt",
    "en:milks": "Süt",
    "en:plant-based-milk-substitutes": "Bitkisel Süt / İçecek",
    "en:dairy": "Süt Ürünleri ve Bitkisel İçecekler",
    "en:yogurts": "Yoğurt",
    "en:kefirs": "Kefir",
    "en:ayran": "Ayran",
    "en:cheeses": "Peynir",
    "en:dark-chocolates": "Bitter Çikolata",
    "en:milk-chocolates": "Sütlü Çikolata",
    "en:chocolates": "Çikolata ve Kakao Bar",
    "en:biscuits": "Bisküvi ve Gofret",
    "en:wafers": "Gofret",
    "en:cakes": "Kek",
    "en:crackers": "Kraker ve Gevrek",
    "en:breads": "Ekmek, Kraker ve Tahıl Patlağı",
    "en:potato-chips": "Patates Cipsi",
    "en:corn-chips": "Mısır Cipsi",
    "en:chips": "Cips",
    "en:salty-snacks": "Tuzlu Atıştırmalık",
    "en:protein-bars": "Protein Bar",
    "en:cereal-bars": "Tahıl / Granola Bar",
    "en:breakfast-cereals": "Kahvaltılık Gevrek ve Granola",
    "en:pastas": "Makarna",
    "en:fruit-juices": "Meyve Suyu",
    "en:sodas": "Gazlı İçecek",
    "en:iced-teas": "Soğuk Çay",
    "en:ketchup": "Ketçap",
    "en:mayonnaises": "Mayonez",
    "en:sauces": "Sos",
    "en:ice-creams": "Dondurma",
}

# Dar kategori yetersiz kalırsa bir üst benzer ürün dalına çıkış haritası
CATEGORY_PARENTS: dict[str, tuple[str, ...]] = {
    "en:peanut-butters": ("en:nut-butters", "en:sweet-spreads"),
    "en:hazelnut-spreads": ("en:chocolate-spreads", "en:sweet-spreads"),
    "en:chocolate-spreads": ("en:hazelnut-spreads", "en:sweet-spreads"),
    "en:nut-butters": ("en:sweet-spreads", "en:spreads"),
    "en:tahini": ("en:spreads",),
    "en:chocolate-milks": ("en:flavored-milks", "en:milks"),
    "en:flavored-milks": ("en:milks",),
    "en:plant-based-milk-substitutes": ("en:milks",),
    "en:dark-chocolates": ("en:chocolates",),
    "en:milk-chocolates": ("en:chocolates",),
    "en:wafers": ("en:biscuits",),
    "en:potato-chips": ("en:chips", "en:salty-snacks"),
    "en:corn-chips": ("en:chips", "en:salty-snacks"),
    "en:chips": ("en:potato-chips", "en:salty-snacks"),
    "en:protein-bars": ("en:cereal-bars",),
    "en:ketchup": ("en:sauces",),
    "en:mayonnaises": ("en:sauces",),
}

# OFF hiyerarşisinde çok genel olduğu için benzer ürün aramasında atlanacak kök etiketler
OVERLY_BROAD_OFF_TAGS: frozenset[str] = frozenset(
    {
        "en:foods",
        "en:plant-based-foods-and-beverages",
        "en:plant-based-foods",
        "en:beverages",
        "en:beverages-and-beverages-preparations",
        "en:snacks",
        "en:sweet-snacks",
        "en:groceries",
        "en:dairies",
        "en:breakfasts",
        "en:desserts",
        "en:condiments",
    }
)


@dataclass(frozen=True)
class DetectedCategory:
    category_tag: str
    label_tr: str
    fallback_tags: tuple[str, ...] = ()
    inferred_basis: NutritionBasis | None = None
    matched_by: str = "name"


# Öncelik sırasıyla ürün adı kalıpları:
# 1) Spesifik sürülebilir kremalar/ezmeler
# 2) Ürün formatı belirten ana türler (cips, kraker, bisküvi, gofret, kek, makarna, dondurma vb.)
#    — Türkçede aroma sıfatı başta, asıl ürün adı sonda geldiği için ("Yoğurt ve Soğan Aromalı Cips",
#    "Peynirli Kraker", "Ballı Bisküvi") bu grup süt/yoğurt/peynir/bal/çikolata kurallarından ÖNCE gelmelidir!
# 3) Süt ürünleri, bal ve çikolata tabletleri
_NAME_RULES: tuple[
    tuple[re.Pattern[str], str, NutritionBasis | None], ...
] = (
    # 1. Sürülebilir kremalar & ezmeler
    (
        re.compile(r"\b(?:yer\s+fistig\w*|peanut)\b.*\b(?:ezme\w*|krema\w*|butter|spread)\b|\bfistik\s+ezme\w*\b"),
        "en:peanut-butters",
        "per_100g",
    ),
    (
        re.compile(r"\b(?:findik|hazelnut)\b.*\b(?:krema\w*|ezme\w*|spread)\b|\bnutella\b"),
        "en:hazelnut-spreads",
        "per_100g",
    ),
    (
        re.compile(r"\b(?:antep\s+fistig\w*|badem|kaju|ceviz|pistachio|almond|cashew)\b.*\b(?:ezme\w*|krema\w*|butter|spread)\b"),
        "en:nut-butters",
        "per_100g",
    ),
    (
        re.compile(r"\b(?:surulebilir|spread)\b.*\b(?:cikolata|kakao|chocolate)\b|\b(?:cikolata|kakao)\s+krema\w*\b"),
        "en:chocolate-spreads",
        "per_100g",
    ),
    (re.compile(r"\btahin\b|\btahini\b"), "en:tahini", "per_100g"),
    (re.compile(r"\brecel\b|\bmarmelat\b|\bjam\b"), "en:jams", "per_100g"),
    # 2. Ürün formatı belirten ana türler (aroma sıfatlarından ÖNCE!)
    (re.compile(r"\bpatates\s+cips\w*\b|\bpotato\s+chips?\b"), "en:potato-chips", "per_100g"),
    (re.compile(r"\bmisir\s+cips\w*\b|\bcorn\s+chips?\b|\btortilla\b"), "en:corn-chips", "per_100g"),
    (re.compile(r"\bcips\w*\b|\bchips?\b"), "en:chips", "per_100g"),
    (re.compile(r"\bprotein\s+bar\b"), "en:protein-bars", "per_100g"),
    (re.compile(r"\b(?:granola|musli|tahil|yulaf)\s+bar\b"), "en:cereal-bars", "per_100g"),
    (re.compile(r"\bgofret\w*\b|\bwafer\w*\b"), "en:wafers", "per_100g"),
    (re.compile(r"\bbiskuvi\w*\b|\bkurabiye\w*\b|\bcookie\w*\b|\bbiscuit\w*\b|\bbiskrem\b"), "en:biscuits", "per_100g"),
    (re.compile(r"\bkek\b|\bcake\b|\bmuffin\b|\bbrowni\w*\b"), "en:cakes", "per_100g"),
    (re.compile(r"\bkraker\w*\b|\bgrissini\b|\betimek\b|\bgaleta\b|\bpatlag\w*\b|\bcracker\w*\b"), "en:crackers", "per_100g"),
    (re.compile(r"\bekmek\w*\b|\btost\b|\blavas\b|\bbread\b"), "en:breads", "per_100g"),
    (re.compile(r"\bgranola\b|\bmusli\b|\byulaf\s+ezmesi\b|\bgevrek\b|\bcereal\b"), "en:breakfast-cereals", "per_100g"),
    (re.compile(r"\bmakarna\b|\bspagetti\b|\bpasta\b|\bnoodle\b"), "en:pastas", "per_100g"),
    (re.compile(r"\bdondurma\b|\bice\s+cream\b"), "en:ice-creams", "per_100g"),
    (re.compile(r"\bmeyve\s+suyu\b|\bnektar\w*\b|\bjuice\b"), "en:fruit-juices", "per_100ml"),
    (re.compile(r"\bsoguk\s+cay\b|\bice\s*tea\b|\biced\s+tea\b"), "en:iced-teas", "per_100ml"),
    (re.compile(r"\bkola\b|\bgazoz\b|\bsoda\b|\bcola\b"), "en:sodas", "per_100ml"),
    (re.compile(r"\bketcap\b|\bketchup\b"), "en:ketchup", "per_100g"),
    (re.compile(r"\bmayonez\b|\bmayonnaise\b"), "en:mayonnaises", "per_100g"),
    # 3. Süt ve süt ürünleri, bal
    (
        re.compile(r"\b(?:kakaolu|cikolatali|chocolate)\s+sut\b|\bsut\b.*\b(?:kakaolu|cikolatali)\b"),
        "en:chocolate-milks",
        "per_100ml",
    ),
    (
        re.compile(r"\b(?:badem|yulaf|soya|hindistan\s+cevizi|pirinc)\s+(?:sutu|icecegi|milk)\b"),
        "en:plant-based-milk-substitutes",
        "per_100ml",
    ),
    (re.compile(r"\byogurt\b|\byoghurt\b"), "en:yogurts", "per_100g"),
    (re.compile(r"\bkefir\b"), "en:kefirs", "per_100ml"),
    (re.compile(r"\bayran\b"), "en:ayran", "per_100ml"),
    (re.compile(r"\bpeynir\w*\b|\blabne\b|\bkasar\b|\bcheese\b"), "en:cheeses", "per_100g"),
    (re.compile(r"\b(?:uht|pastorize|gunluk|laktozsuz|yarim\s+yagli|tam\s+yagli|light)?\s*sut\b|\bmilk\b"), "en:milks", "per_100ml"),
    (re.compile(r"\b(?:cicek|cam|suzme)\s+bali?\b|\bhoney\b"), "en:honeys", "per_100g"),
    # 4. Çikolata tabletleri ve kakao barları
    (re.compile(r"\bbitter\b|\bdark\s+chocolate\b"), "en:dark-chocolates", "per_100g"),
    (re.compile(r"\bsutlu\s+cikolata\b|\bmilk\s+chocolate\b"), "en:milk-chocolates", "per_100g"),
    (re.compile(r"\bcikolata\w*\b|\bchocolate\w*\b"), "en:chocolates", "per_100g"),
)


def category_label_tr(category_tag: str | None) -> str | None:
    """OFF kategori etiketini okunaklı Türkçe ada çevirir."""
    if not category_tag or not category_tag.strip():
        return None
    cleaned = category_tag.strip().lower()
    if cleaned in CATEGORY_LABELS_TR:
        return CATEGORY_LABELS_TR[cleaned]
    return cleaned.removeprefix("en:").replace("-", " ").title()


def fallback_tags_for_category(category_tag: str | None) -> list[str]:
    """Dar kategori için güvenli üst kategori dallarını döner."""
    if not category_tag or not category_tag.strip():
        return []
    cleaned = category_tag.strip().lower()
    return list(CATEGORY_PARENTS.get(cleaned, ()))


def canonicalize_category_tag(
    category_tag: str | None,
    category_tags: list[str] | None = None,
    *,
    fallback_tag: str | None = None,
) -> str | None:
    """Alt taksonomi etiketini (ör. `en:smooth-peanut-butters`) kanonik kategoriye bağlar.

    Böylece OFF aramasından çekilip Supabase'e yazılan ürünler, bir sonraki
    `en:peanut-butters` sorgusunda veritabanı önbelleğinden kayıpsız bulunur.
    """
    cleaned = category_tag.strip().lower() if category_tag and category_tag.strip() else None
    if cleaned and cleaned in CATEGORY_LABELS_TR:
        return cleaned

    if category_tags:
        for tag in category_tags:
            candidate = tag.strip().lower() if isinstance(tag, str) and tag.strip() else None
            if candidate and candidate in CATEGORY_LABELS_TR:
                return candidate

    if fallback_tag and fallback_tag.strip():
        return fallback_tag.strip().lower()

    return cleaned


def _build_detected(
    tag: str,
    *,
    basis: NutritionBasis | None,
    matched_by: str,
) -> DetectedCategory:
    return DetectedCategory(
        category_tag=tag,
        label_tr=category_label_tr(tag) or tag,
        fallback_tags=CATEGORY_PARENTS.get(tag, ()),
        inferred_basis=basis,
        matched_by=matched_by,
    )


def detect_product_category(
    *,
    product_name: str | None,
    ingredients_text: str | None,
) -> DetectedCategory | None:
    """Ürün adı ve baskın ilk içeriklerden ürün türünü deterministik tespit eder."""
    norm_name = normalize_for_match(product_name or "")
    norm_ing = normalize_for_match(ingredients_text or "")
    parts = [p.strip() for p in re.split(r"[,;]", norm_ing) if p.strip()] if norm_ing else []
    first_item = parts[0] if parts else ""

    if norm_name:
        for pattern, tag, basis in _NAME_RULES:
            if pattern.search(norm_name):
                # Genel "cips" adı geldiyse ilk bileşene göre patates / mısır cipsine daralt
                if tag == "en:chips" and first_item:
                    if "patates" in first_item or "potato" in first_item:
                        return _build_detected("en:potato-chips", basis="per_100g", matched_by="name")
                    if "misir" in first_item or "corn" in first_item or "maize" in first_item:
                        return _build_detected("en:corn-chips", basis="per_100g", matched_by="name")
                return _build_detected(tag, basis=basis, matched_by="name")

    if not norm_ing:
        return None

    # İçerik listesinde baskın ilk 3 bileşene bak (etikette ağırlık sırasındadır)
    head_text = " ".join(parts[:3])

    if "yer fistig" in first_item or "peanut" in first_item:
        return _build_detected("en:peanut-butters", basis="per_100g", matched_by="ingredients")
    if ("findik" in head_text or "hazelnut" in head_text) and (
        "kakao" in norm_ing or "seker" in head_text or "hurma" in head_text
    ) and "bugday unu" not in norm_ing and "pirinc unu" not in norm_ing:
        return _build_detected("en:hazelnut-spreads", basis="per_100g", matched_by="ingredients")
    if "susam" in first_item or "sesame" in first_item:
        return _build_detected("en:tahini", basis="per_100g", matched_by="ingredients")
    if "yogurt kulturu" in norm_ing or "yogurt mayasi" in norm_ing:
        return _build_detected("en:yogurts", basis="per_100g", matched_by="ingredients")
    if "kefir" in norm_ing:
        return _build_detected("en:kefirs", basis="per_100ml", matched_by="ingredients")
    if ("inek sutu" in first_item or "pastorize sut" in first_item or first_item == "sut") and (
        "kakao" in norm_ing or "cikolata" in norm_ing
    ):
        return _build_detected("en:chocolate-milks", basis="per_100ml", matched_by="ingredients")
    if "inek sutu" in first_item or "pastorize sut" in first_item or first_item == "sut":
        return _build_detected("en:milks", basis="per_100ml", matched_by="ingredients")
    if "kakao kitlesi" in head_text and "kakao yagi" in norm_ing and "bugday unu" not in norm_ing:
        return _build_detected("en:dark-chocolates", basis="per_100g", matched_by="ingredients")
    if "patates" in first_item and ("bitkisel yag" in head_text or "aycicek yagi" in head_text):
        return _build_detected("en:potato-chips", basis="per_100g", matched_by="ingredients")
    if ("bugday unu" in head_text or "pirinc unu" in head_text or "yulaf" in head_text) and (
        "kakao" in norm_ing or "seker" in head_text or "hurma" in head_text
    ):
        return _build_detected("en:biscuits", basis="per_100g", matched_by="ingredients")
    if "bugday unu" in head_text and ("maya" in norm_ing or "tuz" in norm_ing):
        return _build_detected("en:crackers", basis="per_100g", matched_by="ingredients")

    return None
