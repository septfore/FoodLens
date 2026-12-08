"""Gemini çıktı doğrulayıcısı (dayanak/grounding + sözlük) ve monoton birleştirici.

Temel güvenlik garantileri:
1. Dayanak (grounding) kontrolü: `source_text`, `trace_statements` ve
   `unreadable_segments` girdide gerçekten geçmiyorsa uydurma sayılır ve atılır.
2. Sözlük denetimi: Yalnızca kendi doğrulanmış sözlüğümüzde (`dictionary.ingredients`)
   bulunan `canonical_key` değerleri kabul edilir; açıklamalar her zaman sözlükten
   gelir (Gemini serbest metin yazamaz).
3. Monotonluk ("AI riski artırabilir, azaltamaz"):
   - Deterministik motorun bulduğu hiçbir uyarı/çelişki kaldırılamaz.
   - AI yeni bir alerjen, iz beyanı veya okunamayan parça bulursa riski artırır.
   - AI tek başına `UNCERTAIN` bir sonucu `NO_CONFLICT_FOUND` seviyesine indiremez.
"""

from __future__ import annotations

from dataclasses import dataclass, field
import re

from app.schemas.gemini import GeminiParseOutput
from app.schemas.restriction import UserRestrictionInput
from app.services.dictionary_loader import IngredientDictionary
from app.services.rule_engine import (
    RESTRICTION_NAMES_TR,
    STATUS_LABELS_TR,
    EngineEvaluation,
    EvidenceRecord,
    FindingRecord,
    ParsedIngredientRecord,
    _match_custom_term,
    _worse_status,
)
from app.services.text_normalizer import (
    extract_e_numbers,
    is_trace_sentence,
    normalize_for_match,
)


@dataclass(frozen=True)
class ValidatedAiIngredient:
    source_text: str
    canonical_key: str | None
    normalized_name_tr: str
    e_number: str | None = None


@dataclass(frozen=True)
class ValidatedAiParse:
    accepted_ingredients: list[ValidatedAiIngredient] = field(default_factory=list)
    accepted_trace_statements: list[str] = field(default_factory=list)
    accepted_unreadable_segments: list[str] = field(default_factory=list)
    rejected_ungrounded_count: int = 0
    rejected_unknown_key_count: int = 0

    @property
    def has_any_useful_signal(self) -> bool:
        return bool(
            any(item.canonical_key is not None for item in self.accepted_ingredients)
            or self.accepted_trace_statements
            or self.accepted_unreadable_segments
        )


def is_grounded_in_text(fragment: str, original_input: str) -> bool:
    """Parçanın normalize edilmiş hâlinin orijinal etiket metninde geçtiğini doğrular."""
    norm_fragment = normalize_for_match(fragment)
    norm_input = normalize_for_match(original_input)
    if len(norm_fragment) < 2 or not norm_input:
        return False
    pattern = re.compile(rf"(?<![a-z0-9]){re.escape(norm_fragment)}(?![a-z0-9])")
    return pattern.search(norm_input) is not None


