"""Yüksek doğruluklu etiket ve besin tablosu okuma ucu (`POST /v1/ocr/extract`).

Güvenlik ve gizlilik kuralları:
- Fotoğraf yalnızca bellekte işlenir; diske veya veritabanına kaydedilmez.
- Kişisel kısıtlamalar/profil bilgisi bu uçta ASLA alınmaz ve Gemini'ye gönderilmez.
- Görsel base64 boyut sınırı (en fazla 5 MB) ve magic-byte doğrulaması zorunludur.
- Gemini Vision'dan dönen besin sayıları deterministik tutarlılık süzgecinden geçer;
  şüpheli tutarsızlıklar `confidence_notes_tr` içinde kullanıcıya açıkça bildirilir.
- Gemini kapalıysa veya geçici olarak erişilemezse `suggested_action="USE_DEVICE_OCR"`
  döner ki mobil uygulama sorunsuz biçimde cihaz içi ML Kit OCR'a düşebilsin.
"""

from __future__ import annotations

import base64
import binascii
from functools import lru_cache
from typing import Any

from fastapi import APIRouter, Depends, Header, Request

from app.config import get_settings
from app.errors import AppError
from app.routers.entitlements import (
    extract_client_ip,
    get_optional_authenticated_user,
    get_quota_service,
)
from app.schemas.ocr import (
    OcrExtractRequest,
    OcrExtractResponse,
    OcrNutritionOut,
    OcrQuantityOut,
)
from app.services.auth_verifier import AuthenticatedUser
from app.services.gemini_client import GeminiClient
from app.services.off_normalizer import normalize_barcode
from app.services.quota_service import QuotaService

router = APIRouter(prefix="/v1/ocr", tags=["OCR (Vision)"])

_MAX_IMAGE_BYTES = 5 * 1024 * 1024  # 5 MB


@lru_cache(maxsize=1)
def get_vision_gemini_client() -> GeminiClient:
    """Vision OCR için paylaşılan Gemini istemcisi."""
    return GeminiClient(get_settings())


def _decode_and_validate_image(raw_b64: str, declared_mime: str) -> tuple[bytes, str]:
    cleaned = raw_b64.strip()
    if cleaned.startswith("data:") and "," in cleaned:
        cleaned = cleaned.split(",", 1)[1].strip()

    try:
        image_bytes = base64.b64decode(cleaned, validate=True)
    except (binascii.Error, ValueError) as exc:
        raise AppError(
            status_code=400,
            code="INVALID_IMAGE_BASE64",
            message="Gönderilen görsel verisi geçerli base64 biçiminde değil.",
        ) from exc

    if len(image_bytes) < 64:
        raise AppError(
            status_code=400,
            code="INVALID_IMAGE",
            message="Görsel verisi çok küçük veya bozuk.",
        )
    if len(image_bytes) > _MAX_IMAGE_BYTES:
        raise AppError(
            status_code=413,
            code="IMAGE_TOO_LARGE",
            message="Etiket fotoğrafı en fazla 5 MB olabilir. Lütfen etiketi kırpıp tekrar deneyin.",
        )

    detected_mime = _detect_image_mime(image_bytes)
    if detected_mime is None:
        raise AppError(
            status_code=400,
            code="UNSUPPORTED_IMAGE_FORMAT",
            message="Yalnızca JPEG, PNG veya WebP görsel biçimleri desteklenir.",
        )
    return image_bytes, detected_mime or declared_mime


def _detect_image_mime(data: bytes) -> str | None:
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    return None


def _clean_text(value: Any, *, max_len: int) -> str | None:
    if not isinstance(value, str):
        return None
    cleaned = " ".join(value.split()).strip()
    if not cleaned:
        return None
    return cleaned[:max_len]


def _clean_non_neg_float(
    value: Any,
    *,
    max_val: float,
    field_label: str,
    notes: list[str],
) -> float | None:
    if value is None or isinstance(value, bool):
        return None
    try:
        num = float(value)
    except (TypeError, ValueError):
        return None
    if num < 0 or num > max_val:
        notes.append(
            f"Okunan {field_label} değeri ({num:g}) olağan aralık dışında olduğu için temizlendi; lütfen ambalajdan kontrol edin."
        )
        return None
    return round(num, 2)


def _has_valid_gtin_checksum(digits: str) -> bool:
    """EAN-8 (8), UPC-A (12), EAN-13 (13) ve GTIN-14 (14) sağlama basamağını doğrular."""
    if len(digits) not in (8, 12, 13, 14) or not digits.isdigit():
        return False
    total = sum(
        int(ch) * (3 if idx % 2 == 0 else 1)
        for idx, ch in enumerate(reversed(digits[:-1]))
    )
    expected_check = (10 - (total % 10)) % 10
    return expected_check == int(digits[-1])


