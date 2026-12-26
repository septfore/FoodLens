"""Deterministik alternatif ürün ve marka bazlı aynı ürün karşılaştırma servisi.

Tasarım ve güvenlik kuralları (`docs/teknik_analiz.md` & `docs/marka_bazli_karsilastirma_notu.md`):
1. Kategori veya ürün grubu (`product_group`) yoksa öneri üretilmez.
2. Yalnızca `source ∈ {off/open_food_facts, curated}`, içerik listesi yeterli
   (`sufficient`) ve hedefle aynı ölçü temelindeki (`per_100g ↔ per_100g` veya
   `per_100ml ↔ per_100ml`) adaylar değerlendirilir; birimler ASLA karıştırılmaz.
3. Her aday aynı deterministik kural motorundan kullanıcının kısıtlamalarıyla
   geçirilir; `CONFLICT`, `UNCERTAIN` ve `TRACE_WARNING` (iz uyarısı açıkken)
   olanlar elenir, yalnızca `NO_CONFLICT_FOUND` kalır.
4. Sıralama şeffaf ve kullanıcı önceliğine göre seçilebilirdir (`nutriscore`,
   `fat`, `sugars`, `protein`, `salt`, `additives`); "daha sağlıklı" veya
   "güvenli" ifadesi ASLA kullanılmaz.
5. Markalar arası içerik/katkı (E-kod) farkları ve 1 paket (ör. 200 ml) besin
   değerleri yalnızca doğrulanmış sözlük ve sayısal veriden deterministik üretilir.
"""

from __future__ import annotations

from app.schemas.alternative import (
    AlternativeProductOut,
    AlternativesResponse,
    ComparisonMode,
    ExcludedCountsOut,
    NutritionDiffOut,
    ProductGroupOut,
    SortByOption,
)
from app.schemas.product import NutritionBasis, NutritionFactsItem, ProductResponse
from app.schemas.restriction import UserRestrictionInput
from app.services.category_detector import category_label_tr as _lookup_category_label_tr
from app.services.dictionary_loader import IngredientDictionary
from app.services.ingredient_diff import (
    compute_ingredient_diff,
    extract_ingredient_profile,
)
from app.services.product_store import STANDARD_CATEGORIES, resolve_category_family
from app.services.rule_engine import evaluate_product_ingredients

_NUTRISCORE_ORDER = {"A": 0, "B": 1, "C": 2, "D": 3, "E": 4}
_CATEGORY_LABELS = dict(STANDARD_CATEGORIES)

DEFAULT_RANKING_CRITERIA_TR = (
    "Önce Nutri-Score, ardından düşük şeker, düşük doymuş yağ ve düşük tuz "
    "değerine göre sıralandı."
)
RANKING_CRITERIA_MAP: dict[SortByOption, str] = {
    "nutriscore": DEFAULT_RANKING_CRITERIA_TR,
    "fat": (
        "Önce en düşük toplam yağ, ardından düşük doymuş yağ ve düşük enerji "
        "değerine göre sıralandı."
    ),
    "sugars": (
        "Önce en düşük şeker, ardından düşük karbonhidrat ve düşük enerji "
        "değerine göre sıralandı."
    ),
    "protein": (
        "Önce en yüksek protein, ardından düşük şeker ve Nutri-Score "
        "değerine göre sıralandı."
    ),
    "salt": (
        "Önce en düşük tuz, ardından düşük şeker ve Nutri-Score "
        "değerine göre sıralandı."
    ),
    "additives": (
        "Önce en az katkı maddesi (E-kod) sayısı, ardından Nutri-Score ve "
        "düşük şeker değerine göre sıralandı."
    ),
}

COMPARISON_DISCLAIMER_TR = (
    "Bu liste bir karşılaştırmadır; güvenlik garantisi veya tıbbi tavsiye "
    "değildir. Tüketmeden önce ürün ambalajını her zaman kontrol edin."
)
NO_ALTERNATIVES_MESSAGE_TR = "Yeterli veriye sahip uygun alternatif bulunamadı."
NO_CATEGORY_MESSAGE_TR = (
    "Bu ürünün kategori bilgisi bulunamadığı için alternatif karşılaştırması "
    "yapılamıyor."
)


