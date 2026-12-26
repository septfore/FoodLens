"""Doğrulanmış içerik, eşanlamlı ve kural CSV tohum sözlüğünü yükler.

`database/seed/` klasöründeki CSV dosyalarını okuyarak bellek içi hızlı ve
deterministik bir arama indeksi oluşturur.

En uzun eşleşme önce (longest-match-first) ilkesi:
"hindistan cevizi sütü" veya "laktozsuz süt" gibi uzun ifadeler, içlerindeki
"süt" kelimesinden önce eşleşir ve karakter aralığını maskeleyerek yanlış
alerjen/intolerans uyarısını önler.
"""

from __future__ import annotations

import csv
from dataclasses import dataclass
from functools import lru_cache
import os
from pathlib import Path
import re

from app.services.text_normalizer import extract_e_numbers, normalize_for_match

RULES_VERSION = "2026.12.2"

# Sülfit E-kod aralığı (TGK Ek-1): E220–E228 tümü kükürt dioksit/sülfit grubundadır.
_SULPHITE_E_NUMBERS = {f"E{n}" for n in range(220, 229)}


@dataclass(frozen=True)
class IngredientEntry:
    canonical_key: str
    name_tr: str
    e_number: str | None
    function_category: str
    explanation_tr: str
    source_ref: str
    reviewed: bool


@dataclass(frozen=True)
class RuleEntry:
    canonical_key: str
    restriction_code: str
    relation: str  # "contains" | "possible"
    note_tr: str
    source_ref: str


@dataclass(frozen=True)
class MatchedSpan:
    canonical_key: str
    alias_matched: str
    start: int
    end: int
    match_method: str  # "alias" | "e_number"


class IngredientDictionary:
    """Deterministik en uzun eşleşme ve kural sorgulama motoru için sözlük."""

    def __init__(
        self,
        *,
        ingredients: dict[str, IngredientEntry],
        aliases: list[tuple[str, str]],
        rules: list[RuleEntry],
    ) -> None:
        self.ingredients = ingredients
        self.rules_by_ingredient: dict[str, list[RuleEntry]] = {}
        for rule in rules:
            self.rules_by_ingredient.setdefault(rule.canonical_key, []).append(rule)

        # E-kodları indeksi (belirsiz olanlarda spesifik lesitin/sülfit korunur)
        self.by_e_number: dict[str, str] = {}
        for key, entry in ingredients.items():
            if entry.e_number:
                code = entry.e_number.upper()
                # E322 için yalnızca kaynak belirtilmemişse lecithin_unspecified eşleşsin
                if code == "E322" and key != "lecithin_unspecified":
                    continue
                self.by_e_number[code] = key
        for code in _SULPHITE_E_NUMBERS:
            self.by_e_number.setdefault(code, "sulphites")

        # Eşanlamlıları normalize et, tekilleştir ve uzunluktan kısaya sırala!
        deduped: dict[str, str] = {}
        for raw_alias, canonical_key in aliases:
            if canonical_key not in ingredients:
                continue
            norm = normalize_for_match(raw_alias)
            if norm and norm not in deduped:
                deduped[norm] = canonical_key

        # Her kanonik içeriğin kendi Türkçe adını da eşanlamlı olarak ekle
        for key, entry in ingredients.items():
            norm_name = normalize_for_match(entry.name_tr)
            if norm_name and norm_name not in deduped:
                deduped[norm_name] = key

        sorted_items = sorted(
            deduped.items(),
            key=lambda pair: (-len(pair[0]), pair[0]),
        )
        self._compiled_aliases: list[tuple[str, str, re.Pattern[str]]] = [
            (
                alias,
                canonical_key,
                re.compile(rf"(?<![a-z0-9]){re.escape(alias)}(?![a-z0-9])"),
            )
            for alias, canonical_key in sorted_items
        ]

    def match_spans(self, raw_text: str) -> list[MatchedSpan]:
        """Metindeki içerikleri en uzun eşleşme önce kuralıyla bulur."""
        normalized = normalize_for_match(raw_text)
        if not normalized:
            return []

        occupied = [False] * len(normalized)
        matches: list[MatchedSpan] = []

        for alias, canonical_key, pattern in self._compiled_aliases:
            for found in pattern.finditer(normalized):
                start, end = found.start(), found.end()
                if any(occupied[start:end]):
                    continue
                for idx in range(start, end):
                    occupied[idx] = True
                matches.append(
                    MatchedSpan(
                        canonical_key=canonical_key,
                        alias_matched=alias,
                        start=start,
                        end=end,
                        match_method="alias",
                    )
                )

        # E-kodları taraması (ör. E322, E471, E220).
        # Eğer spesifik bir lesitin (soya/ayçiçek lesitini) zaten eşleştiyse
        # belirsiz E322'yi tekrar ekleme.
        matched_keys = {m.canonical_key for m in matches}
        for e_code in extract_e_numbers(raw_text):
            canonical_key = self.by_e_number.get(e_code)
            if not canonical_key:
                continue
            if canonical_key == "lecithin_unspecified" and (
                "soy_lecithin" in matched_keys or "sunflower_lecithin" in matched_keys
            ):
                continue
            if canonical_key in matched_keys:
                continue
            matched_keys.add(canonical_key)
            matches.append(
                MatchedSpan(
                    canonical_key=canonical_key,
                    alias_matched=e_code,
                    start=-1,
                    end=-1,
                    match_method="e_number",
                )
            )

        matches.sort(key=lambda m: (m.start < 0, m.start))
        return matches

    def rules_for(self, canonical_key: str) -> list[RuleEntry]:
        return self.rules_by_ingredient.get(canonical_key, [])


