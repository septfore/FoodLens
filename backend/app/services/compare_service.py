"""Herhangi iki ürünü (barkod, geçmiş veya OCR etiketi) yan yana karşılaştıran servis.

Güvenlik ve şeffaflık kuralları:
- Her iki ürün aynı deterministik kural motorundan kullanıcının kısıtlamalarıyla geçer.
- Ölçü birimleri farklıysa (`100 g` vs `100 ml`) sayısal besin farkı ASLA
  hesaplanmaz; yalnızca her ürünün kendi değerleri ve içerik/kısıtlama farkları verilir.
- İçerik ve katkı (E-kod) farkı her iki yön için simetrik hesaplanır (B vs A ve A vs B).
- Hiçbir ürün için "güvenli" veya "daha sağlıklı" ifadesi kullanılmaz.
"""

from __future__ import annotations

from app.schemas.analysis import FindingEvidenceOut, RestrictionFindingOut
from app.schemas.compare import ComparedProductSummaryOut, CompareResponse
from app.schemas.product import NutritionBasis, ProductResponse
from app.schemas.restriction import UserRestrictionInput
from app.services.alternatives import (
    COMPARISON_DISCLAIMER_TR,
    _compute_nutrition_diff,
    _nutrition_for_basis,
    _scale_nutrition_for_pack,
    resolve_product_comparison_basis,
)
from app.services.dictionary_loader import IngredientDictionary
from app.services.ingredient_diff import (
    compute_ingredient_diff,
    extract_ingredient_profile,
)
from app.services.rule_engine import evaluate_product_ingredients


def _basis_label_tr(basis: NutritionBasis | None) -> str:
    if basis == "per_100ml":
        return "100 ml"
    if basis == "per_100g":
        return "100 g"
    if basis == "per_serving":
        return "porsiyon"
    return "belirsiz birim"


def _summarize_product(
    *,
    product: ProductResponse,
    restrictions: list[UserRestrictionInput],
    dictionary: IngredientDictionary,
) -> tuple[ComparedProductSummaryOut, float | None, str | None]:
    evaluation = evaluate_product_ingredients(
        ingredients_text=product.ingredients_text,
        restrictions=restrictions,
        dictionary=dictionary,
        declared_allergens=product.declared_allergens,
        text_confirmed_by_user=True,
        source_text_label_tr=product.source.label_tr,
    )
    basis = resolve_product_comparison_basis(product)
    primary_nutrition = _nutrition_for_basis(product.nutrition, basis)
    q_val = product.quantity.value if product.quantity else None
    q_unit = product.quantity.unit if product.quantity else None
    pack_label, pack_nutrition = _scale_nutrition_for_pack(
        primary_nutrition,
        pack_value=q_val,
        pack_unit=q_unit,
    )
    profile = extract_ingredient_profile(product.ingredients_text, dictionary)

    summary = ComparedProductSummaryOut(
        barcode=product.barcode if not product.barcode.startswith("inline:") else None,
        name=product.name,
        brand=product.brand,
        category_tag=product.category_tag,
        product_group_key=product.product_group_key,
        quantity_value=q_val,
        quantity_unit=q_unit,
        overall_status=evaluation.overall_status,  # type: ignore[arg-type]
        status_label_tr=evaluation.status_label_tr,
        findings=[
            RestrictionFindingOut(
                restriction_code=f.restriction_code,
                restriction_name_tr=f.restriction_name_tr,
                kind=f.kind,  # type: ignore[arg-type]
                status=f.status,  # type: ignore[arg-type]
                evidence=[
                    FindingEvidenceOut(
                        matched_text=ev.matched_text,
                        source_label_tr=ev.source_label_tr,
                        rule_label_tr=ev.rule_label_tr,
                        ingredient_key=ev.ingredient_key,
                        match_method=ev.match_method,
                    )
                    for ev in f.evidence
                ],
            )
            for f in evaluation.findings
        ],
        unknown_ingredients=evaluation.unknown_ingredients,
        has_cross_contamination_info=evaluation.has_cross_contamination_info,
        trace_notice_tr=evaluation.trace_notice_tr,
        data_quality=product.data_quality,
        source=product.source,
        scores=product.scores,
        comparison_basis=basis,
        nutrition=primary_nutrition,
        pack_label_tr=pack_label,
        pack_nutrition=pack_nutrition,
        additive_count=profile.additive_count,
        ingredients_count=len(evaluation.ingredients),
    )
    return summary, q_val, q_unit