def resolve_product_comparison_basis(product: ProductResponse) -> NutritionBasis | None:
    """Ürünün karşılaştırma ölçü temelini (`per_100g` veya `per_100ml`) belirler.

    `per_serving` veya birimi belirsiz ürünler 100 g / 100 ml ile karşılaştırılmaz.
    """
    q_unit = product.quantity.unit if product.quantity else None

    for item in product.nutrition:
        if item.basis == "per_100g":
            if q_unit == "ml":
                return None
            return "per_100g"
        if item.basis == "per_100ml":
            if q_unit == "g":
                return None
            return "per_100ml"

    if q_unit == "g":
        return "per_100g"
    if q_unit == "ml":
        return "per_100ml"
    return None


def _nutrition_for_basis(
    nutrition_list: list[NutritionFactsItem],
    basis: NutritionBasis | None,
) -> NutritionFactsItem | None:
    if basis not in ("per_100g", "per_100ml"):
        return None
    for item in nutrition_list:
        if item.basis == basis:
            return item
    return None


def _scale_nutrition_for_pack(
    nutrition: NutritionFactsItem | None,
    *,
    pack_value: float | None,
    pack_unit: str | None,
) -> tuple[str | None, NutritionFactsItem | None]:
    """100 g / 100 ml tablosundan tam ambalaj (ör. 200 ml) besin değerini ölçekler."""
    if nutrition is None or pack_value is None or pack_value <= 0:
        return None, None
    if nutrition.basis == "per_100ml" and pack_unit != "ml":
        return None, None
    if nutrition.basis == "per_100g" and pack_unit != "g":
        return None, None
    if nutrition.basis not in ("per_100g", "per_100ml"):
        return None, None

    factor = pack_value / 100.0
    label = f"1 paket ({pack_value:g} {pack_unit})"

    def _scale(val: float | None) -> float | None:
        if val is None:
            return None
        return round(val * factor, 2)

    scaled = NutritionFactsItem(
        basis="per_serving",
        serving_label=label,
        energy_kcal=_scale(nutrition.energy_kcal),
        fat_g=_scale(nutrition.fat_g),
        saturated_fat_g=_scale(nutrition.saturated_fat_g),
        carbohydrates_g=_scale(nutrition.carbohydrates_g),
        sugars_g=_scale(nutrition.sugars_g),
        fiber_g=_scale(nutrition.fiber_g),
        protein_g=_scale(nutrition.protein_g),
        salt_g=_scale(nutrition.salt_g),
    )
    return label, scaled


def _compute_nutrition_diff(
    target: NutritionFactsItem | None,
    candidate: NutritionFactsItem | None,
    *,
    allow_per_serving: bool = False,
) -> NutritionDiffOut | None:
    """Yalnızca aynı ölçü temelindeki iki besin tablosunun farkını hesaplar."""
    if target is None or candidate is None:
        return None
    allowed_bases: tuple[str, ...] = (
        ("per_100g", "per_100ml", "per_serving")
        if allow_per_serving
        else ("per_100g", "per_100ml")
    )
    if target.basis != candidate.basis or target.basis not in allowed_bases:
        return None

    def _diff(c_val: float | None, t_val: float | None) -> float | None:
        if c_val is None or t_val is None:
            return None
        return round(c_val - t_val, 2)

    diff = NutritionDiffOut(
        energy_kcal=_diff(candidate.energy_kcal, target.energy_kcal),
        fat_g=_diff(candidate.fat_g, target.fat_g),
        saturated_fat_g=_diff(candidate.saturated_fat_g, target.saturated_fat_g),
        carbohydrates_g=_diff(candidate.carbohydrates_g, target.carbohydrates_g),
        sugars_g=_diff(candidate.sugars_g, target.sugars_g),
        fiber_g=_diff(candidate.fiber_g, target.fiber_g),
        protein_g=_diff(candidate.protein_g, target.protein_g),
        salt_g=_diff(candidate.salt_g, target.salt_g),
    )
    has_any = any(
        val is not None
        for val in (
            diff.energy_kcal,
            diff.fat_g,
            diff.saturated_fat_g,
            diff.carbohydrates_g,
            diff.sugars_g,
            diff.fiber_g,
            diff.protein_g,
            diff.salt_g,
        )
    )
    return diff if has_any else None