def _validate_extracted_barcode(value: Any, *, notes: list[str]) -> str | None:
    raw = _clean_text(value, max_len=32)
    if not raw:
        return None
    cleaned = normalize_barcode(raw)
    if cleaned is None or not _has_valid_gtin_checksum(cleaned):
        notes.append(
            f"Fotoğrafta okunan barkod ({raw}) standart EAN/UPC doğrulamasından "
            "geçmediği için otomatik doldurulmadı; lütfen barkodu tarayın veya kontrol edin."
        )
        return None
    return cleaned


def _normalize_vision_output(
    raw: dict[str, Any],
    *,
    model: str | None,
    cached: bool,
) -> OcrExtractResponse:
    notes: list[str] = []
    raw_notes = raw.get("confidence_notes_tr")
    if isinstance(raw_notes, list):
        for item in raw_notes:
            text = _clean_text(item, max_len=240)
            if text and text not in notes:
                notes.append(text)

    barcode = _validate_extracted_barcode(raw.get("barcode"), notes=notes)
    product_name = _clean_text(raw.get("product_name"), max_len=160)
    brand = _clean_text(raw.get("brand"), max_len=120)
    ingredients_text = _clean_text(raw.get("ingredients_text"), max_len=4000)

    raw_traces = raw.get("trace_statements")
    trace_statements: list[str] = []
    if isinstance(raw_traces, list):
        for item in raw_traces:
            text = _clean_text(item, max_len=300)
            if text and text not in trace_statements:
                trace_statements.append(text)

    # İz uyarıları ayrı alanda geldiyse ve ana metinde yoksa kaybolmaması için ekle
    if trace_statements:
        base_lower = (ingredients_text or "").lower()
        missing_traces = [
            tr for tr in trace_statements if tr.lower() not in base_lower
        ]
        if missing_traces:
            joined_traces = " ".join(missing_traces)
            ingredients_text = (
                f"{ingredients_text} {joined_traces}".strip()
                if ingredients_text
                else joined_traces
            )

    # Miktar
    q_val = _clean_non_neg_float(
        raw.get("quantity_value"),
        max_val=100000.0,
        field_label="net miktar",
        notes=notes,
    )
    q_unit_raw = _clean_text(raw.get("quantity_unit"), max_len=10)
    q_unit_norm = q_unit_raw.lower() if q_unit_raw else None
    q_unit: str | None = q_unit_norm if q_unit_norm in ("g", "ml") else None
    q_raw = _clean_text(raw.get("quantity_raw"), max_len=40)
    quantity = (
        OcrQuantityOut(
            value=q_val,
            unit=q_unit,  # type: ignore[arg-type]
            raw=q_raw or (f"{q_val:g} {q_unit}" if q_val and q_unit else None),
        )
        if (q_val is not None or q_unit is not None or q_raw is not None)
        else None
    )

    # Besin değerleri
    basis_raw = (_clean_text(raw.get("nutrition_basis"), max_len=20) or "").lower()
    basis: str | None
    if basis_raw in ("per_100g", "100g", "100 g"):
        basis = "per_100g"
    elif basis_raw in ("per_100ml", "100ml", "100 ml"):
        basis = "per_100ml"
    elif basis_raw in ("per_serving", "serving", "porsiyon"):
        basis = "per_serving"
    else:
        basis = None

    energy = _clean_non_neg_float(
        raw.get("energy_kcal"), max_val=1500.0, field_label="enerji", notes=notes
    )
    fat = _clean_non_neg_float(
        raw.get("fat_g"), max_val=100.0, field_label="yağ", notes=notes
    )
    sat_fat = _clean_non_neg_float(
        raw.get("saturated_fat_g"),
        max_val=100.0,
        field_label="doymuş yağ",
        notes=notes,
    )
    carbs = _clean_non_neg_float(
        raw.get("carbohydrates_g"),
        max_val=100.0,
        field_label="karbonhidrat",
        notes=notes,
    )
    sugars = _clean_non_neg_float(
        raw.get("sugars_g"), max_val=100.0, field_label="şeker", notes=notes
    )
    fiber = _clean_non_neg_float(
        raw.get("fiber_g"), max_val=100.0, field_label="lif", notes=notes
    )
    protein = _clean_non_neg_float(
        raw.get("protein_g"), max_val=100.0, field_label="protein", notes=notes
    )
    salt = _clean_non_neg_float(
        raw.get("salt_g"), max_val=100.0, field_label="tuz", notes=notes
    )

    has_any_nut = any(
        v is not None
        for v in (energy, fat, sat_fat, carbs, sugars, fiber, protein, salt)
    )
    macro_consistent = True
    if has_any_nut:
        if fat is not None and sat_fat is not None and sat_fat > fat + 0.05:
            macro_consistent = False
            notes.append(
                f"Okunan doymuş yağ ({sat_fat:g} g) toplam yağdan ({fat:g} g) büyük; lütfen tabloyu kontrol edin."
            )
        if carbs is not None and sugars is not None and sugars > carbs + 0.05:
            macro_consistent = False
            notes.append(
                f"Okunan şeker ({sugars:g} g) karbonhidrattan ({carbs:g} g) büyük; lütfen tabloyu kontrol edin."
            )
        macro_sum = (fat or 0.0) + (carbs or 0.0) + (protein or 0.0) + (salt or 0.0)
        if macro_sum > 105.0:
            macro_consistent = False
            notes.append(
                "Okunan makro değerlerinin toplamı 100 g sınırını aşıyor; lütfen tabloyu kontrol edin."
            )
        if (
            energy is not None
            and fat is not None
            and carbs is not None
            and protein is not None
        ):
            expected = 9.0 * fat + 4.0 * carbs + 4.0 * protein
            if abs(energy - expected) > max(70.0, expected * 0.35):
                macro_consistent = False
                notes.append(
                    f"Okunan enerji ({energy:g} kcal) makrolarla uyumsuz görünüyor (~{expected:.0f} kcal); lütfen ambalajla doğrulayın."
                )

    nutrition_out = (
        OcrNutritionOut(
            basis=basis,  # type: ignore[arg-type]
            energy_kcal=energy,
            fat_g=fat,
            saturated_fat_g=sat_fat,
            carbohydrates_g=carbs,
            sugars_g=sugars,
            fiber_g=fiber,
            protein_g=protein,
            salt_g=salt,
        )
        if has_any_nut
        else None
    )

    return OcrExtractResponse(
        engine="gemini_vision",
        model=model,
        cached=cached,
        barcode=barcode,
        product_name=product_name,
        brand=brand,
        ingredients_text=ingredients_text,
        trace_statements=trace_statements,
        nutrition_per_100=nutrition_out,
        quantity=quantity,
        macro_consistent=macro_consistent,
        confidence_notes_tr=notes[:6],
    )


