"""FoodWise deterministik içerik analiz ve kısıtlama kural motoru.

Temel güvenlik ilkeleri:
1. Çift yol tarama: hem ayrıştırılmış içerik parçaları hem de ham ana metin
   taranır; noktalama bozukluğu yüzünden alerjen atlanmaz.
2. En uzun eşleşme önce: "hindistan cevizi sütü" → süt alerjisi tetiklemez;
   "laktozsuz süt" → süt alerjisi tetikler ama laktoz intoleransı tetiklemez.
3. Kaynakların birleşimi: etiket metni + Open Food Facts beyanları birleşir;
   en temkinli sonuç geçerlidir.
4. Monotonluk ve dürüst belirsizlik:
   CONFLICT > TRACE_WARNING > UNCERTAIN > NO_CONFLICT_FOUND.
   Eksik veri, onaylanmamış metin veya tanınmayan içerik (aktif kısıtlama varken)
   ASLA NO_CONFLICT_FOUND döndürmez; "Güvenli" kelimesi hiç kullanılmaz.
"""

from __future__ import annotations

from dataclasses import dataclass, field
import re

from app.schemas.product import DeclaredAllergen
from app.schemas.restriction import UserRestrictionInput
from app.services.dictionary_loader import IngredientDictionary, MatchedSpan
from app.services.text_normalizer import (
    is_pure_function_label,
    normalize_for_match,
    parse_ingredient_segments,
    split_conjunction_parts,
    split_ingredients_and_traces,
    strip_proportion_modifiers,
)

# Parantez içinde açıkça belirtildiğinde "bitkisel yağ (türü belirtilmemiş)"
# belirsizliğini gideren bilinen spesifik bitkisel yağlar ve yağ kaynakları.
_SPECIFIC_OIL_KEYS = frozenset(
    {
        "sunflower_oil",
        "cottonseed_oil",
        "olive_oil",
        "canola_oil",
        "coconut_oil",
        "corn_oil",
        "palm_oil",
        "shea_butter",
        "cocoa_butter",
        "soy",
        "hazelnut",
        "almond",
        "walnut",
        "peanut",
        "sesame",
    }
)

_CONJUNCTION_WORD_RE = re.compile(r"\b(?:ve|veya|and|or)\b", re.IGNORECASE)

# Durum ciddiyet sırası (yüksek = daha kritik)
_STATUS_SEVERITY = {
    "NO_CONFLICT_FOUND": 0,
    "UNCERTAIN": 1,
    "TRACE_WARNING": 2,
    "CONFLICT": 3,
}

STATUS_LABELS_TR = {
    "CONFLICT": "Kısıtlamanızla çelişen içerik bulundu",
    "TRACE_WARNING": "Çapraz bulaşma / iz uyarısı var",
    "UNCERTAIN": "Belirsiz — etiketi kontrol edin",
    "NO_CONFLICT_FOUND": "Bilinen içeriklerde çelişki bulunamadı",
}

RESTRICTION_NAMES_TR = {
    "gluten": "Glüten (Buğday, Arpa, Çavdar, Yulaf)",
    "milk": "Süt ve Süt Ürünleri",
    "egg": "Yumurta",
    "nuts": "Sert Kabuklu Yemişler",
    "peanut": "Yer Fıstığı",
    "soy": "Soya",
    "sesame": "Susam",
    "fish": "Balık",
    "crustaceans": "Kabuklular",
    "molluscs": "Yumuşakçalar",
    "celery": "Kereviz",
    "mustard": "Hardal",
    "lupin": "Acı Bakla (Lupin)",
    "sulphites": "Kükürt Dioksit / Sülfitler",
    "lactose": "Laktoz",
    "vegan": "Vegan Beslenme",
    "vegetarian": "Vejetaryen Beslenme",
    "palm_oil": "Palm Yağı İçermesin",
}


@dataclass(frozen=True)
class EvidenceRecord:
    matched_text: str
    source_label_tr: str
    rule_label_tr: str
    ingredient_key: str | None = None
    match_method: str = "alias"


@dataclass(frozen=True)
class FindingRecord:
    restriction_code: str | None
    restriction_name_tr: str
    kind: str
    status: str  # CONFLICT | TRACE_WARNING | UNCERTAIN
    evidence: list[EvidenceRecord] = field(default_factory=list)


