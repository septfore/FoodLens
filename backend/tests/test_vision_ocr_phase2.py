"""Faz 2: Gemini Vision etiket ve besin tablosu okuma (`POST /v1/ocr/extract`)
güvenlik, doğrulama, önbellek, geri dönüş ve A-vs-B entegrasyon testleri."""

from __future__ import annotations

import base64
import json

import httpx
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.routers.ocr import get_vision_gemini_client
from app.services.gemini_client import GeminiClient

# Geçerli minimum 64+ byte PNG başlığı + veri dolgusu (test için)
_VALID_PNG_BYTES = b"\x89PNG\r\n\x1a\n" + (b"\x00" * 128)
_VALID_PNG_B64 = base64.b64encode(_VALID_PNG_BYTES).decode("ascii")


def _make_ocr_client(
    gemini_handler=None,
    *,
    gemini_enabled: bool = True,
    gemini_api_key: str = "fake-vision-key",
) -> TestClient:
    settings = Settings(
        gemini_enabled=gemini_enabled,
        gemini_api_key=gemini_api_key,
        api_rate_limit_per_minute=0,
    )
    gemini_client = GeminiClient(
        settings,
        transport=(
            httpx.MockTransport(gemini_handler) if gemini_handler is not None else None
        ),
    )
    app = create_app(settings_override=settings)
    app.dependency_overrides[get_vision_gemini_client] = lambda: gemini_client
    return TestClient(app)


def test_vision_ocr_extracts_ingredients_traces_and_nutrition_with_cache() -> None:
    """Kırpılmış etiket görselinden ürün adı, % işaretli içindekiler, iz ve besin tablosu okunur."""
    calls = 0
    captured_headers = {}
    captured_body = {}

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal calls, captured_headers, captured_body
        calls += 1
        captured_headers = dict(request.headers)
        captured_body = json.loads(request.content.decode("utf-8"))
        assert "fake-vision-key" not in str(request.url)
        return httpx.Response(
            200,
            json={
                "candidates": [
                    {
                        "content": {
                            "parts": [
                                {
                                    "text": json.dumps(
                                        {
                                            "barcode": "8695 0770 0256 3",
                                            "product_name": "Kakaolu Bisküvi",
                                            "brand": "Örnek Fırın",
                                            "ingredients_text": "Buğday unu (%65), şeker, bitkisel yağ (palm), kakao (%4), emülgatör (E471).",
                                            "trace_statements": [
                                                "Eser miktarda fındık içerebilir."
                                            ],
                                            "quantity_value": 130,
                                            "quantity_unit": "g",
                                            "quantity_raw": "130 g",
                                            "nutrition_basis": "per_100g",
                                            "energy_kcal": 486,
                                            "fat_g": 21.0,
                                            "saturated_fat_g": 9.8,
                                            "carbohydrates_g": 67.0,
                                            "sugars_g": 31.0,
                                            "fiber_g": 2.8,
                                            "protein_g": 5.8,
                                            "salt_g": 0.65,
                                            "confidence_notes_tr": [],
                                        }
                                    )
                                }
                            ]
                        }
                    }
                ]
            },
        )

    client = _make_ocr_client(handler)

    resp = client.post(
        "/v1/ocr/extract",
        json={
            "image_base64": f"data:image/png;base64,{_VALID_PNG_B64}",
            "mime_type": "image/png",
            "mode": "full_label",
        },
    )
    assert resp.status_code == 200
    assert resp.headers.get("cache-control") == "no-store"
    assert captured_headers.get("x-goog-api-key") == "fake-vision-key"
    assert "restrictions" not in json.dumps(captured_body)

    body = resp.json()
    assert body["cached"] is False
    assert body["barcode"] == "8695077002563"
    assert body["product_name"] == "Kakaolu Bisküvi"
    assert body["brand"] == "Örnek Fırın"
    assert "%65" in body["ingredients_text"]
    assert "Eser miktarda fındık içerebilir." in body["ingredients_text"]
    assert body["nutrition_per_100"]["basis"] == "per_100g"
    assert body["nutrition_per_100"]["energy_kcal"] == 486.0
    assert body["quantity"]["value"] == 130.0
    assert body["quantity"]["unit"] == "g"
    assert body["macro_consistent"] is True

    # Aynı görsel 2. kez gönderildiğinde SHA-256 önbelleğinden dönmeli
    resp2 = client.post(
        "/v1/ocr/extract",
        json={"image_base64": _VALID_PNG_B64, "mime_type": "image/png"},
    )
    assert resp2.status_code == 200
    assert resp2.json()["cached"] is True
    assert calls == 1