def _default_seed_dir() -> Path:
    env_seed = os.getenv("SEED_DIR", "").strip()
    if env_seed:
        return Path(env_seed)
    # backend/app/services/dictionary_loader.py → repo kökü → database/seed
    return Path(__file__).resolve().parents[3] / "database" / "seed"


def load_dictionary(seed_dir: Path | None = None) -> IngredientDictionary:
    """`database/seed/` CSV dosyalarından doğrulanan sözlüğü yükler."""
    base_dir = seed_dir or _default_seed_dir()

    ingredients: dict[str, IngredientEntry] = {}
    with (base_dir / "ingredients.csv").open("r", encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            key = row["canonical_key"].strip()
            if not key:
                continue
            ingredients[key] = IngredientEntry(
                canonical_key=key,
                name_tr=row["name_tr"].strip(),
                e_number=row["e_number"].strip() or None,
                function_category=row["function_category"].strip(),
                explanation_tr=row["explanation_tr"].strip(),
                source_ref=row["source_ref"].strip(),
                reviewed=row["reviewed"].strip().lower() == "true",
            )

    aliases: list[tuple[str, str]] = []
    with (base_dir / "ingredient_aliases.csv").open(
        "r", encoding="utf-8", newline=""
    ) as f:
        for row in csv.DictReader(f):
            key = row["canonical_key"].strip()
            alias = row["alias"].strip()
            if key and alias:
                aliases.append((alias, key))

    rules: list[RuleEntry] = []
    with (base_dir / "ingredient_rules.csv").open(
        "r", encoding="utf-8", newline=""
    ) as f:
        for row in csv.DictReader(f):
            key = row["canonical_key"].strip()
            code = row["restriction_code"].strip()
            relation = row["relation"].strip()
            if key and code and relation in ("contains", "possible"):
                rules.append(
                    RuleEntry(
                        canonical_key=key,
                        restriction_code=code,
                        relation=relation,
                        note_tr=row["note_tr"].strip(),
                        source_ref=row["source_ref"].strip(),
                    )
                )

    return IngredientDictionary(
        ingredients=ingredients,
        aliases=aliases,
        rules=rules,
    )


@lru_cache(maxsize=1)
def get_ingredient_dictionary() -> IngredientDictionary:
    return load_dictionary()
