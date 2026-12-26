"""Open Food Facts ham verisini FoodWise ürün şemasına dönüştürür.

Bu modül tamamen saf fonksiyonlardan oluşur (ağ veya veritabanı çağrısı yapmaz).
Böylece farklı veri eksikliği ve birim senaryoları `pytest` ile kolayca test edilir.
"""

from __future__ import annotations

from datetime import datetime, timezone
import re
from typing import Any

from app.schemas.product import (
    DataQualityLevel,
    DeclaredAllergen,
    NutritionBasis,
    NutritionFactsItem,
    ProductDataQuality,
    ProductQuantity,
    ProductResponse,
    ProductScores,
    ProductSourceInfo,
)
from app.services.category_detector import OVERLY_BROAD_OFF_TAGS

# Türk Gıda Kodeksi 14 ana alerjen + OFF taksonomi eşleştirmesi.
_OFF_ALLERGEN_MAP: dict[str, tuple[str, str]] = {
    "en:gluten": ("gluten", "Glüten"),
    "en:milk": ("milk", "Süt ve Süt Ürünleri"),
    "en:nuts": ("nuts", "Sert Kabuklu Yemişler"),
    "en:peanuts": ("peanut", "Yer Fıstığı"),
    "en:soybeans": ("soy", "Soya"),
    "en:eggs": ("egg", "Yumurta"),
    "en:sesame-seeds": ("sesame", "Susam"),
    "en:fish": ("fish", "Balık"),
    "en:crustaceans": ("crustaceans", "Kabuklular"),
    "en:molluscs": ("molluscs", "Yumuşakçalar"),
    "en:celery": ("celery", "Kereviz"),
    "en:mustard": ("mustard", "Hardal"),
    "en:lupin": ("lupin", "Acı Bakla"),
    "en:sulphur-dioxide-and-sulphites": ("sulphites", "Kükürt Dioksit / Sülfitler"),
}

_LIQUID_UNITS = {"ml", "l", "lt", "cl", "dl"}
_SOLID_UNITS = {"g", "gr", "kg", "mg"}
_QUANTITY_REGEX = re.compile(
    r"(\d+(?:[.,]\d+)?)\s*(ml|l|lt|cl|dl|kg|gr|g|mg)\b",
    re.IGNORECASE,
)


def normalize_barcode(raw_barcode: str) -> str | None:
    """Barkod metnindeki boşluk/tireleri temizler; 8-14 haneli sayıysa döner."""
    cleaned = re.sub(r"[\s\-]", "", raw_barcode.strip())
    if not cleaned.isdigit() or not (8 <= len(cleaned) <= 14):
        return None
    return cleaned


def _clean_str(value: Any) -> str | None:
    if not isinstance(value, str):
        return None
    cleaned = value.strip()
    return cleaned if cleaned else None


def _to_non_negative_float(value: Any) -> float | None:
    if value is None or isinstance(value, bool):
        return None
    try:
        parsed = float(value)
    except (TypeError, ValueError):
        return None
    if parsed < 0:
        return None
    return round(parsed, 2)


def _extract_quantity(raw: dict[str, Any]) -> ProductQuantity | None:
    raw_qty = _clean_str(raw.get("quantity"))
    unit_raw = _clean_str(raw.get("product_quantity_unit"))
    val = _to_non_negative_float(raw.get("product_quantity"))

    unit: str | None = None
    if unit_raw:
        lower = unit_raw.lower()
        if lower in _LIQUID_UNITS:
            unit = "ml"
        elif lower in _SOLID_UNITS:
            unit = "g"
        else:
            unit = lower

    if unit is None and raw_qty:
        match = _QUANTITY_REGEX.search(raw_qty)
        if match:
            matched_val = _to_non_negative_float(match.group(1).replace(",", "."))
            matched_unit = match.group(2).lower()
            if val is None:
                val = matched_val
            if matched_unit in _LIQUID_UNITS:
                unit = "ml"
            elif matched_unit in _SOLID_UNITS:
                unit = "g"

    if val is None and unit is None and raw_qty is None:
        return None

    return ProductQuantity(value=val, unit=unit, raw=raw_qty)