def _build_sort_key(
    *,
    sort_by: SortByOption,
    grade: str | None,
    nutrition: NutritionFactsItem,
    additive_count: int,
    name: str,
) -> tuple:
    ns_rank = _NUTRISCORE_ORDER.get(grade or "", 9)
    fat = nutrition.fat_g if nutrition.fat_g is not None else 9999.0
    sat_fat = (
        nutrition.saturated_fat_g if nutrition.saturated_fat_g is not None else 9999.0
    )
    carbs = (
        nutrition.carbohydrates_g if nutrition.carbohydrates_g is not None else 9999.0
    )
    sugars = nutrition.sugars_g if nutrition.sugars_g is not None else 9999.0
    protein_desc = -nutrition.protein_g if nutrition.protein_g is not None else 9999.0
    salt = nutrition.salt_g if nutrition.salt_g is not None else 9999.0
    energy = nutrition.energy_kcal if nutrition.energy_kcal is not None else 9999.0
    name_l = name.lower()

    if sort_by == "fat":
        return (fat, sat_fat, energy, ns_rank, name_l)
    if sort_by == "sugars":
        return (sugars, carbs, energy, ns_rank, name_l)
    if sort_by == "protein":
        return (protein_desc, sugars, ns_rank, name_l)
    if sort_by == "salt":
        return (salt, sugars, ns_rank, name_l)
    if sort_by == "additives":
        return (additive_count, ns_rank, sugars, fat, name_l)
    # Varsayılan: nutriscore
    return (ns_rank, sugars, sat_fat, salt, name_l)


def _category_label_tr(category_tag: str | None) -> str | None:
    if not category_tag:
        return None
    direct = _lookup_category_label_tr(category_tag)
    if direct and direct != category_tag.removeprefix("en:").replace("-", " ").title():
        return direct
    family = resolve_category_family(category_tag)
    if family and family in _CATEGORY_LABELS:
        return _CATEGORY_LABELS[family]
    return direct


