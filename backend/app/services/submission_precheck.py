"""Moderasyon kuyruğuna gelen eksik ürün önerileri için ön-kontrol motoru.

İki katmanlı çalışır:
1. Deterministik denetim (her zaman çalışır):
   - Doymuş yağ ≤ toplam yağ, şeker ≤ karbonhidrat, toplam makro ≤ 105 g
   - Atwater kalori tutarlılığı (`9*yağ + 4*karb + 4*protein`)
   - Marka grubu birim uyumu (ör. süt grubunda `ml` beklenir)
   - Doğrulanmış sözlükle tanınmayan içerik, E-kod sayısı ve majör alerjen önizlemesi
   - Aynı barkodun canlı katalogda zaten bulunup bulunmadığı
2. İsteğe bağlı Gemini ön-kontrolü:
   - Yapılandırılmışsa ve erişilebilirse spam/kategori-içerik uyumu özeti ekler;
     kapalıysa veya hata verirse gönderimi ASLA engellemez.
"""

from __future__ import annotations

from app.schemas.alternative import ProductContributionRequest
from app.schemas.restriction import UserRestrictionInput
from app.schemas.submission import SubmissionPrecheckOut
from app.services.dictionary_loader import IngredientDictionary
from app.services.gemini_client import GeminiClient
from app.services.ingredient_diff import extract_ingredient_profile
from app.services.product_store import ProductCatalogStore
from app.services.rule_engine import evaluate_product_ingredients

_PREVIEW_RESTRICTION_CODES: tuple[str, ...] = (
    "gluten",
    "milk",
    "lactose",
    "egg",
    "nuts",
    "peanut",
    "soy",
    "sesame",
    "fish",
    "crustaceans",
    "molluscs",
    "celery",
    "mustard",
    "lupin",
    "sulphites",
    "palm_oil",
)


async def run_submission_precheck(
    *,
    cleaned_barcode: str,
    body: ProductContributionRequest,
    dictionary: IngredientDictionary,
    product_store: ProductCatalogStore,
    gemini_client: GeminiClient | None = None,
) -> SubmissionPrecheckOut:
    """Gönderilen ürün önerisi için deterministik + isteğe bağlı AI ön-kontrol raporu üretir."""
    warnings: list[str] = []
    macro_consistent = True

    # 1. Sayısal makro ve kalori tutarlılığı
    if (
        body.fat_g is not None
        and body.saturated_fat_g is not None
        and body.saturated_fat_g > body.fat_g + 0.05
    ):
        macro_consistent = False
        warnings.append(
            f"Doymuş yağ ({body.saturated_fat_g:g} g), toplam yağdan ({body.fat_g:g} g) büyük görünüyor."
        )

    if (
        body.carbohydrates_g is not None
        and body.sugars_g is not None
        and body.sugars_g > body.carbohydrates_g + 0.05
    ):
        macro_consistent = False
        warnings.append(
            f"Şeker ({body.sugars_g:g} g), toplam karbonhidrattan ({body.carbohydrates_g:g} g) büyük görünüyor."
        )

    macro_sum = (
        (body.fat_g or 0.0)
        + (body.carbohydrates_g or 0.0)
        + (body.protein_g or 0.0)
        + (body.salt_g or 0.0)
    )
    if macro_sum > 105.0:
        macro_consistent = False
        warnings.append(
            f"100 {body.quantity_unit} içindeki toplam yağ+karbonhidrat+protein+tuz "
            f"({macro_sum:.1f} g) 100 g sınırını aşıyor."
        )

    if (
        body.energy_kcal is not None
        and body.fat_g is not None
        and body.carbohydrates_g is not None
        and body.protein_g is not None
    ):
        expected_kcal = (
            9.0 * body.fat_g
            + 4.0 * body.carbohydrates_g
            + 4.0 * body.protein_g
        )
        tolerance = max(70.0, expected_kcal * 0.35)
        if abs(body.energy_kcal - expected_kcal) > tolerance:
            macro_consistent = False
            warnings.append(
                f"Enerji tutarsız görünüyor: girilen {body.energy_kcal:g} kcal, "
                f"makrolardan beklenen yaklaşık {expected_kcal:.0f} kcal."
            )

    # 2. Marka grubu birim uyumu kontrolü
    if body.product_group_key:
        group = await product_store.get_product_group(body.product_group_key)
        if group is not None and group.expected_unit != body.quantity_unit:
            warnings.append(
                f"Seçilen '{group.name_tr}' grubu '{group.expected_unit}' birimi bekliyor; "
                f"gönderilen birim '{body.quantity_unit}'."
            )

    # 3. Sözlük kapsam ve majör alerjen önizlemesi
    preview_restrictions = [
        UserRestrictionInput(
            restriction_code=code,
            kind="allergy",
            warn_traces=True,
        )
        for code in _PREVIEW_RESTRICTION_CODES
    ]
    eval_res = evaluate_product_ingredients(
        ingredients_text=body.ingredients_text,
        restrictions=preview_restrictions,
        dictionary=dictionary,
    )
    detected_allergens = [
        f"{f.restriction_name_tr} ({'iz' if f.status == 'TRACE_WARNING' else 'içerir'})"
        for f in eval_res.findings
        if f.status in ("CONFLICT", "TRACE_WARNING")
    ]
    profile = extract_ingredient_profile(body.ingredients_text, dictionary)

    # 4. Canlı katalogda aynı barkod zaten var mı?
    existing = await product_store.get_by_barcode(cleaned_barcode)
    existing_in_catalog = existing is not None
    existing_source = existing.source.type if existing is not None else None
    if existing_in_catalog:
        warnings.append(
            f"Bu barkod canlı katalogda zaten mevcut (kaynak: {existing_source}); "
            "onaylanırsa mevcut kayıt güncellenecektir."
        )

    # 5. İsteğe bağlı Gemini moderasyon ön-kontrolü (kişisel veri içermez)
    ai_status = "skipped"
    ai_summary_tr: str | None = None
    ai_flags: list[str] = []
    if gemini_client is not None and gemini_client.is_configured:
        ai_status, ai_summary_tr, ai_flags = await gemini_client.precheck_submission(
            name=body.name.strip(),
            brand=body.brand.strip() if body.brand else None,
            category_tag=body.category_tag,
            ingredients_text=body.ingredients_text.strip(),
            nutrition_summary={
                "energy_kcal": body.energy_kcal,
                "fat_g": body.fat_g,
                "saturated_fat_g": body.saturated_fat_g,
                "carbohydrates_g": body.carbohydrates_g,
                "sugars_g": body.sugars_g,
                "fiber_g": body.fiber_g,
                "protein_g": body.protein_g,
                "salt_g": body.salt_g,
            },
        )

    needs_attention = bool(
        warnings or eval_res.unknown_ingredients or ai_flags or not macro_consistent
    )
    return SubmissionPrecheckOut(
        recommendation="needs_attention" if needs_attention else "ready_for_review",
        is_macro_consistent=macro_consistent,
        warnings_tr=warnings,
        unknown_ingredients=eval_res.unknown_ingredients,
        detected_allergens=detected_allergens,
        additive_count=profile.additive_count,
        existing_in_catalog=existing_in_catalog,
        existing_source=existing_source,
        ai_status=ai_status,  # type: ignore[arg-type]
        ai_summary_tr=ai_summary_tr,
        ai_flags=ai_flags,
    )
