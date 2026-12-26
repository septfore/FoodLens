"""Türkçe karakter duyarlı metin normalizasyonu ve içerik listesi ayrıştırıcısı.

Önemli ayrıntılar:
- Standart Python `.lower()`, Türkçe 'İ' harfini iki karakterli `'i\\u0307'`
  yapısına çevirip eşleştirmeyi bozabilir. `tr_lower` bunu doğru yönetir.
- İkinci aşama aksan katlama (`fold_turkish`), OCR kaynaklı aksan kayıplarında
  ("bugday", "findik", "sut") bile alerjenlerin yakalanmasını sağlar.
- Çapraz bulaşma cümleleri ("eser miktarda ... içerebilir", "aynı hatta
  üretilmiştir", "may contain ...") ana içerik listesinden ayrılır; ancak
  kesin "içerir" beyanları asla iz uyarısına düşürülmez.
"""

from __future__ import annotations

from dataclasses import dataclass, field
import re
import unicodedata

_TURKISH_FOLD_TABLE = str.maketrans(
    {
        "ç": "c",
        "ğ": "g",
        "ı": "i",
        "ö": "o",
        "ş": "s",
        "ü": "u",
        "â": "a",
        "î": "i",
        "û": "u",
    }
)

_TRACE_PATTERNS = (
    re.compile(r"\bicerebilir\b"),
    re.compile(r"\beser\s+miktarda\b"),
    re.compile(r"\biz\s+miktarda\b"),
    re.compile(r"\bizi\s+icerebilir\b"),
    re.compile(r"\bayni\s+(?:hatta|tesiste|fabrikada)\b"),
    re.compile(r"\b(?:isleyen|islenen)\s+(?:hatta|tesiste|fabrikada)\b"),
    re.compile(r"\bcapraz\s+bulasma\b"),
    re.compile(r"\bmay\s+contain\b"),
    re.compile(r"\btraces?\s*(?:of|:)\b"),
    re.compile(r"\bproduced\s+in\s+a\s+facility\b"),
    re.compile(r"\bshared\s+equipment\b"),
)

_LEADING_LABEL_PREFIX = re.compile(
    r"^\s*(?:[iıİI]\u0307?[çc][iıİI]ndek[iıİI]ler|[iıİI]\u0307?[çc]er[iıİI]kler|b[iıİI]le[şs]enler|[iıİI]ngred[iıİI]ents)\s*[:\-]\s*",
    re.IGNORECASE,
)

_PROPORTION_MODIFIER_PREFIX = re.compile(
    r"^\s*(?:de[ğg][iıİI][şs]en\s+(?:m[iıİI]ktarlarda|oranlarda)|(?:[iıİI]n\s+)?vary[iıİI]ng\s+proport[iıİI]ons?)\s*[:\-]?\s*",
    re.IGNORECASE,
)

_CONJUNCTION_SPLIT_PATTERN = re.compile(
    r"(?:\s+(?:ve|veya|and|or)\s+|\s*[&/]\s*)",
    re.IGNORECASE,
)

_PERCENT_PATTERN = re.compile(r"\(?\s*%?\s*\d+(?:[.,]\d+)?\s*%?\s*\)?")
# Parantez içi yüzde / oran ifadeleri (OCR bozulmaları dahil):
# "%65", "65%", "en az %65", "min. %35", "o/o65", "Yo65", "%6S"
_PERCENT_ONLY_INNER_PATTERN = re.compile(
    r"^(?:(?:en\s+az|en\s+fazla|m[iıİI]n\.?|max\.?|yakla[şs][iıİI]k|approx\.?)\s*)?"
    r"(?:[~><=]+\s*)?"
    r"(?:"
    r"(?:%|o/o|0/0|°/o|º/o|‰|yo|9o)\s*\d[\d.,oOsSlI]*"
    r"|"
    r"\d[\d.,oOsSlI]*\s*(?:%|o/o|0/0|°/o|º/o|‰)"
    r"|"
    r"\d+(?:[.,]\d+)?"
    r")$",
    re.IGNORECASE,
)
_E_NUMBER_PATTERN = re.compile(r"\bE[\s\-]?(\d{3,4}[a-z]?)\b", re.IGNORECASE)
_INLINE_TRACE_SPLIT = re.compile(
    r"(?i)(?=\b(?:eser\s+miktarda|iz\s+miktarda|may\s+contain|traces?\s*:)\b)"
)