@router.post(
    "/extract",
    response_model=OcrExtractResponse,
    summary="Kırpılmış ürün paketi fotoğrafından içerik ve besin tablosu çıkar (Gemini Vision)",
)
async def extract_label_ocr(
    body: OcrExtractRequest,
    request: Request,
    x_guest_id: str | None = Header(default=None, alias="X-Guest-Id"),
    user: AuthenticatedUser | None = Depends(get_optional_authenticated_user),
    quota_service: QuotaService = Depends(get_quota_service),
    gemini_client: GeminiClient = Depends(get_vision_gemini_client),
) -> OcrExtractResponse:
    image_bytes, verified_mime = _decode_and_validate_image(
        body.image_base64,
        body.mime_type,
    )
    client_ip = extract_client_ip(request)
    await quota_service.ensure_smart_quota_available(
        feature="vision_ocr",
        user=user,
        guest_id=x_guest_id,
        client_ip=client_ip,
    )

    result = await gemini_client.extract_label_from_image(
        image_bytes=image_bytes,
        mime_type=verified_mime,
        mode=body.mode,
    )

    if result.status == "skipped":
        raise AppError(
            status_code=503,
            code="VISION_OCR_UNAVAILABLE",
            message=(
                "Akıllı Vision OCR şu an sunucuda aktif değil. "
                "Cihaz içi ücretsiz OCR ile devam edebilirsiniz."
            ),
            suggested_action="USE_DEVICE_OCR",
        )

    if result.status != "used" or result.data is None:
        raise AppError(
            status_code=503,
            code="VISION_OCR_FAILED",
            message=(
                "Akıllı Vision OCR yanıt veremedi. Fotoğrafı tekrar deneyebilir "
                "veya cihaz içi OCR ile devam edebilirsiniz."
            ),
            suggested_action="USE_DEVICE_OCR",
        )

    if not result.cached:
        await quota_service.record_smart_usage(
            feature="vision_ocr",
            user=user,
            guest_id=x_guest_id,
            client_ip=client_ip,
        )

    return _normalize_vision_output(
        result.data,
        model=result.model,
        cached=result.cached,
    )
