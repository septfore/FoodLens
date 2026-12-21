"""Markalar arası deterministik içerik ve katkı maddesi (E-kod) farkı hesaplayıcısı.

Yapay zekâya serbest yorum yaptırmadan, yalnızca doğrulanmış içerik sözlüğümüz
(`database/seed/ingredients.csv`) üzerinden iki ürün arasındaki ölçülebilir
farkları çıkarır:
- Aday markada OLMAYANLAR ("Palm yağı yok", "Karragenan (E407) yok", "İlave şeker yok")
- Aday markada EKSTRA olanlar ("Hurma ezmesi", "Ayçiçek lesitini") — şeffaflık için
- Katkı maddesi (E-kod) sayısı karşılaştırması
- Sayısal besin farklarıyla birleştirilmiş özet fark rozetleri (`highlights_tr`)
"""

from __future__ import annotations

from dataclasses import dataclass

from app.schemas.alternative import IngredientDiffOut, NutritionDiffOut
from app.services.dictionary_loader import IngredientDictionary
from app.services.text_normalizer import (
    extract_e_numbers,
    split_ingredients_and_traces,
)

# Öncelik sırasıyla "Adayda yok" olarak öne çıkarılacak içerik/katkı kuralları:
# (hedefte_olması_gereken_anahtarlar, adayda_hiçbiri_olmamalı_anahtarlar, türkçe_etiket)
_ABSENCE_RULES: tuple[tuple[frozenset[str], frozenset[str], str], ...] = (
    (
        frozenset({"palm_oil"}),
        frozenset({"palm_oil", "vegetable_oil_unspecified"}),
        "Palm yağı yok",
    ),
    (
        frozenset({"glucose_fructose_syrup"}),
        frozenset({"glucose_fructose_syrup"}),
        "Glikoz-fruktoz şurubu yok",
    ),
    (
        frozenset({"sugar"}),
        frozenset({"sugar", "glucose_fructose_syrup"}),
        "İlave şeker yok",
    ),
    (
        frozenset({"aspartame", "acesulfame_k", "sucralose"}),
        frozenset({"aspartame", "acesulfame_k", "sucralose"}),
        "Yapay tatlandırıcı yok",
    ),
    (
        frozenset({"carrageenan"}),
        frozenset({"carrageenan"}),
        "Karragenan (E407) yok",
    ),
    (
        frozenset({"pgpr"}),
        frozenset({"pgpr"}),
        "PGPR (E476) yok",
    ),
    (
        frozenset({"mono_diglycerides"}),
        frozenset({"mono_diglycerides"}),
        "Emülgatör (E471) yok",
    ),
    (
        frozenset({"soy_lecithin"}),
        frozenset({"soy_lecithin", "soy"}),
        "Soya lesitini yok",
    ),
    (
        frozenset({"potassium_sorbate", "sodium_benzoate", "sulphites"}),
        frozenset({"potassium_sorbate", "sodium_benzoate", "sulphites"}),
        "Koruyucu katkı yok",
    ),
    (
        frozenset({"carmine", "caramel_color"}),
        frozenset({"carmine", "caramel_color"}),
        "Renklendirici yok",
    ),
    (
        frozenset({"natural_flavoring"}),
        frozenset({"natural_flavoring"}),
        "Aroma verici yok",
    ),
    (
        frozenset(
            {
                "milk",
                "milk_powder",
                "whey_powder",
                "casein",
                "butter",
                "cream",
                "yogurt",
                "cheese",
                "lactose",
                "lactose_free_milk",
            }
        ),
        frozenset(
            {
                "milk",
                "milk_powder",
                "whey_powder",
                "casein",
                "butter",
                "cream",
                "yogurt",
                "cheese",
                "lactose",
                "lactose_free_milk",
            }
        ),
        "Süt ürünü yok",
    ),
    (
        frozenset({"milk", "milk_powder", "whey_powder", "cream", "yogurt", "lactose"}),
        frozenset({"milk", "milk_powder", "whey_powder", "cream", "yogurt", "lactose"}),
        "Laktoz yok",
    ),
    (
        frozenset(
            {
                "wheat_flour",
                "wheat",
                "wheat_starch",
                "semolina",
                "bulgur",
                "couscous",
                "barley",
                "barley_malt",
                "rye",
                "spelt",
                "gluten",
                "oats",
            }
        ),
        frozenset(
            {
                "wheat_flour",
                "wheat",
                "wheat_starch",
                "semolina",
                "bulgur",
                "couscous",
                "barley",
                "barley_malt",
                "rye",
                "spelt",
                "gluten",
                "oats",
            }
        ),
        "Glüten kaynağı yok",
    ),
)

# Temel çözücü/mineral bileşenler "ekstra içerir" listesinde gürültü yaratmasın.
_TRIVIAL_EXTRA_KEYS = frozenset({"water", "salt"})


@dataclass(frozen=True)
class IngredientProfile:
    canonical_keys: frozenset[str]
    e_numbers: frozenset[str]

    @property
    def additive_count(self) -> int:
        return len(self.e_numbers)