# Fonksiyon başlıkları parantez içi içerikleri sarmaladığında (ör. "emülgatör (soya lesitini)")
# başlığın kendisi tek başına "bilinmeyen içerik" sayılmamalı.
_FUNCTION_PREFIX_SET = {
    "emulgator",
    "emulgatorler",
    "emulsifier",
    "emulsifiers",
    "kabartici",
    "kabarticilar",
    "raising agent",
    "raising agents",
    "asitlik duzenleyici",
    "asitlik duzenleyiciler",
    "acidity regulator",
    "acidity regulators",
    "koruyucu",
    "koruyucular",
    "preservative",
    "preservatives",
    "kivam artirici",
    "kivam artiricilar",
    "kivam verici",
    "stabilizor",
    "stabilizorler",
    "stabilizer",
    "thickener",
    "renklendirici",
    "renklendiriciler",
    "colorant",
    "colour",
    "tatlandirici",
    "tatlandiricilar",
    "sweetener",
    "antioksidan",
    "antioksidanlar",
    "antioxidant",
    "parlatici",
    "glazing agent",
    "lezzet artirici",
    "lezzet artiricilar",
    "aroma artirici",
    "aroma artiricilar",
    "flavour enhancer",
    "flavour enhancers",
    "flavor enhancer",
    "flavor enhancers",
    "topaklanmayi onleyici",
    "topaklanma onleyici",
    "topaklanmayi onleyiciler",
    "anti caking agent",
    "anticaking agent",
    "cesni",
    "baharat cesnisi",
    "seasoning",
    "alerjen uyarisi",
    "allergen warning",
    "alerjen bilgisi",
    "allergen information",
    "allergens",
    "icindekiler",
    "icerikler",
    "bilesenler",
    "ingredients",
    "degisen miktarlarda",
    "degisen oranlarda",
    "in varying proportions",
    "varying proportions",
}


@dataclass(frozen=True)
class ParsedSegment:
    raw_text: str
    normalized: str
    sub_segments: list[str] = field(default_factory=list)


def tr_lower(text: str) -> str:
    """Türkçe büyük/küçük harf kurallarına (İ→i, I→ı) uygun küçültme yapar."""
    replaced = text.replace("İ", "i").replace("I", "ı")
    lowered = replaced.lower()
    # Bazı Unicode girişlerinde i + combining dot above (\u0307) gelebilir.
    return lowered.replace("\u0307", "")


def fold_turkish(text: str) -> str:
    """Türkçe harfleri ASCII karşılıklarına katlar (OCR toleransı için)."""
    lowered = tr_lower(text)
    decomposed = unicodedata.normalize("NFKD", lowered)
    stripped = "".join(
        ch for ch in decomposed if unicodedata.category(ch) != "Mn"
    )
    return stripped.translate(_TURKISH_FOLD_TABLE)


def normalize_for_match(text: str) -> str:
    """Eşleştirme için aksan katlanmış, noktalama temizlenmiş boşluklu metin."""
    folded = fold_turkish(text)
    cleaned = re.sub(r"[^a-z0-9]+", " ", folded)
    return re.sub(r"\s+", " ", cleaned).strip()


def is_trace_sentence(sentence: str) -> bool:
    """Verilen cümlenin çapraz bulaşma / 'iz içerebilir' beyanı olup olmadığını belirler."""
    folded = normalize_for_match(sentence)
    if not folded:
        return False
    return any(pattern.search(folded) for pattern in _TRACE_PATTERNS)


def split_ingredients_and_traces(raw_text: str) -> tuple[str, list[str]]:
    """Etiket metnini ana içerik metni ve çapraz bulaşma cümleleri olarak ayırır."""
    if not raw_text or not raw_text.strip():
        return "", []

    # Satır sonları ve cümle noktalarından böl (sayı içi ondalık noktalara dokunma: 4.5)
    raw_chunks = re.split(r"(?:\r?\n|(?<!\d)\.(?!\d))+", raw_text)
    main_parts: list[str] = []
    trace_sentences: list[str] = []

    for chunk in raw_chunks:
        cleaned = chunk.strip()
        if not cleaned:
            continue

        # Aynı cümle içinde nokta olmadan "Eser miktarda ..." başlamışsa ayır.
        sub_chunks = _INLINE_TRACE_SPLIT.split(cleaned)
        for sub in sub_chunks:
            sub_clean = sub.strip(" ,;.")
            if not sub_clean:
                continue
            if is_trace_sentence(sub_clean):
                trace_sentences.append(sub_clean)
            else:
                main_parts.append(sub_clean)

    return ", ".join(main_parts), trace_sentences