def test_vision_ocr_flags_inconsistent_macros_and_strips_out_of_range_values() -> None:
    """Hatalı okunan negatif veya tutarsız makrolar temizlenip kullanıcı uyarılır."""

    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "candidates": [
                    {
                        "content": {
                            "parts": [
                                {
                                    "text": json.dumps(
                                        {
                                            "ingredients_text": "Şeker, kakao tozu.",
                                            "trace_statements": [],
                                            "nutrition_basis": "per_100g",
                                            "energy_kcal": 30,
                                            "fat_g": 20.0,
                                            "saturated_fat_g": 35.0,
                                            "carbohydrates_g": 50.0,
                                            "sugars_g": 60.0,
                                            "protein_g": 10.0,
                                            "salt_g": -1.5,
                                            "confidence_notes_tr": [],
                                        }
                                    )
                                }
                            ]
                        }
                    }
                ]
            },
        )

    client = _make_ocr_client(handler)
    resp = client.post(
        "/v1/ocr/extract",
        json={"image_base64": _VALID_PNG_B64, "mime_type": "image/png"},
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["macro_consistent"] is False
    assert body["nutrition_per_100"]["salt_g"] is None
    joined = "\n".join(body["confidence_notes_tr"])
    assert "doymuş yağ" in joined.lower()
    assert "şeker" in joined.lower()
    assert "enerji" in joined.lower()


def test_vision_ocr_rejects_invalid_barcode_checksum_and_lot_numbers() -> None:
    """Yanlış sağlama basamaklı barkod veya 10 haneli parti numarası otomatik doldurulmaz."""

    def bad_checksum_handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "candidates": [
                    {
                        "content": {
                            "parts": [
                                {
                                    "text": json.dumps(
                                        {
                                            "barcode": "8695077002564",  # son rakam hatalı (doğrusu 3)
                                            "ingredients_text": "İnek sütü.",
                                            "trace_statements": [],
                                            "confidence_notes_tr": [],
                                        }
                                    )
                                }
                            ]
                        }
                    }
                ]
            },
        )

    client1 = _make_ocr_client(bad_checksum_handler)
    r1 = client1.post(
        "/v1/ocr/extract",
        json={"image_base64": _VALID_PNG_B64, "mime_type": "image/png"},
    )
    assert r1.status_code == 200
    assert r1.json()["barcode"] is None
    assert any("barkod" in n.lower() for n in r1.json()["confidence_notes_tr"])

    def lot_number_handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "candidates": [
                    {
                        "content": {
                            "parts": [
                                {
                                    "text": json.dumps(
                                        {
                                            "barcode": "2026122501",  # 10 haneli parti no (GTIN değil)
                                            "ingredients_text": "İnek sütü.",
                                            "trace_statements": [],
                                            "confidence_notes_tr": [],
                                        }
                                    )
                                }
                            ]
                        }
                    }
                ]
            },
        )

    client2 = _make_ocr_client(lot_number_handler)
    r2 = client2.post(
        "/v1/ocr/extract",
        json={"image_base64": _VALID_PNG_B64, "mime_type": "image/png"},
    )
    assert r2.status_code == 200
    assert r2.json()["barcode"] is None


def test_vision_ocr_rejects_invalid_base64_bad_magic_bytes_and_oversized_images() -> None:
    client = _make_ocr_client(
        lambda _req: (_ for _ in ()).throw(AssertionError("Geçersiz görselde Gemini çağrılmamalı!"))
    )

    # 1. Bozuk base64
    r1 = client.post(
        "/v1/ocr/extract",
        json={"image_base64": "%%%NOT_VALID_BASE64%%%" * 5, "mime_type": "image/png"},
    )
    assert r1.status_code == 400
    assert r1.json()["error"]["code"] == "INVALID_IMAGE_BASE64"

    # 2. Geçerli base64 ama görsel değil (plain text magic byte)
    fake_text_b64 = base64.b64encode(b"this is plain text not an image" * 5).decode("ascii")
    r2 = client.post(
        "/v1/ocr/extract",
        json={"image_base64": fake_text_b64, "mime_type": "image/jpeg"},
    )
    assert r2.status_code == 400
    assert r2.json()["error"]["code"] == "UNSUPPORTED_IMAGE_FORMAT"

    # 3. 5 MB üzeri görsel -> 413 IMAGE_TOO_LARGE
    huge_png = b"\x89PNG\r\n\x1a\n" + (b"\x00" * (5 * 1024 * 1024 + 64))
    huge_b64 = base64.b64encode(huge_png).decode("ascii")
    r3 = client.post(
        "/v1/ocr/extract",
        json={"image_base64": huge_b64, "mime_type": "image/png"},
    )
    assert r3.status_code == 413
    assert r3.json()["error"]["code"] == "IMAGE_TOO_LARGE"