def find_alternatives(
    *,
    category_tag: str | None,
    candidates: list[ProductResponse],
    restrictions: list[UserRestrictionInput],
    dictionary: IngredientDictionary,
    comparison_mode: ComparisonMode = "category",
    product_group: ProductGroupOut | None = None,
    sort_by: SortByOption = "nutriscore",
    target_barcode: str | None = None,
    target_name: str | None = None,
    target_brand: str | None = None,
    target_ingredients_text: str | None = None,
    target_quantity_value: float | None = None,
    target_quantity_unit: str | None = None,
    comparison_basis: NutritionBasis | None = None,
    target_nutrition: NutritionFactsItem | None = None,
    limit: int = 5,
) -> AlternativesResponse:
    """Aday havuzunu deterministik kural motoru, birim uyumu ve marka farklarıyla işler."""
    cleaned_category = (category_tag or "").strip() or (
        product_group.parent_category_tag if product_group else None
    )
    ranking_criteria = RANKING_CRITERIA_MAP.get(sort_by, DEFAULT_RANKING_CRITERIA_TR)

    if cleaned_category is None and product_group is None:
        return AlternativesResponse(
            comparison_mode=comparison_mode,
            product_group=product_group,
            sort_by=sort_by,
            target_barcode=target_barcode,
            target_name=target_name,
            target_brand=target_brand,
            category_tag=None,
            category_label_tr=None,
            comparison_basis=None,
            ranking_criteria_tr=ranking_criteria,
            alternatives=[],
            excluded_count=ExcludedCountsOut(),
            message_tr=NO_CATEGORY_MESSAGE_TR,
        )

    effective_basis: NutritionBasis | None = (
        comparison_basis
        if comparison_basis in ("per_100g", "per_100ml")
        else (
            target_nutrition.basis
            if target_nutrition and target_nutrition.basis in ("per_100g", "per_100ml")
            else (
                ("per_100ml" if product_group.expected_unit == "ml" else "per_100g")
                if comparison_mode == "brand_group" and product_group is not None
                else None
            )
        )
    )

    target_basis_nutrition = (
        target_nutrition
        if target_nutrition
        and (effective_basis is None or target_nutrition.basis == effective_basis)
        else None
    )
    target_pack_label, target_pack_nutrition = _scale_nutrition_for_pack(
        target_basis_nutrition,
        pack_value=target_quantity_value,
        pack_unit=target_quantity_unit,
    )
    target_additive_count = (
        extract_ingredient_profile(target_ingredients_text, dictionary).additive_count
        if target_ingredients_text and target_ingredients_text.strip()
        else None
    )

    excluded = ExcludedCountsOut()
    accepted: list[tuple[tuple, AlternativeProductOut]] = []

    for candidate in candidates:
        if target_barcode and candidate.barcode == target_barcode:
            continue

        # 1. Kaynak ve veri yeterliliği filtresi
        if candidate.source.type not in ("off", "open_food_facts", "curated"):
            excluded.insufficient_data += 1
            continue
        if (
            not candidate.ingredients_text
            or not candidate.ingredients_text.strip()
            or candidate.data_quality.ingredients != "sufficient"
        ):
            excluded.insufficient_data += 1
            continue

        # 2. Ölçü birimi uyumu (100 g ↔ 100 g, 100 ml ↔ 100 ml — ASLA karıştırılmaz!)
        cand_basis = resolve_product_comparison_basis(candidate)
        if cand_basis not in ("per_100g", "per_100ml"):
            excluded.insufficient_data += 1
            continue
        if effective_basis is not None and cand_basis != effective_basis:
            excluded.insufficient_data += 1
            continue

        # Marka grubu modunda ambalaj boyutu tolerans koruması (ör. 200 ml ile 1000 ml karışmasın)
        cand_q_val = candidate.quantity.value if candidate.quantity else None
        cand_q_unit = candidate.quantity.unit if candidate.quantity else None
        if (
            comparison_mode == "brand_group"
            and product_group is not None
            and product_group.target_pack_value is not None
            and cand_q_val is not None
            and product_group.pack_tolerance_pct > 0
        ):
            max_delta = (
                product_group.target_pack_value * product_group.pack_tolerance_pct / 100.0
            )
            if abs(cand_q_val - product_group.target_pack_value) > max_delta + 1e-6:
                excluded.insufficient_data += 1
                continue

        cand_nutrition = _nutrition_for_basis(candidate.nutrition, cand_basis)
        if cand_nutrition is None:
            excluded.insufficient_data += 1
            continue

        # 3. Deterministik kural motoru değerlendirmesi
        evaluation = evaluate_product_ingredients(
            ingredients_text=candidate.ingredients_text,
            restrictions=restrictions,
            dictionary=dictionary,
            declared_allergens=candidate.declared_allergens,
            text_confirmed_by_user=True,
            source_text_label_tr=candidate.source.label_tr,
        )

        if evaluation.overall_status == "CONFLICT":
            excluded.conflict += 1
            continue
        if evaluation.overall_status == "TRACE_WARNING":
            excluded.trace_warning += 1
            continue
        if evaluation.overall_status != "NO_CONFLICT_FOUND":
            excluded.uncertain += 1
            continue

        # Eğer hedefin temeli henüz boşsa ilk uygun adayın temeli sabitlenir
        if effective_basis is None:
            effective_basis = cand_basis

        notes: list[str] = []
        if not evaluation.has_cross_contamination_info:
            notes.append("Etiket üzerinde çapraz bulaşma bilgisi bulunamadı.")
        elif evaluation.trace_notice_tr:
            notes.append(evaluation.trace_notice_tr)
        if candidate.source.verification != "curated":
            notes.append(
                "Ürün bilgisi doğrulanmamış kaynaktan (Open Food Facts) alınmıştır."
            )

        diff = _compute_nutrition_diff(
            target_nutrition
            if target_nutrition and target_nutrition.basis == effective_basis
            else None,
            cand_nutrition,
        )

        cand_pack_label, cand_pack_nutrition = _scale_nutrition_for_pack(
            cand_nutrition,
            pack_value=cand_q_val,
            pack_unit=cand_q_unit,
        )
        # 1 paket farkı yalnızca aynı birim ve neredeyse aynı paket boyunda (%5 tolerans) hesaplanır
        can_diff_pack = (
            target_pack_nutrition is not None
            and cand_pack_nutrition is not None
            and target_quantity_value is not None
            and cand_q_val is not None
            and target_quantity_unit == cand_q_unit
            and abs(cand_q_val - target_quantity_value)
            / max(target_quantity_value, 1.0)
            <= 0.05
        )
        pack_diff = (
            _compute_nutrition_diff(
                target_pack_nutrition,
                cand_pack_nutrition,
                allow_per_serving=True,
            )
            if can_diff_pack
            else None
        )

        ingredient_diff = compute_ingredient_diff(
            target_text=target_ingredients_text,
            candidate_text=candidate.ingredients_text,
            dictionary=dictionary,
            nutrition_diff=diff,
        )
        cand_additive_count = (
            ingredient_diff.additive_count_candidate
            if ingredient_diff is not None
            else extract_ingredient_profile(
                candidate.ingredients_text, dictionary
            ).additive_count
        )

        grade = (
            candidate.scores.nutriscore_grade.upper()
            if candidate.scores and candidate.scores.nutriscore_grade
            else None
        )
        sort_key = _build_sort_key(
            sort_by=sort_by,
            grade=grade,
            nutrition=cand_nutrition,
            additive_count=cand_additive_count,
            name=candidate.name,
        )

        accepted.append(
            (
                sort_key,
                AlternativeProductOut(
                    barcode=candidate.barcode,
                    name=candidate.name,
                    brand=candidate.brand,
                    category_tag=candidate.category_tag,
                    product_group_key=candidate.product_group_key,
                    quantity_value=cand_q_val,
                    quantity_unit=cand_q_unit,
                    status_for_user="NO_CONFLICT_FOUND",
                    data_quality=candidate.data_quality,
                    nutrition=cand_nutrition,
                    nutrition_diff=diff,
                    pack_label_tr=cand_pack_label,
                    pack_nutrition=cand_pack_nutrition,
                    pack_nutrition_diff=pack_diff,
                    additive_count=cand_additive_count,
                    ingredient_diff=ingredient_diff,
                    scores=candidate.scores,
                    source=candidate.source,
                    has_cross_contamination_info=evaluation.has_cross_contamination_info,
                    notes_tr=notes,
                ),
            )
        )

    accepted.sort(key=lambda pair: pair[0])
    top_items = [item for _, item in accepted[: max(1, min(limit, 20))]]

    return AlternativesResponse(
        comparison_mode=comparison_mode,
        product_group=product_group,
        sort_by=sort_by,
        target_barcode=target_barcode,
        target_name=target_name,
        target_brand=target_brand,
        target_nutrition=target_basis_nutrition,
        target_pack_label_tr=target_pack_label,
        target_pack_nutrition=target_pack_nutrition,
        target_additive_count=target_additive_count,
        category_tag=cleaned_category,
        category_label_tr=_category_label_tr(cleaned_category),
        comparison_basis=effective_basis,
        ranking_criteria_tr=ranking_criteria,
        alternatives=top_items,
        excluded_count=excluded,
        message_tr=(
            COMPARISON_DISCLAIMER_TR if top_items else NO_ALTERNATIVES_MESSAGE_TR
        ),
    )