def _split_top_level(text: str) -> list[str]:
    """Virgül ve noktalı virgüllerden böler ama parantez içlerini parçalamaz."""
    items: list[str] = []
    current: list[str] = []
    depth = 0

    for ch in text:
        if ch in "([":
            depth += 1
            current.append(ch)
        elif ch in ")]":
            depth = max(0, depth - 1)
            current.append(ch)
        elif ch in ",;" and depth == 0:
            segment = "".join(current).strip()
            if segment:
                items.append(segment)
            current = []
        else:
            current.append(ch)

    tail = "".join(current).strip()
    if tail:
        items.append(tail)
    return items


def is_percentage_expression(text: str) -> bool:
    """Metnin yalnızca yüzde/oran ifadesi (ör. '%65', 'en az %65', 'Yo65') olup olmadığını döner."""
    cleaned = text.strip(" .;,:-()")
    if not cleaned:
        return False
    return _PERCENT_ONLY_INNER_PATTERN.fullmatch(cleaned) is not None


def _extract_parenthetical_items(segment: str) -> list[str]:
    """Parantez içindeki alt içerikleri çıkarır (ör. 'emülgatör (soya lesitini, E476)')."""
    subs: list[str] = []
    for match in re.finditer(r"[\(\[]([^\(\)\[\]]+)[\)\]]", segment):
        inner = match.group(1).strip()
        if not inner:
            continue
        # Yalnızca yüzde/oran ifadesiyse (ör. "%65", "en az %65", "Yo65") alt içerik değildir.
        if is_percentage_expression(inner):
            continue
        for part in re.split(r"[,;]", inner):
            part_clean = part.strip()
            if part_clean and not is_percentage_expression(part_clean):
                subs.append(part_clean)
    return subs


def parse_ingredient_segments(main_text: str) -> list[ParsedSegment]:
    """Ana içerik metnini ayrıştırılmış parçalara ve alt içeriklere böler."""
    if not main_text or not main_text.strip():
        return []

    stripped = _LEADING_LABEL_PREFIX.sub("", main_text.strip())
    raw_segments = _split_top_level(stripped)
    parsed: list[ParsedSegment] = []

    for seg in raw_segments:
        raw_clean = _LEADING_LABEL_PREFIX.sub("", seg).strip(" .;,:")
        if not raw_clean:
            continue
        norm = normalize_for_match(raw_clean)
        if not norm:
            continue
        # Sadece sayı/yüzde kalmış gürültü parçalarını atla.
        if re.fullmatch(r"\d+(?:\s+\d+)?", norm) or is_percentage_expression(raw_clean):
            continue
        sub_segments = _extract_parenthetical_items(raw_clean)
        parsed.append(
            ParsedSegment(
                raw_text=raw_clean,
                normalized=norm,
                sub_segments=sub_segments,
            )
        )

    return parsed


def extract_e_numbers(text: str) -> list[str]:
    """Metindeki E-kodlarını standart biçimde ('E322', 'E471' vb.) çıkarır."""
    found: list[str] = []
    seen: set[str] = set()
    for match in _E_NUMBER_PATTERN.finditer(text):
        code = f"E{match.group(1).upper()}"
        if code not in seen:
            seen.add(code)
            found.append(code)
    return found


def strip_percentages(text: str) -> str:
    """Metindeki yüzde ifadelerini temizler."""
    return _PERCENT_PATTERN.sub(" ", text).strip()


def strip_proportion_modifiers(text: str) -> str:
    """'Değişen miktarlarda / in varying proportions' gibi oran öneklerini temizler."""
    return _PROPORTION_MODIFIER_PREFIX.sub("", text).strip(" .;,:-")


def split_conjunction_parts(text: str) -> list[str]:
    """Parantez içi 've / veya / and / or / & / /' bağlaçlarını alt parçalara böler."""
    return [part.strip(" .;,:-") for part in _CONJUNCTION_SPLIT_PATTERN.split(text) if part.strip(" .;,:-")]


def is_pure_function_label(normalized_text: str) -> bool:
    """Metnin yalnızca işlev kategorisi etiketi ('emülgatör' vb.) olup olmadığını döner."""
    return normalized_text in _FUNCTION_PREFIX_SET