def test_vision_ocr_returns_503_with_use_device_ocr_when_disabled_or_failing() -> None:
    disabled_client = _make_ocr_client(gemini_enabled=False, gemini_api_key="")
    r_disabled = disabled_client.post(
        "/v1/ocr/extract",
        json={"image_base64": _VALID_PNG_B64, "mime_type": "image/png"},
    )
    assert r_disabled.status_code == 503
    assert r_disabled.json()["error"]["code"] == "VISION_OCR_UNAVAILABLE"
    assert r_disabled.json()["error"]["suggested_action"] == "USE_DEVICE_OCR"

    attempts = 0

    def failing_handler(_req: httpx.Request) -> httpx.Response:
        nonlocal attempts
        attempts += 1
        return httpx.Response(503, text="temporarily unavailable")

    fail_client = _make_ocr_client(failing_handler)
    r_fail = fail_client.post(
        "/v1/ocr/extract",
        json={"image_base64": _VALID_PNG_B64, "mime_type": "image/png"},
    )
    assert r_fail.status_code == 503
    assert r_fail.json()["error"]["code"] == "VISION_OCR_FAILED"
    assert r_fail.json()["error"]["suggested_action"] == "USE_DEVICE_OCR"
    assert attempts == 2  # 1 kez yeniden denedi


def test_vision_extracted_photos_feed_directly_into_a_vs_b_compare() -> None:
    """Veritabanında olmayan iki ürün fotoğrafı Vision ile okunup doğrudan POST /v1/compare'a gider."""
    responses = [
        {
            "product_name": "Klasik Bisküvi (Foto A)",
            "brand": "Marka X",
            "ingredients_text": "Buğday unu, şeker, bitkisel yağ (palm), kakao tozu, emülgatör (soya lesitini, E322).",
            "trace_statements": [],
            "quantity_value": 100,
            "quantity_unit": "g",
            "nutrition_basis": "per_100g",
            "energy_kcal": 490,
            "fat_g": 22.0,
            "saturated_fat_g": 10.0,
            "carbohydrates_g": 65.0,
            "sugars_g": 32.0,
            "protein_g": 6.0,
            "salt_g": 0.6,
            "confidence_notes_tr": [],
        },
        {
            "product_name": "Hurmalı Bisküvi (Foto B)",
            "brand": "Marka Y",
            "ingredients_text": "Pirinç unu, hurma ezmesi, zeytinyağı, kakao tozu, deniz tuzu.",
            "trace_statements": [],
            "quantity_value": 100,
            "quantity_unit": "g",
            "nutrition_basis": "per_100g",
            "energy_kcal": 410,
            "fat_g": 12.0,
            "saturated_fat_g": 2.0,
            "carbohydrates_g": 64.0,
            "sugars_g": 14.0,
            "protein_g": 7.5,
            "salt_g": 0.3,
            "confidence_notes_tr": [],
        },
    ]
    idx = 0

    def handler(_req: httpx.Request) -> httpx.Response:
        nonlocal idx
        item = responses[idx]
        idx += 1
        return httpx.Response(
            200,
            json={"candidates": [{"content": {"parts": [{"text": json.dumps(item)}]}}]},
        )

    client = _make_ocr_client(handler)
    png_a = base64.b64encode(b"\x89PNG\r\n\x1a\n" + b"A" * 120).decode("ascii")
    png_b = base64.b64encode(b"\x89PNG\r\n\x1a\n" + b"B" * 120).decode("ascii")

    ocr_a = client.post("/v1/ocr/extract", json={"image_base64": png_a, "mime_type": "image/png"}).json()
    ocr_b = client.post("/v1/ocr/extract", json={"image_base64": png_b, "mime_type": "image/png"}).json()

    cmp_resp = client.post(
        "/v1/compare",
        json={
            "product_a": {
                "name": ocr_a["product_name"],
                "brand": ocr_a["brand"],
                "ingredients_text": ocr_a["ingredients_text"],
                "nutrition": ocr_a["nutrition_per_100"],
                "quantity_value": ocr_a["quantity"]["value"],
                "quantity_unit": ocr_a["quantity"]["unit"],
            },
            "product_b": {
                "name": ocr_b["product_name"],
                "brand": ocr_b["brand"],
                "ingredients_text": ocr_b["ingredients_text"],
                "nutrition": ocr_b["nutrition_per_100"],
                "quantity_value": ocr_b["quantity"]["value"],
                "quantity_unit": ocr_b["quantity"]["unit"],
            },
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True}
            ],
        },
    )
    assert cmp_resp.status_code == 200
    cmp_body = cmp_resp.json()
    assert cmp_body["units_compatible"] is True
    assert cmp_body["nutrition_diff_b_minus_a"]["sugars_g"] == -18.0
    assert cmp_body["product_a"]["overall_status"] == "CONFLICT"
    assert cmp_body["product_b"]["overall_status"] == "NO_CONFLICT_FOUND"
    assert "Palm yağı yok" in cmp_body["ingredient_diff_b_vs_a"]["absent_in_candidate_tr"]
    assert "İlave şeker yok" in cmp_body["ingredient_diff_b_vs_a"]["absent_in_candidate_tr"]