def compare_two_products(
    *,
    product_a: ProductResponse,
    product_b: ProductResponse,
    restrictions: list[UserRestrictionInput],
    dictionary: IngredientDictionary,
) -> CompareResponse:
    """İki ürünü kısıtlama, birim-güvenli besin ve simetrik içerik farkıyla kıyaslar."""
    summary_a, q_val_a, q_unit_a = _summarize_product(
        product=product_a,
        restrictions=restrictions,
        dictionary=dictionary,
    )
    summary_b, q_val_b, q_unit_b = _summarize_product(
        product=product_b,
        restrictions=restrictions,
        dictionary=dictionary,
    )

    nut_a = summary_a.nutrition
    nut_b = summary_b.nutrition
    basis_a = summary_a.comparison_basis
    basis_b = summary_b.comparison_basis

    units_compatible = False
    shared_basis: NutritionBasis | None = None
    nutrition_diff_b_minus_a = None
    nutrition_diff_a_minus_b = None
    pack_diff_b_minus_a = None

    if (
        nut_a is not None
        and nut_b is not None
        and basis_a in ("per_100g", "per_100ml")
        and basis_a == basis_b
    ):
        units_compatible = True
        shared_basis = basis_a
        nutrition_diff_b_minus_a = _compute_nutrition_diff(nut_a, nut_b)
        nutrition_diff_a_minus_b = _compute_nutrition_diff(nut_b, nut_a)
        unit_note = (
            f"Her iki ürün de {_basis_label_tr(shared_basis)} temelinde "
            "karşılaştırıldı."
        )

        # Paket boyu neredeyse aynıysa (%5 tolerans) 1 paket farkı da hesaplanır
        can_diff_pack = (
            summary_a.pack_nutrition is not None
            and summary_b.pack_nutrition is not None
            and q_val_a is not None
            and q_val_b is not None
            and q_unit_a == q_unit_b
            and abs(q_val_b - q_val_a) / max(q_val_a, 1.0) <= 0.05
        )
        if can_diff_pack:
            pack_diff_b_minus_a = _compute_nutrition_diff(
                summary_a.pack_nutrition,
                summary_b.pack_nutrition,
                allow_per_serving=True,
            )
    elif nut_a is not None and nut_b is not None and basis_a != basis_b:
        unit_note = (
            f"Ölçü birimleri farklı ({_basis_label_tr(basis_a)} vs "
            f"{_basis_label_tr(basis_b)}) olduğu için sayısal besin farkı "
            "hesaplanmadı; her ürünün kendi değerleri ile içerik ve kısıtlama "
            "farkları gösteriliyor."
        )
    else:
        unit_note = (
            "En az bir üründe 100 g / 100 ml besin verisi bulunmadığı için "
            "sayısal besin farkı yerine kısıtlama, içerik ve katkı maddesi "
            "farkları karşılaştırıldı."
        )

    ingredient_diff_b_vs_a = compute_ingredient_diff(
        target_text=product_a.ingredients_text,
        candidate_text=product_b.ingredients_text,
        dictionary=dictionary,
        nutrition_diff=nutrition_diff_b_minus_a,
    )
    ingredient_diff_a_vs_b = compute_ingredient_diff(
        target_text=product_b.ingredients_text,
        candidate_text=product_a.ingredients_text,
        dictionary=dictionary,
        nutrition_diff=nutrition_diff_a_minus_b,
    )

    return CompareResponse(
        product_a=summary_a,
        product_b=summary_b,
        units_compatible=units_compatible,
        comparison_basis=shared_basis,
        unit_compatibility_note_tr=unit_note,
        nutrition_diff_b_minus_a=nutrition_diff_b_minus_a,
        pack_nutrition_diff_b_minus_a=pack_diff_b_minus_a,
        ingredient_diff_b_vs_a=ingredient_diff_b_vs_a,
        ingredient_diff_a_vs_b=ingredient_diff_a_vs_b,
        disclaimer_tr=COMPARISON_DISCLAIMER_TR,
    )