@dataclass(frozen=True)
class ParsedIngredientRecord:
    raw_text: str
    canonical_key: str | None
    recognized: bool
    function_category_tr: str | None
    explanation_tr: str | None
    match_method: str  # alias | e_number | none


@dataclass(frozen=True)
class EngineEvaluation:
    overall_status: str
    status_label_tr: str
    findings: list[FindingRecord]
    ingredients: list[ParsedIngredientRecord]
    unknown_ingredients: list[str]
    has_cross_contamination_info: bool
    trace_notice_tr: str | None
    quality_issues: list[str]


def _worse_status(a: str, b: str) -> str:
    return a if _STATUS_SEVERITY[a] >= _STATUS_SEVERITY[b] else b


def _match_custom_term(text: str, custom_term: str) -> bool:
    norm_text = normalize_for_match(text)
    norm_term = normalize_for_match(custom_term)
    if not norm_text or not norm_term:
        return False
    pattern = re.compile(rf"(?<![a-z0-9]){re.escape(norm_term)}(?![a-z0-9])")
    return pattern.search(norm_text) is not None


def _match_sub_part(
    part: str,
    dictionary: IngredientDictionary,
    *,
    is_vegetable_oil_parent: bool,
) -> list[MatchedSpan]:
    """Parantez içi bir alt parçayı sözlükle eşleştirir (bitkisel yağ bağlamı dahil)."""
    candidate = strip_proportion_modifiers(part)
    if not candidate:
        return []

    matches = dictionary.match_spans(candidate)
    if matches:
        return matches

    if is_vegetable_oil_parent:
        for suffix in (" yağı", " oil"):
            oil_matches = [
                m
                for m in dictionary.match_spans(f"{candidate}{suffix}")
                if m.canonical_key != "vegetable_oil_unspecified"
            ]
            if oil_matches:
                return oil_matches

    return []


def _expand_sub_segment(sub: str, dictionary: IngredientDictionary) -> list[str]:
    """Parantez içi alt parçayı bağlaçlara böler; 'mono ve digliseritler' gibi
    bağlaç içeren çok kelimeli kanonik eşanlamlıları bozmaz."""
    whole_matches = dictionary.match_spans(sub)
    if any(_CONJUNCTION_WORD_RE.search(m.alias_matched) for m in whole_matches):
        return [sub]

    parts = split_conjunction_parts(sub)
    return parts if parts else [sub]