def validate_gemini_output(
    *,
    ai_output: GeminiParseOutput,
    original_input: str,
    dictionary: IngredientDictionary,
) -> ValidatedAiParse:
    """Gemini JSON çıktısını dayanak ve kanonik sözlük kurallarına göre süzer."""
    accepted_ingredients: list[ValidatedAiIngredient] = []
    accepted_traces: list[str] = []
    accepted_unreadable: list[str] = []
    rejected_ungrounded = 0
    rejected_unknown_keys = 0

    for item in ai_output.ingredients:
        if not is_grounded_in_text(item.source_text, original_input):
            rejected_ungrounded += 1
            continue

        resolved_key: str | None = None
        raw_key = (item.canonical_key or "").strip().lower()
        if raw_key:
            if raw_key in dictionary.ingredients:
                resolved_key = raw_key
            else:
                rejected_unknown_keys += 1

        # E-kodu gerçekten source_text içinde geçiyorsa sözlükten eşleştir
        resolved_e_number: str | None = None
        if item.e_number:
            source_e_codes = set(extract_e_numbers(item.source_text))
            for code in extract_e_numbers(item.e_number):
                if code in source_e_codes:
                    resolved_e_number = code
                    if resolved_key is None and code in dictionary.by_e_number:
                        resolved_key = dictionary.by_e_number[code]
                    break

        # Eğer Gemini canonical_key'i boş bıraktıysa ama normalized_name_tr
        # sözlüğümüzde kesin tekil bir eşanlamlıya denk geliyorsa eşleştir.
        if resolved_key is None and item.normalized_name_tr.strip():
            name_matches = dictionary.match_spans(item.normalized_name_tr)
            if len(name_matches) == 1:
                norm_name = normalize_for_match(item.normalized_name_tr)
                if name_matches[0].alias_matched == norm_name:
                    resolved_key = name_matches[0].canonical_key

        accepted_ingredients.append(
            ValidatedAiIngredient(
                source_text=item.source_text.strip(),
                canonical_key=resolved_key,
                normalized_name_tr=item.normalized_name_tr.strip(),
                e_number=resolved_e_number,
            )
        )

    for stmt in ai_output.trace_statements:
        cleaned_stmt = stmt.strip()
        if not cleaned_stmt:
            continue
        if not is_grounded_in_text(cleaned_stmt, original_input):
            rejected_ungrounded += 1
            continue
        if is_trace_sentence(cleaned_stmt) and cleaned_stmt not in accepted_traces:
            accepted_traces.append(cleaned_stmt)

    for frag in ai_output.unreadable_segments:
        cleaned_frag = frag.strip()
        if not cleaned_frag:
            continue
        if not is_grounded_in_text(cleaned_frag, original_input):
            rejected_ungrounded += 1
            continue
        if cleaned_frag not in accepted_unreadable:
            accepted_unreadable.append(cleaned_frag)

    return ValidatedAiParse(
        accepted_ingredients=accepted_ingredients,
        accepted_trace_statements=accepted_traces,
        accepted_unreadable_segments=accepted_unreadable,
        rejected_ungrounded_count=rejected_ungrounded,
        rejected_unknown_key_count=rejected_unknown_keys,
    )