def extract_ingredient_profile(
    ingredients_text: str | None,
    dictionary: IngredientDictionary,
) -> IngredientProfile:
    """Etiket ana metninden kanonik içerik ve E-kod kümelerini çıkarır."""
    if not ingredients_text or not ingredients_text.strip():
        return IngredientProfile(canonical_keys=frozenset(), e_numbers=frozenset())

    main_text, _ = split_ingredients_and_traces(ingredients_text)
    spans = dictionary.match_spans(main_text)
    keys = {m.canonical_key for m in spans}

    e_codes: set[str] = set(extract_e_numbers(main_text))
    for key in keys:
        entry = dictionary.ingredients.get(key)
        if entry and entry.e_number:
            e_codes.add(entry.e_number.upper())

    return IngredientProfile(
        canonical_keys=frozenset(keys),
        e_numbers=frozenset(e_codes),
    )


def compute_ingredient_diff(
    *,
    target_text: str | None,
    candidate_text: str | None,
    dictionary: IngredientDictionary,
    nutrition_diff: NutritionDiffOut | None = None,
) -> IngredientDiffOut | None:
    """Hedef ve aday markanın içerik/katkı farklarını deterministik hesaplar."""
    if not candidate_text or not candidate_text.strip():
        return None

    cand_profile = extract_ingredient_profile(candidate_text, dictionary)
    if not target_text or not target_text.strip():
        return IngredientDiffOut(
            absent_in_candidate_tr=[],
            extra_in_candidate_tr=[],
            additive_count_target=0,
            additive_count_candidate=cand_profile.additive_count,
            highlights_tr=_build_highlights(
                nutrition_diff=nutrition_diff,
                absent_labels=[],
                target_additives=0,
                cand_additives=cand_profile.additive_count,
            ),
        )

    target_profile = extract_ingredient_profile(target_text, dictionary)

    absent_labels: list[str] = []
    for target_set, forbidden_in_cand, label in _ABSENCE_RULES:
        if (target_profile.canonical_keys & target_set) and not (
            cand_profile.canonical_keys & forbidden_in_cand
        ):
            # "Süt ürünü yok" zaten eklendiyse ayrıca "Laktoz yok" tekrar etme
            if label == "Laktoz yok" and "Süt ürünü yok" in absent_labels:
                continue
            absent_labels.append(label)

    # Katkı maddesi (E-kod) sayısı farkı
    t_add = target_profile.additive_count
    c_add = cand_profile.additive_count
    if t_add > 0 and c_add == 0:
        absent_labels.append("Katkı maddesi (E-kod) yok")
    elif t_add - c_add >= 1:
        absent_labels.append(f"{t_add - c_add} katkı maddesi daha az")

    # Adayda fazladan bulunan dikkate değer bileşenler (şeffaf denge için)
    extra_keys = sorted(
        (cand_profile.canonical_keys - target_profile.canonical_keys)
        - _TRIVIAL_EXTRA_KEYS
    )
    extra_labels: list[str] = []
    for key in extra_keys:
        entry = dictionary.ingredients.get(key)
        if not entry:
            continue
        label = f"{entry.name_tr} ({entry.e_number})" if entry.e_number else entry.name_tr
        extra_labels.append(label)
        if len(extra_labels) >= 5:
            break

    highlights = _build_highlights(
        nutrition_diff=nutrition_diff,
        absent_labels=absent_labels,
        target_additives=t_add,
        cand_additives=c_add,
    )

    return IngredientDiffOut(
        absent_in_candidate_tr=absent_labels,
        extra_in_candidate_tr=extra_labels,
        additive_count_target=t_add,
        additive_count_candidate=c_add,
        highlights_tr=highlights,
    )


def _fmt_abs(val: float) -> str:
    av = abs(val)
    if av == int(av):
        return str(int(av))
    return f"{av:.1f}"


def _build_highlights(
    *,
    nutrition_diff: NutritionDiffOut | None,
    absent_labels: list[str],
    target_additives: int,
    cand_additives: int,
) -> list[str]:
    """Kart üstünde en fazla 4 ölçülebilir özet fark etiketi üretir."""
    highlights: list[str] = []

    if nutrition_diff is not None:
        if nutrition_diff.fat_g is not None and nutrition_diff.fat_g <= -0.3:
            highlights.append(f"Yağ {_fmt_abs(nutrition_diff.fat_g)} g daha az")
        if nutrition_diff.sugars_g is not None and nutrition_diff.sugars_g <= -1.0:
            highlights.append(f"Şeker {_fmt_abs(nutrition_diff.sugars_g)} g daha az")
        if nutrition_diff.salt_g is not None and nutrition_diff.salt_g <= -0.1:
            highlights.append(f"Tuz {_fmt_abs(nutrition_diff.salt_g)} g daha az")
        if nutrition_diff.protein_g is not None and nutrition_diff.protein_g >= 0.3:
            highlights.append(f"Protein +{_fmt_abs(nutrition_diff.protein_g)} g")

    for label in absent_labels:
        if label not in highlights:
            highlights.append(label)
        if len(highlights) >= 4:
            break

    if not highlights and target_additives == 0 and cand_additives == 0:
        if nutrition_diff and nutrition_diff.energy_kcal is not None and nutrition_diff.energy_kcal <= -5:
            highlights.append(f"Enerji {_fmt_abs(nutrition_diff.energy_kcal)} kcal daha az")

    return highlights[:4]