def evaluate_product_ingredients(
    *,
    ingredients_text: str | None,
    restrictions: list[UserRestrictionInput],
    dictionary: IngredientDictionary,
    declared_allergens: list[DeclaredAllergen] | None = None,
    text_confirmed_by_user: bool = True,
    source_text_label_tr: str = "Etiket metni",
) -> EngineEvaluation:
    """Deterministik analiz akışını çalıştırır ve kanıtlı sonuç döner."""
    declared = declared_allergens or []
    quality_issues: list[str] = []

    has_text = bool(ingredients_text and ingredients_text.strip())
    main_text, trace_sentences = (
        split_ingredients_and_traces(ingredients_text or "")
        if has_text
        else ("", [])
    )

    if not has_text:
        quality_issues.append(
            "İçerik listesi bulunmuyor; yalnızca eksik veriyle güvenli sonucu üretilemez."
        )
    if not text_confirmed_by_user:
        quality_issues.append(
            "Etiket metni kullanıcı tarafından onaylanmadı; OCR hatası olasılığına karşı sonuç belirsiz işaretlendi."
        )

    # 1. Yapılandırılmış içerik ayrıştırma (kullanıcıya gösterilecek liste + bilinmeyenler)
    parsed_ingredients: list[ParsedIngredientRecord] = []
    unknown_ingredients: list[str] = []
    # Ana metinden bulunan kanonik içerikler ve ham metin kanıtları
    main_hits: dict[str, list[tuple[str, str]]] = {}
    resolved_parenthetical_oil_count = 0

    def _record_hit(canonical_key: str, raw_display: str, method: str) -> None:
        hits = main_hits.setdefault(canonical_key, [])
        if all(existing_raw != raw_display for existing_raw, _ in hits):
            hits.append((raw_display, method))

    for seg in parse_ingredient_segments(main_text):
        seg_matches: list[MatchedSpan] = dictionary.match_spans(seg.raw_text)

        # Alt içerikler varsa (ör. "emülgatör (soya lesitini, bilinmeyen madde)"
        # veya "bitkisel yağ (ayçiçek ve pamuk)") her alt parçanın tanınıp
        # tanınmadığını ayrıca doğrula.
        if seg.sub_segments:
            seg_matched_keys = {m.canonical_key for m in seg_matches}
            is_vegetable_oil_parent = (
                "vegetable_oil_unspecified" in seg_matched_keys
                or any(
                    cue in seg.normalized
                    for cue in (
                        "bitkisel yag",
                        "bitkisel sivi yag",
                        "vegetable oil",
                        "vegetable fat",
                    )
                )
            )
            has_specific_lecithin = (
                "soy_lecithin" in seg_matched_keys
                or "sunflower_lecithin" in seg_matched_keys
            )
            unrecognized_subs: list[str] = []
            resolved_sub_keys: list[str] = []

            for sub in seg.sub_segments:
                expanded_parts = _expand_sub_segment(sub, dictionary)
                sub_part_matches: list[tuple[str, list[MatchedSpan]]] = [
                    (
                        part,
                        _match_sub_part(
                            part,
                            dictionary,
                            is_vegetable_oil_parent=is_vegetable_oil_parent,
                        ),
                    )
                    for part in expanded_parts
                ]

                any_matched_in_sub = any(bool(ms) for _, ms in sub_part_matches)
                if not any_matched_in_sub:
                    norm_sub = normalize_for_match(strip_proportion_modifiers(sub))
                    if norm_sub and not is_pure_function_label(norm_sub):
                        unrecognized_subs.append(sub)
                    continue

                for part, part_matches in sub_part_matches:
                    if part_matches:
                        for m in part_matches:
                            # Aynı parantezde spesifik lesitin (soya/ayçiçek) zaten varsa
                            # yanındaki E322 kodunu belirsiz lesitin sayma.
                            if (
                                has_specific_lecithin
                                and m.canonical_key == "lecithin_unspecified"
                            ):
                                continue
                            _record_hit(m.canonical_key, part, m.match_method)
                            if m.canonical_key not in resolved_sub_keys:
                                resolved_sub_keys.append(m.canonical_key)
                    else:
                        norm_part = normalize_for_match(
                            strip_proportion_modifiers(part)
                        )
                        if norm_part and not is_pure_function_label(norm_part):
                            unrecognized_subs.append(part)

            # Bitkisel yağ parantezindeki tüm yağlar açıkça tanımlandıysa
            # ("Bitkisel yağ (ayçiçek ve pamuk)") bunu artık "türü belirtilmemiş"
            # bitkisel yağ sayma; böylece yanlış palm yağı belirsizliği oluşmaz.
            suppress_unspecified_oil = (
                is_vegetable_oil_parent
                and not unrecognized_subs
                and bool(resolved_sub_keys)
                and all(k in _SPECIFIC_OIL_KEYS for k in resolved_sub_keys)
            )
            if suppress_unspecified_oil:
                resolved_parenthetical_oil_count += 1

            for m in seg_matches:
                if (
                    suppress_unspecified_oil
                    and m.canonical_key == "vegetable_oil_unspecified"
                ):
                    continue
                _record_hit(m.canonical_key, seg.raw_text, m.match_method)

            if suppress_unspecified_oil:
                primary_key = (
                    "palm_oil"
                    if "palm_oil" in resolved_sub_keys
                    else resolved_sub_keys[0]
                )
                primary = dictionary.ingredients[primary_key]
                parsed_ingredients.append(
                    ParsedIngredientRecord(
                        raw_text=seg.raw_text,
                        canonical_key=primary.canonical_key,
                        recognized=True,
                        function_category_tr=primary.function_category,
                        explanation_tr=primary.explanation_tr,
                        match_method="alias",
                    )
                )
            elif seg_matches:
                primary = dictionary.ingredients[seg_matches[0].canonical_key]
                parsed_ingredients.append(
                    ParsedIngredientRecord(
                        raw_text=seg.raw_text,
                        canonical_key=primary.canonical_key,
                        recognized=True,
                        function_category_tr=primary.function_category,
                        explanation_tr=primary.explanation_tr,
                        match_method=seg_matches[0].match_method,
                    )
                )
            elif not unrecognized_subs and is_pure_function_label(seg.normalized):
                continue

            for unknown_sub in unrecognized_subs:
                unknown_ingredients.append(unknown_sub)
                parsed_ingredients.append(
                    ParsedIngredientRecord(
                        raw_text=unknown_sub,
                        canonical_key=None,
                        recognized=False,
                        function_category_tr="Tanınmayan / Belirsiz",
                        explanation_tr=(
                            "Doğrulanmış sözlüğümüzde tanımlanamadı; otomatik "
                            "olarak sorunsuz kabul edilmez."
                        ),
                        match_method="none",
                    )
                )
            continue

        # Düz (parantez alt-içeriksiz) içerik parçası
        if seg_matches:
            for m in seg_matches:
                _record_hit(m.canonical_key, seg.raw_text, m.match_method)
            primary = dictionary.ingredients[seg_matches[0].canonical_key]
            parsed_ingredients.append(
                ParsedIngredientRecord(
                    raw_text=seg.raw_text,
                    canonical_key=primary.canonical_key,
                    recognized=True,
                    function_category_tr=primary.function_category,
                    explanation_tr=primary.explanation_tr,
                    match_method=seg_matches[0].match_method,
                )
            )
        elif not is_pure_function_label(seg.normalized):
            unknown_ingredients.append(seg.raw_text)
            parsed_ingredients.append(
                ParsedIngredientRecord(
                    raw_text=seg.raw_text,
                    canonical_key=None,
                    recognized=False,
                    function_category_tr="Tanınmayan / Belirsiz",
                    explanation_tr=(
                        "Doğrulanmış sözlüğümüzde tanımlanamadı; otomatik "
                        "olarak sorunsuz kabul edilmez."
                    ),
                    match_method="none",
                )
            )

    # 2. ÇİFT YOL: Ham ana metin üzerinde en uzun eşleşme taraması
    # (Noktalama bozuk olsa dahi hiçbir alerjen kaçırılmaz!)
    raw_matches = dictionary.match_spans(main_text)
    raw_unspec_oil_count = sum(
        1 for m in raw_matches if m.canonical_key == "vegetable_oil_unspecified"
    )
    skip_raw_unspec_oil = (
        "vegetable_oil_unspecified" not in main_hits
        and resolved_parenthetical_oil_count > 0
        and raw_unspec_oil_count <= resolved_parenthetical_oil_count
    )
    for raw_match in raw_matches:
        if (
            skip_raw_unspec_oil
            and raw_match.canonical_key == "vegetable_oil_unspecified"
        ):
            continue
        _record_hit(
            raw_match.canonical_key,
            raw_match.alias_matched,
            raw_match.match_method,
        )

    # 3. Çapraz bulaşma / iz cümlelerinin taranması
    trace_hits: dict[str, list[str]] = {}
    for sentence in trace_sentences:
        for t_match in dictionary.match_spans(sentence):
            sentences_for_key = trace_hits.setdefault(t_match.canonical_key, [])
            if sentence not in sentences_for_key:
                sentences_for_key.append(sentence)

    off_traces = [d for d in declared if d.type == "traces"]
    has_cross_info = bool(trace_sentences or off_traces)
    trace_notice_parts: list[str] = []
    if trace_sentences:
        trace_notice_parts.append(f"Etiket beyanı: {' '.join(trace_sentences)}")
    if off_traces:
        off_trace_labels = ", ".join(d.label_tr for d in off_traces)
        trace_notice_parts.append(f"Open Food Facts iz beyanı: {off_trace_labels}")
    trace_notice_tr = " · ".join(trace_notice_parts) if trace_notice_parts else None

    # 4. Her kullanıcı kısıtlamasını değerlendir
    findings: list[FindingRecord] = []

    for restriction in restrictions:
        evidences: list[EvidenceRecord] = []
        finding_status: str | None = None

        if restriction.restriction_code:
            code = restriction.restriction_code
            r_name = RESTRICTION_NAMES_TR.get(code, code)

            # 4a. Ana içerik eşleşmeleri
            for ing_key, hits in main_hits.items():
                for rule in dictionary.rules_for(ing_key):
                    if rule.restriction_code != code:
                        continue
                    rel_status = (
                        "CONFLICT" if rule.relation == "contains" else "UNCERTAIN"
                    )
                    finding_status = (
                        _worse_status(finding_status, rel_status)
                        if finding_status
                        else rel_status
                    )
                    rule_label = (
                        f"Kesin içerir ({rule.note_tr})"
                        if rule.relation == "contains"
                        else f"Kaynağa bağlı belirsizlik ({rule.note_tr})"
                    )
                    raw_sample, method = hits[0]
                    evidences.append(
                        EvidenceRecord(
                            matched_text=raw_sample,
                            source_label_tr=source_text_label_tr,
                            rule_label_tr=rule_label,
                            ingredient_key=ing_key,
                            match_method=method,
                        )
                    )

            # 4b. Open Food Facts beyanları (kaynak birleşimi)
            for decl in declared:
                if decl.code != code:
                    continue
                if decl.type == "contains":
                    finding_status = (
                        _worse_status(finding_status, "CONFLICT")
                        if finding_status
                        else "CONFLICT"
                    )
                    evidences.append(
                        EvidenceRecord(
                            matched_text=decl.label_tr,
                            source_label_tr="Open Food Facts beyanı",
                            rule_label_tr="Üretici/katkıcı alerjen etiketi (içerir)",
                            match_method="off_taxonomy",
                        )
                    )
                elif decl.type == "traces" and restriction.warn_traces:
                    finding_status = (
                        _worse_status(finding_status, "TRACE_WARNING")
                        if finding_status
                        else "TRACE_WARNING"
                    )
                    evidences.append(
                        EvidenceRecord(
                            matched_text=decl.label_tr,
                            source_label_tr="Open Food Facts beyanı",
                            rule_label_tr="Çapraz bulaşma / iz etiketi",
                            match_method="off_taxonomy",
                        )
                    )

            # 4c. Etiket metnindeki çapraz bulaşma cümleleri
            if restriction.warn_traces:
                for ing_key, sentences in trace_hits.items():
                    for rule in dictionary.rules_for(ing_key):
                        if rule.restriction_code != code:
                            continue
                        finding_status = (
                            _worse_status(finding_status, "TRACE_WARNING")
                            if finding_status
                            else "TRACE_WARNING"
                        )
                        evidences.append(
                            EvidenceRecord(
                                matched_text=sentences[0],
                                source_label_tr=source_text_label_tr,
                                rule_label_tr="Çapraz bulaşma / iz beyanı",
                                ingredient_key=ing_key,
                                match_method="alias",
                            )
                        )

            if finding_status is not None:
                findings.append(
                    FindingRecord(
                        restriction_code=code,
                        restriction_name_tr=r_name,
                        kind=restriction.kind,
                        status=finding_status,
                        evidence=evidences,
                    )
                )

        elif restriction.custom_term:
            term = restriction.custom_term
            if _match_custom_term(main_text, term):
                finding_status = "CONFLICT"
                evidences.append(
                    EvidenceRecord(
                        matched_text=term,
                        source_label_tr=source_text_label_tr,
                        rule_label_tr="Özel kısıtlama metin eşleşmesi",
                        match_method="custom_term",
                    )
                )
            elif restriction.warn_traces:
                for sentence in trace_sentences:
                    if _match_custom_term(sentence, term):
                        finding_status = "TRACE_WARNING"
                        evidences.append(
                            EvidenceRecord(
                                matched_text=sentence,
                                source_label_tr=source_text_label_tr,
                                rule_label_tr="Özel kısıtlama çapraz bulaşma eşleşmesi",
                                match_method="custom_term",
                            )
                        )
                        break

            if finding_status is not None:
                findings.append(
                    FindingRecord(
                        restriction_code=None,
                        restriction_name_tr=term,
                        kind=restriction.kind,
                        status=finding_status,
                        evidence=evidences,
                    )
                )

    # 5. Genel durum hesabı (monoton en kötü durum + dürüst belirsizlik)
    overall_status = "NO_CONFLICT_FOUND"
    for f in findings:
        overall_status = _worse_status(overall_status, f.status)

    if not has_text or not text_confirmed_by_user:
        overall_status = _worse_status(overall_status, "UNCERTAIN")

    if unknown_ingredients:
        quality_issues.append(
            f"{len(unknown_ingredients)} içerik doğrulanmış sözlüğümüzde tanımlanamadı."
        )
        if restrictions:
            overall_status = _worse_status(overall_status, "UNCERTAIN")

    # Bulguları önem sırasına göre sırala (CONFLICT ilk)
    findings.sort(key=lambda f: -_STATUS_SEVERITY[f.status])

    return EngineEvaluation(
        overall_status=overall_status,
        status_label_tr=STATUS_LABELS_TR[overall_status],
        findings=findings,
        ingredients=parsed_ingredients,
        unknown_ingredients=unknown_ingredients,
        has_cross_contamination_info=has_cross_info,
        trace_notice_tr=trace_notice_tr,
        quality_issues=quality_issues,
    )