def merge_ai_into_evaluation(
    *,
    deterministic: EngineEvaluation,
    validated_ai: ValidatedAiParse,
    restrictions: list[UserRestrictionInput],
    dictionary: IngredientDictionary,
    source_label_tr: str = "Etiket metni (Yapay zekâ destekli)",
) -> EngineEvaluation:
    """Doğrulanmış AI sinyallerini deterministik değerlendirmeye monoton biçimde ekler."""
    # 1. Mevcut deterministik bulguları kısıtlama anahtarına göre kopyala
    findings_by_key: dict[tuple[str | None, str], dict[str, object]] = {}
    ordered_keys: list[tuple[str | None, str]] = []

    for f in deterministic.findings:
        key = (f.restriction_code, f.restriction_name_tr.lower())
        ordered_keys.append(key)
        findings_by_key[key] = {
            "restriction_code": f.restriction_code,
            "restriction_name_tr": f.restriction_name_tr,
            "kind": f.kind,
            "status": f.status,
            "evidence": list(f.evidence),
        }

    def _upsert_finding(
        *,
        restriction_code: str | None,
        restriction_name_tr: str,
        kind: str,
        status: str,
        evidence: EvidenceRecord,
    ) -> None:
        key = (restriction_code, restriction_name_tr.lower())
        entry = findings_by_key.get(key)
        if entry is None:
            ordered_keys.append(key)
            findings_by_key[key] = {
                "restriction_code": restriction_code,
                "restriction_name_tr": restriction_name_tr,
                "kind": kind,
                "status": status,
                "evidence": [evidence],
            }
            return

        entry["status"] = _worse_status(str(entry["status"]), status)
        ev_list = entry["evidence"]
        assert isinstance(ev_list, list)
        already_evidenced = any(
            (
                ev.ingredient_key is not None
                and ev.ingredient_key == evidence.ingredient_key
                and ev.rule_label_tr == evidence.rule_label_tr
            )
            or (
                ev.matched_text == evidence.matched_text
                and ev.match_method == evidence.match_method
            )
            for ev in ev_list
        )
        if not already_evidenced:
            ev_list.append(evidence)

    # 2. AI'ın doğrulanan kanonik içerik eşleşmelerinden yeni risk bulguları ekle
    for ai_ing in validated_ai.accepted_ingredients:
        if ai_ing.canonical_key is not None:
            rules = dictionary.rules_for(ai_ing.canonical_key)
            for restriction in restrictions:
                if not restriction.restriction_code:
                    continue
                code = restriction.restriction_code
                r_name = RESTRICTION_NAMES_TR.get(code, code)
                for rule in rules:
                    if rule.restriction_code != code:
                        continue
                    rel_status = (
                        "CONFLICT" if rule.relation == "contains" else "UNCERTAIN"
                    )
                    rule_label = (
                        f"Kesin içerir ({rule.note_tr})"
                        if rule.relation == "contains"
                        else f"Kaynağa bağlı belirsizlik ({rule.note_tr})"
                    )
                    _upsert_finding(
                        restriction_code=code,
                        restriction_name_tr=r_name,
                        kind=restriction.kind,
                        status=rel_status,
                        evidence=EvidenceRecord(
                            matched_text=ai_ing.source_text,
                            source_label_tr=source_label_tr,
                            rule_label_tr=rule_label,
                            ingredient_key=ai_ing.canonical_key,
                            match_method="ai",
                        ),
                    )

        # Özel terim kısıtlamalarını AI'ın normalize ettiği Türkçe adla da kontrol et
        for restriction in restrictions:
            if not restriction.custom_term:
                continue
            if _match_custom_term(ai_ing.normalized_name_tr, restriction.custom_term):
                _upsert_finding(
                    restriction_code=None,
                    restriction_name_tr=restriction.custom_term,
                    kind=restriction.kind,
                    status="CONFLICT",
                    evidence=EvidenceRecord(
                        matched_text=ai_ing.source_text,
                        source_label_tr=source_label_tr,
                        rule_label_tr="Özel kısıtlama eşleşmesi (yapay zekâ destekli)",
                        match_method="ai",
                    ),
                )

    # 3. AI'ın dayanaklı çapraz bulaşma cümlelerini ekle
    has_cross_info = deterministic.has_cross_contamination_info
    trace_notice_tr = deterministic.trace_notice_tr
    new_trace_notes: list[str] = []

    for trace_stmt in validated_ai.accepted_trace_statements:
        has_cross_info = True
        if trace_notice_tr is None or normalize_for_match(trace_stmt) not in normalize_for_match(trace_notice_tr):
            new_trace_notes.append(trace_stmt)

        t_matches = dictionary.match_spans(trace_stmt)
        for restriction in restrictions:
            if not restriction.warn_traces:
                continue
            if restriction.restriction_code:
                code = restriction.restriction_code
                r_name = RESTRICTION_NAMES_TR.get(code, code)
                for tm in t_matches:
                    for rule in dictionary.rules_for(tm.canonical_key):
                        if rule.restriction_code != code:
                            continue
                        _upsert_finding(
                            restriction_code=code,
                            restriction_name_tr=r_name,
                            kind=restriction.kind,
                            status="TRACE_WARNING",
                            evidence=EvidenceRecord(
                                matched_text=trace_stmt,
                                source_label_tr=source_label_tr,
                                rule_label_tr="Çapraz bulaşma / iz beyanı (yapay zekâ destekli)",
                                ingredient_key=tm.canonical_key,
                                match_method="ai",
                            ),
                        )
            elif restriction.custom_term and _match_custom_term(
                trace_stmt, restriction.custom_term
            ):
                _upsert_finding(
                    restriction_code=None,
                    restriction_name_tr=restriction.custom_term,
                    kind=restriction.kind,
                    status="TRACE_WARNING",
                    evidence=EvidenceRecord(
                        matched_text=trace_stmt,
                        source_label_tr=source_label_tr,
                        rule_label_tr="Özel kısıtlama iz beyanı (yapay zekâ destekli)",
                        match_method="ai",
                    ),
                )

    if new_trace_notes:
        ai_trace_text = f"Etiket iz beyanı: {' '.join(new_trace_notes)}"
        trace_notice_tr = (
            f"{trace_notice_tr} · {ai_trace_text}"
            if trace_notice_tr
            else ai_trace_text
        )

    # 4. Deterministikte tanınmayan içerikleri AI'ın doğrulanmış sözlük
    #    eşleşmesiyle zenginleştir (açıklamalar yine yalnızca sözlükten gelir).
    ai_keyed_items = [
        item for item in validated_ai.accepted_ingredients if item.canonical_key is not None
    ]
    merged_ingredients: list[ParsedIngredientRecord] = []
    remaining_unknowns: list[str] = []
    ai_resolved_unknown_count = 0

    for ing in deterministic.ingredients:
        if ing.recognized:
            merged_ingredients.append(ing)
            continue

        norm_raw = normalize_for_match(ing.raw_text)
        matched_ai_item: ValidatedAiIngredient | None = None
        if norm_raw:
            for candidate in ai_keyed_items:
                norm_src = normalize_for_match(candidate.source_text)
                if not norm_src:
                    continue
                if (
                    norm_raw == norm_src
                    or is_grounded_in_text(ing.raw_text, candidate.source_text)
                    or is_grounded_in_text(candidate.source_text, ing.raw_text)
                ):
                    matched_ai_item = candidate
                    break

        if matched_ai_item is not None and matched_ai_item.canonical_key is not None:
            dict_entry = dictionary.ingredients[matched_ai_item.canonical_key]
            ai_resolved_unknown_count += 1
            merged_ingredients.append(
                ParsedIngredientRecord(
                    raw_text=ing.raw_text,
                    canonical_key=dict_entry.canonical_key,
                    recognized=True,
                    function_category_tr=dict_entry.function_category,
                    explanation_tr=dict_entry.explanation_tr,
                    match_method="ai",
                )
            )
        else:
            merged_ingredients.append(ing)
            remaining_unknowns.append(ing.raw_text)

    # 5. Kalite notları ve MONOTON genel durum hesabı
    merged_findings = [
        FindingRecord(
            restriction_code=findings_by_key[k]["restriction_code"],  # type: ignore[arg-type]
            restriction_name_tr=str(findings_by_key[k]["restriction_name_tr"]),
            kind=str(findings_by_key[k]["kind"]),
            status=str(findings_by_key[k]["status"]),
            evidence=list(findings_by_key[k]["evidence"]),  # type: ignore[arg-type]
        )
        for k in ordered_keys
    ]
    merged_findings.sort(
        key=lambda f: -{"NO_CONFLICT_FOUND": 0, "UNCERTAIN": 1, "TRACE_WARNING": 2, "CONFLICT": 3}[f.status]
    )

    quality_issues: list[str] = [
        issue
        for issue in deterministic.quality_issues
        if not issue.endswith("içerik doğrulanmış sözlüğümüzde tanımlanamadı.")
    ]
    if remaining_unknowns:
        quality_issues.append(
            f"{len(remaining_unknowns)} içerik doğrulanmış sözlüğümüzde tanımlanamadı."
        )
    if ai_resolved_unknown_count > 0:
        quality_issues.append(
            f"{ai_resolved_unknown_count} içerik yalnızca yapay zekâ desteğiyle "
            "sözlüğe eşleştirildi; kesin sonuç için ambalajı kontrol edin."
        )
    if validated_ai.accepted_unreadable_segments:
        joined_unreadable = ", ".join(validated_ai.accepted_unreadable_segments[:5])
        quality_issues.append(
            f"Etikette okunamayan kısımlar tespit edildi: {joined_unreadable}."
        )

    # MONOTONLUK GARANTİSİ:
    # Sonuç asla deterministik durumdan daha düşük riskli olamaz!
    # Özellikle: deterministikte UNCERTAIN olan bir sonuç AI tarafından
    # NO_CONFLICT_FOUND seviyesine çekilemez.
    overall_status = deterministic.overall_status
    for f in merged_findings:
        overall_status = _worse_status(overall_status, f.status)
    if validated_ai.accepted_unreadable_segments:
        overall_status = _worse_status(overall_status, "UNCERTAIN")

    return EngineEvaluation(
        overall_status=overall_status,
        status_label_tr=STATUS_LABELS_TR[overall_status],
        findings=merged_findings,
        ingredients=merged_ingredients,
        unknown_ingredients=remaining_unknowns,
        has_cross_contamination_info=has_cross_info,
        trace_notice_tr=trace_notice_tr,
        quality_issues=quality_issues,
    )