def _resolve_per_100_basis(
    raw: dict[str, Any],
    quantity: ProductQuantity | None,
) -> NutritionBasis | None:
    """100 g ve 100 ml ayrımını yapar; belirlenemiyorsa tahmin yürütmez."""
    per = (_clean_str(raw.get("nutrition_data_per")) or "").lower().replace(" ", "")
    if per == "100ml":
        return "per_100ml"
    if per == "100g":
        if quantity and quantity.unit == "ml":
            return "per_100ml"
        return "per_100g"

    if quantity and quantity.unit == "ml":
        return "per_100ml"
    if quantity and quantity.unit == "g":
        return "per_100g"

    return None


def _extract_nutrition_row(
    nutriments: dict[str, Any],
    *,
    suffix: str,
    basis: NutritionBasis,
    serving_label: str | None = None,
) -> NutritionFactsItem | None:
    energy_kcal = _to_non_negative_float(nutriments.get(f"energy-kcal_{suffix}"))
    if energy_kcal is None:
        energy_kj = _to_non_negative_float(nutriments.get(f"energy-kj_{suffix}"))
        if energy_kj is not None:
            energy_kcal = round(energy_kj / 4.184, 1)

    item = NutritionFactsItem(
        basis=basis,
        serving_label=serving_label,
        energy_kcal=energy_kcal,
        fat_g=_to_non_negative_float(nutriments.get(f"fat_{suffix}")),
        saturated_fat_g=_to_non_negative_float(
            nutriments.get(f"saturated-fat_{suffix}")
        ),
        carbohydrates_g=_to_non_negative_float(
            nutriments.get(f"carbohydrates_{suffix}")
        ),
        sugars_g=_to_non_negative_float(nutriments.get(f"sugars_{suffix}")),
        fiber_g=_to_non_negative_float(nutriments.get(f"fiber_{suffix}")),
        protein_g=_to_non_negative_float(nutriments.get(f"proteins_{suffix}")),
        salt_g=_to_non_negative_float(nutriments.get(f"salt_{suffix}")),
    )

    values = [
        item.energy_kcal,
        item.fat_g,
        item.saturated_fat_g,
        item.carbohydrates_g,
        item.sugars_g,
        item.fiber_g,
        item.protein_g,
        item.salt_g,
    ]
    if all(v is None for v in values):
        return None
    return item


def _extract_allergens(raw: dict[str, Any]) -> list[DeclaredAllergen]:
    declarations: list[DeclaredAllergen] = []
    seen: set[tuple[str, str]] = set()

    for field_name, decl_type in (
        ("allergens_tags", "contains"),
        ("traces_tags", "traces"),
    ):
        tags = raw.get(field_name)
        if not isinstance(tags, list):
            continue
        for tag in tags:
            if not isinstance(tag, str) or not tag.strip():
                continue
            normalized_tag = tag.strip().lower()
            if normalized_tag in _OFF_ALLERGEN_MAP:
                code, label_tr = _OFF_ALLERGEN_MAP[normalized_tag]
            else:
                code = normalized_tag.split(":", 1)[-1].replace("-", "_")
                label_tr = code.replace("_", " ").capitalize()

            key = (code, decl_type)
            if key in seen:
                continue
            seen.add(key)
            declarations.append(
                DeclaredAllergen(
                    code=code,
                    label_tr=label_tr,
                    type=decl_type,
                    source="off_tags",
                )
            )

    return declarations


