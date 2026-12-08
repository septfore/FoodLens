"""Deterministik alternatif ürün filtreleme ve besin karşılaştırma servisi (Aşama 9).

Tasarım ve güvenlik kuralları (`docs/teknik_analiz.md`):
1. Kategori yoksa öneri üretilmez.
2. Yalnızca `source ∈ {off/open_food_facts, curated}`, içerik listesi yeterli
   (`sufficient`) ve hedefle aynı ölçü temelindeki (`per_100g ↔ per_100g` veya
   `per_100ml ↔ per_100ml`) adaylar değerlendirilir; birimler ASLA karıştırılmaz.
3. Her aday aynı deterministik kural motorundan kullanıcının kısıtlamalarıyla
   geçirilir; `CONFLICT`, `UNCERTAIN` ve `TRACE_WARNING` (iz uyarısı açıkken)
   olanlar elenir, yalnızca `NO_CONFLICT_FOUND` kalır.
4. Sıralama şeffaftır (Nutri-Score, ardından düşük şeker/doymuş yağ/tuz);
   "daha sağlıklı" veya "güvenli" ifadesi kullanılmaz.
"""

from __future__ import annotations

from app.schemas.alternative import (
    AlternativeProductOut,
    AlternativesResponse,
    ExcludedCountsOut,
    NutritionDiffOut,
)
from app.schemas.product import NutritionBasis, NutritionFactsItem, ProductResponse
from app.schemas.restriction import UserRestrictionInput
from app.services.dictionary_loader import IngredientDictionary
from app.services.product_store import STANDARD_CATEGORIES, resolve_category_family
from app.services.rule_engine import evaluate_product_ingredients

_NUTRISCORE_ORDER = {"A": 0, "B": 1, "C": 2, "D": 3, "E": 4}
_CATEGORY_LABELS = dict(STANDARD_CATEGORIES)

DEFAULT_RANKING_CRITERIA_TR = (
    "Önce Nutri-Score, ardından düşük şeker, düşük doymuş yağ ve düşük tuz "
    "değerine göre sıralandı."
)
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


def _compute_nutrition_diff(
    target: NutritionFactsItem | None,
    candidate: NutritionFactsItem | None,
) -> NutritionDiffOut | None:
    """Yalnızca aynı ölçü temelindeki iki besin tablosunun farkını hesaplar."""
    if target is None or candidate is None:
        return None
    if target.basis != candidate.basis or target.basis not in ("per_100g", "per_100ml"):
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


def _category_label_tr(category_tag: str | None) -> str | None:
    if not category_tag:
        return None
    family = resolve_category_family(category_tag)
    if family and family in _CATEGORY_LABELS:
        return _CATEGORY_LABELS[family]
    return category_tag.removeprefix("en:").replace("-", " ").title()


def find_alternatives(
    *,
    category_tag: str | None,
    candidates: list[ProductResponse],
    restrictions: list[UserRestrictionInput],
    dictionary: IngredientDictionary,
    target_barcode: str | None = None,
    target_name: str | None = None,
    comparison_basis: NutritionBasis | None = None,
    target_nutrition: NutritionFactsItem | None = None,
    limit: int = 5,
) -> AlternativesResponse:
    """Aday havuzunu deterministik kural motoru ve birim uyumuyla filtreler."""
    cleaned_category = (category_tag or "").strip() or None
    if cleaned_category is None:
        return AlternativesResponse(
            target_barcode=target_barcode,
            target_name=target_name,
            category_tag=None,
            category_label_tr=None,
            comparison_basis=None,
            ranking_criteria_tr=DEFAULT_RANKING_CRITERIA_TR,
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
            else None
        )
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

        # Eğer hedefin temeli henüz boşsa (ör. sadece kategori seçildiyse) ilk uygun
        # adayın temeli sabitlenir ki listede iki farklı birim asla yan yana gelmesin.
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

        grade = (
            candidate.scores.nutriscore_grade.upper()
            if candidate.scores and candidate.scores.nutriscore_grade
            else None
        )
        sort_key = (
            _NUTRISCORE_ORDER.get(grade or "", 9),
            cand_nutrition.sugars_g if cand_nutrition.sugars_g is not None else 9999.0,
            cand_nutrition.saturated_fat_g
            if cand_nutrition.saturated_fat_g is not None
            else 9999.0,
            cand_nutrition.salt_g if cand_nutrition.salt_g is not None else 9999.0,
            candidate.name.lower(),
        )

        accepted.append(
            (
                sort_key,
                AlternativeProductOut(
                    barcode=candidate.barcode,
                    name=candidate.name,
                    brand=candidate.brand,
                    category_tag=candidate.category_tag,
                    status_for_user="NO_CONFLICT_FOUND",
                    data_quality=candidate.data_quality,
                    nutrition=cand_nutrition,
                    nutrition_diff=diff,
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
        target_barcode=target_barcode,
        target_name=target_name,
        category_tag=cleaned_category,
        category_label_tr=_category_label_tr(cleaned_category),
        comparison_basis=effective_basis,
        ranking_criteria_tr=DEFAULT_RANKING_CRITERIA_TR,
        alternatives=top_items,
        excluded_count=excluded,
        message_tr=(
            COMPARISON_DISCLAIMER_TR if top_items else NO_ALTERNATIVES_MESSAGE_TR
        ),
    )