def _extract_scores(raw: dict[str, Any]) -> ProductScores | None:
    grade = _clean_str(raw.get("nutriscore_grade"))
    if grade:
        grade_lower = grade.lower()
        grade = grade_lower.upper() if grade_lower in {"a", "b", "c", "d", "e"} else None

    nova_raw = raw.get("nova_group")
    nova_group: int | None = None
    if isinstance(nova_raw, int) and 1 <= nova_raw <= 4:
        nova_group = nova_raw
    elif isinstance(nova_raw, str) and nova_raw.isdigit():
        parsed = int(nova_raw)
        if 1 <= parsed <= 4:
            nova_group = parsed

    if grade is None and nova_group is None:
        return None

    return ProductScores(
        nutriscore_grade=grade,
        nova_group=nova_group,
        source="open_food_facts",
    )


def _format_last_modified(raw_ts: Any) -> str | None:
    if not isinstance(raw_ts, (int, float)) or raw_ts <= 0:
        return None
    dt = datetime.fromtimestamp(raw_ts, tz=timezone.utc)
    return dt.isoformat().replace("+00:00", "Z")


def normalize_off_product(
    barcode: str,
    raw: dict[str, Any],
    *,
    cached: bool = False,
) -> ProductResponse:
    """Open Food Facts `product` sözlüğünü standart `ProductResponse` hâline getirir."""
    issues: list[str] = []

    # 1. Ürün adı ve marka
    name = (
        _clean_str(raw.get("product_name_tr"))
        or _clean_str(raw.get("product_name"))
    )
    if name is None:
        name = "İsimsiz Ürün"
        issues.append("Ürün adı Open Food Facts kaydında eksik.")

    brand = _clean_str(raw.get("brands"))

    # 2. En spesifik kategori etiketi + dar→geniş OFF taksonomi zinciri
    category_tag: str | None = None
    category_tags: list[str] = []
    categories = raw.get("categories_tags")
    if isinstance(categories, list) and categories:
        en_tags = [
            cleaned.lower()
            for item in categories
            if (cleaned := _clean_str(item)) is not None
            and cleaned.lower().startswith("en:")
        ]
        if en_tags:
            category_tag = en_tags[-1]
            # Dar → geniş sırayla en fazla 4 anlamlı üst kategori etiketini sakla
            seen_cats: set[str] = set()
            for tag in reversed(en_tags):
                if tag in seen_cats or tag in OVERLY_BROAD_OFF_TAGS:
                    continue
                seen_cats.add(tag)
                category_tags.append(tag)
                if len(category_tags) >= 4:
                    break
            if not category_tags:
                category_tags = [en_tags[-1]]
        else:
            last_cat = _clean_str(categories[-1])
            if last_cat:
                category_tag = last_cat.lower()
                category_tags = [category_tag]

    # 3. Miktar ve birim
    quantity = _extract_quantity(raw)

    # 4. İçerik listesi ve dil
    ingredients_tr = _clean_str(raw.get("ingredients_text_tr"))
    ingredients_default = _clean_str(raw.get("ingredients_text"))
    ingredients_en = _clean_str(raw.get("ingredients_text_en"))

    ingredients_text: str | None = None
    ingredients_lang: str | None = None
    if ingredients_tr:
        ingredients_text = ingredients_tr
        ingredients_lang = "tr"
    elif ingredients_default:
        ingredients_text = ingredients_default
        ingredients_lang = "unknown"
    elif ingredients_en:
        ingredients_text = ingredients_en
        ingredients_lang = "en"

    # 5. Durum etiketleri (eksik veri işaretleri)
    states_raw = raw.get("states_tags")
    states: set[str] = (
        {s.strip().lower() for s in states_raw if isinstance(s, str)}
        if isinstance(states_raw, list)
        else set()
    )

    # İçerik veri yeterliliği
    ingredient_quality: DataQualityLevel
    if not ingredients_text:
        ingredient_quality = "insufficient"
        issues.append(
            "İçerik listesi bulunmuyor; analiz için etiketi fotoğraflayabilirsiniz."
        )
    elif len(ingredients_text) < 10:
        ingredient_quality = "partial"
        issues.append("İçerik metni çok kısa veya eksik görünüyor.")
    elif "en:ingredients-to-be-completed" in states:
        ingredient_quality = "partial"
        issues.append("Open Food Facts kaydında içerik bilgisi tamamlanmamış işaretli.")
    else:
        ingredient_quality = "sufficient"

    if ingredients_text and ingredients_lang == "en":
        issues.append("İçerik listesi İngilizce kayıtlı; Türkçe ambalaj ile karşılaştırın.")

    # 6. Besin değerleri (100 g / 100 ml / porsiyon kesin ayrılır)
    nutriments = raw.get("nutriments")
    nutrition_rows: list[NutritionFactsItem] = []
    per_100_row: NutritionFactsItem | None = None

    if isinstance(nutriments, dict) and nutriments:
        basis = _resolve_per_100_basis(raw, quantity)
        if basis is not None:
            per_100_row = _extract_nutrition_row(
                nutriments,
                suffix="100g",
                basis=basis,
            )
            if per_100_row is not None:
                nutrition_rows.append(per_100_row)
        else:
            # 100g anahtarı varsa ama birim (g/ml) belirsizse tahmin yapılmaz.
            has_any_100 = any(
                k.endswith("_100g") for k in nutriments.keys() if isinstance(k, str)
            )
            if has_any_100:
                issues.append(
                    "Besin değerlerinin 100 g mı yoksa 100 ml mi olduğu doğrulanamadı."
                )

        serving_label = _clean_str(raw.get("serving_size"))
        if serving_label:
            serving_row = _extract_nutrition_row(
                nutriments,
                suffix="serving",
                basis="per_serving",
                serving_label=serving_label,
            )
            if serving_row is not None:
                nutrition_rows.append(serving_row)

    # Besin veri yeterliliği
    nutrition_quality: DataQualityLevel
    if per_100_row is None:
        nutrition_quality = "insufficient"
        if not any("100 g mı yoksa 100 ml" in issue for issue in issues):
            issues.append("100 g / 100 ml besin değerleri bulunmuyor.")
    else:
        core_fields = [
            per_100_row.energy_kcal,
            per_100_row.fat_g,
            per_100_row.saturated_fat_g,
            per_100_row.sugars_g,
            per_100_row.protein_g,
            per_100_row.salt_g,
        ]
        present_core = sum(1 for v in core_fields if v is not None)
        if present_core < 3:
            nutrition_quality = "insufficient"
            issues.append("Temel besin değerlerinin çoğu eksik.")
        elif (
            present_core < 6
            or "en:nutrition-facts-to-be-completed" in states
        ):
            nutrition_quality = "partial"
            issues.append("Bazı besin değerleri eksik.")
        else:
            nutrition_quality = "sufficient"
            if per_100_row.fiber_g is None:
                issues.append("Lif (fiber) besin değeri eksik.")

    # 7. Beyan edilen alerjenler ve skorlar
    declared_allergens = _extract_allergens(raw)
    scores = _extract_scores(raw)

    return ProductResponse(
        barcode=barcode,
        name=name,
        brand=brand,
        category_tag=category_tag,
        category_tags=category_tags,
        quantity=quantity,
        ingredients_text=ingredients_text,
        ingredients_lang=ingredients_lang,
        declared_allergens=declared_allergens,
        nutrition=nutrition_rows,
        scores=scores,
        data_quality=ProductDataQuality(
            ingredients=ingredient_quality,
            nutrition=nutrition_quality,
            issues=issues,
        ),
        source=ProductSourceInfo(
            type="open_food_facts",
            label_tr="Open Food Facts",
            verification="unverified",
            url=f"https://world.openfoodfacts.org/product/{barcode}",
            last_modified=_format_last_modified(raw.get("last_modified_t")),
            attribution="Veriler Open Food Facts katkıcılarına aittir (ODbL).",
        ),
        cached=cached,
    )
