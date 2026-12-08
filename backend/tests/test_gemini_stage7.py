"""Aşama 7: Gemini yapılandırılmış çıktı, dayanak/şema doğrulama, monotonluk,
gizlilik, önbellek ve deterministik moda geri dönüş (fallback) testleri."""

from __future__ import annotations

import json

from fastapi.testclient import TestClient
import httpx

from app.config import Settings
from app.main import create_app
from app.routers.analyses import get_gemini_client
from app.services.gemini_client import GeminiClient


def _gemini_ok_response(payload: dict) -> httpx.Response:
    return httpx.Response(
        200,
        json={
            "candidates": [
                {
                    "content": {
                        "parts": [
                            {"text": json.dumps(payload, ensure_ascii=False)},
                        ]
                    }
                }
            ]
        },
    )


def _make_test_client(
    *,
    gemini_enabled: bool = True,
    gemini_api_key: str = "test-secret-key",
    handler=None,
    max_rpm: int = 15,
) -> TestClient:
    settings = Settings(
        gemini_enabled=gemini_enabled,
        gemini_api_key=gemini_api_key,
        gemini_model="gemini-2.5-flash",
        gemini_max_requests_per_minute=max_rpm,
        gemini_max_daily_requests=100,
    )
    transport = httpx.MockTransport(handler) if handler is not None else None
    gemini_client = GeminiClient(settings, transport=transport)
    app = create_app()
    app.dependency_overrides[get_gemini_client] = lambda: gemini_client
    return TestClient(app)


def test_analysis_works_when_gemini_disabled_or_key_missing() -> None:
    """Gemini kapalıyken veya anahtar yokken analiz deterministik olarak çalışır."""
    client = _make_test_client(gemini_enabled=False, gemini_api_key="")
    resp = client.post(
        "/v1/analyses",
        json={
            "input_type": "label_photo",
            "ingredients_text": "Pirinç unu, gizemli özüt X1, tuz.",
            "text_confirmed_by_user": True,
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ],
        },
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["overall_status"] == "UNCERTAIN"
    assert body["ai"]["status"] == "skipped"
    assert body["ai"]["reason"] == "gemini_disabled"
    assert "gizemli özüt X1" in body["unknown_ingredients"]


def test_gemini_skipped_when_deterministic_parse_complete() -> None:
    """Tüm içerikler deterministik tanındığında Gemini hiç çağrılmaz."""
    call_count = 0

    def handler(_request: httpx.Request) -> httpx.Response:
        nonlocal call_count
        call_count += 1
        return _gemini_ok_response(
            {
                "ingredients": [],
                "trace_statements": [],
                "unreadable_segments": [],
                "detected_language": "tr",
            }
        )

    client = _make_test_client(handler=handler)
    resp = client.post(
        "/v1/analyses",
        json={
            "input_type": "manual",
            "ingredients_text": "Tam pirinç, kakao yağı, deniz tuzu.",
            "text_confirmed_by_user": True,
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ],
        },
    )
    assert resp.status_code == 200
    body = resp.json()
    assert call_count == 0
    assert body["overall_status"] == "NO_CONFLICT_FOUND"
    assert body["ai"]["status"] == "skipped"
    assert body["ai"]["reason"] == "deterministic_parse_complete"


def test_gemini_catches_ocr_corrupted_allergen_and_protects_privacy() -> None:
    """Gemini OCR ile bozulmuş alerjeni yakalayıp riski artırır; kişisel veri gitmez."""
    captured_requests: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        captured_requests.append(request)
        return _gemini_ok_response(
            {
                "ingredients": [
                    {
                        "source_text": "bugd@y unu",
                        "canonical_key": "wheat_flour",
                        "normalized_name_tr": "buğday unu",
                        "e_number": None,
                        "function_category": "grain",
                        "percent": None,
                    }
                ],
                "trace_statements": [],
                "unreadable_segments": [],
                "detected_language": "tr",
            }
        )

    client = _make_test_client(handler=handler)
    resp = client.post(
        "/v1/analyses",
        json={
            "input_type": "label_photo",
            "ingredients_text": "Pirinç unu, bugd@y unu, deniz tuzu.",
            "text_confirmed_by_user": True,
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
                {"custom_term": "kivi_gizli_terim", "kind": "allergy", "warn_traces": True},
            ],
        },
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["ai"]["status"] == "used"
    assert body["ai"]["cached"] is False
    # OCR bozukluğu AI desteğiyle glüten çelişkisine yükseldi
    assert body["overall_status"] == "CONFLICT"
    assert body["restriction_findings"][0]["restriction_code"] == "gluten"
    assert body["restriction_findings"][0]["evidence"][0]["match_method"] == "ai"

    # Gizlilik kontrolü: API anahtarı URL'de değil header'da, özel kısıtlama prompt'ta yok
    assert len(captured_requests) == 1
    req = captured_requests[0]
    assert req.headers.get("x-goog-api-key") == "test-secret-key"
    assert "test-secret-key" not in str(req.url)
    sent_text = req.content.decode("utf-8")
    assert "kivi_gizli_terim" not in sent_text
    assert "bugd@y unu" in sent_text


def test_monotone_rule_ai_cannot_make_unknown_safe_or_remove_conflict() -> None:
    """Monotonluk: AI UNCERTAIN'i NO_CONFLICT_FOUND yapamaz ve CONFLICT'i silemez."""

    # 1. Bilinmeyen maddeyi zararsız bir sözlük anahtarına bağlasa bile sonuç UNCERTAIN kalır
    def harmless_handler(_request: httpx.Request) -> httpx.Response:
        return _gemini_ok_response(
            {
                "ingredients": [
                    {
                        "source_text": "gizemli yag ozutu",
                        "canonical_key": "sunflower_oil",
                        "normalized_name_tr": "ayçiçek yağı",
                        "e_number": None,
                        "function_category": "oil_fat",
                        "percent": None,
                    }
                ],
                "trace_statements": [],
                "unreadable_segments": [],
                "detected_language": "tr",
            }
        )

    client1 = _make_test_client(handler=harmless_handler)
    resp1 = client1.post(
        "/v1/analyses",
        json={
            "input_type": "label_photo",
            "ingredients_text": "Pirinç unu, gizemli yag ozutu, deniz tuzu.",
            "text_confirmed_by_user": True,
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ],
        },
    )
    assert resp1.status_code == 200
    body1 = resp1.json()
    assert body1["ai"]["status"] == "used"
    assert body1["overall_status"] == "UNCERTAIN"
    assert body1["data_quality"]["ingredients"] == "partial"
    ai_items = [i for i in body1["ingredients"] if i["match_method"] == "ai"]
    assert len(ai_items) == 1
    assert ai_items[0]["canonical_key"] == "sunflower_oil"

    # 2. Gemini deterministik alerjeni (Buğday unu) tamamen atlasa bile CONFLICT korunur
    def omit_allergen_handler(_request: httpx.Request) -> httpx.Response:
        return _gemini_ok_response(
            {
                "ingredients": [
                    {
                        "source_text": "bilinmeyen madde Z",
                        "canonical_key": "salt",
                        "normalized_name_tr": "tuz",
                        "e_number": None,
                        "function_category": "salt_mineral",
                        "percent": None,
                    }
                ],
                "trace_statements": [],
                "unreadable_segments": [],
                "detected_language": "tr",
            }
        )

    client2 = _make_test_client(handler=omit_allergen_handler)
    resp2 = client2.post(
        "/v1/analyses",
        json={
            "input_type": "label_photo",
            "ingredients_text": "Buğday unu, bilinmeyen madde Z, tuz.",
            "text_confirmed_by_user": True,
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ],
        },
    )
    assert resp2.status_code == 200
    body2 = resp2.json()
    assert body2["overall_status"] == "CONFLICT"
    assert any(f["restriction_code"] == "gluten" for f in body2["restriction_findings"])


def test_ungrounded_hallucination_and_malformed_schema_rejected() -> None:
    """Dayanaksız uydurma çıktılar ve şema dışı alanlar reddedilir, deterministiğe dönülür."""

    # 1. Tamamen uydurma (girdide geçmeyen yer fıstığı) → reddedilir, failed döner
    def hallucination_handler(_request: httpx.Request) -> httpx.Response:
        return _gemini_ok_response(
            {
                "ingredients": [
                    {
                        "source_text": "yer fıstığı ezmesi",
                        "canonical_key": "peanut",
                        "normalized_name_tr": "yer fıstığı",
                        "e_number": None,
                        "function_category": "nut_seed",
                        "percent": None,
                    }
                ],
                "trace_statements": ["susam içerebilir"],
                "unreadable_segments": [],
                "detected_language": "tr",
            }
        )

    client_hall = _make_test_client(handler=hallucination_handler)
    resp_hall = client_hall.post(
        "/v1/analyses",
        json={
            "input_type": "label_photo",
            "ingredients_text": "Pirinç unu, bilinmeyen lif A1, tuz.",
            "text_confirmed_by_user": True,
            "restrictions": [
                {"restriction_code": "peanut", "kind": "allergy", "warn_traces": True},
                {"restriction_code": "sesame", "kind": "allergy", "warn_traces": True},
            ],
        },
    )
    assert resp_hall.status_code == 200
    b_hall = resp_hall.json()
    assert b_hall["ai"]["status"] == "failed"
    assert b_hall["ai"]["reason"] == "gemini_ungrounded_output"
    assert b_hall["restriction_findings"] == []
    assert b_hall["overall_status"] == "UNCERTAIN"

    # 2. Şema dışı 'is_safe' alanı veya geçersiz enum → Pydantic reddeder
    def extra_field_handler(_request: httpx.Request) -> httpx.Response:
        return _gemini_ok_response(
            {
                "ingredients": [],
                "trace_statements": [],
                "unreadable_segments": [],
                "detected_language": "tr",
                "is_safe": True,
            }
        )

    client_schema = _make_test_client(handler=extra_field_handler)
    resp_schema = client_schema.post(
        "/v1/analyses",
        json={
            "input_type": "manual",
            "ingredients_text": "Pirinç unu, gizemli toz, tuz.",
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ],
        },
    )
    assert resp_schema.status_code == 200
    assert resp_schema.json()["ai"]["status"] == "failed"
    assert resp_schema.json()["ai"]["reason"] == "gemini_schema_validation_failed"

    # 3. Bozuk JSON metni → deterministik moda temiz dönüş
    def broken_json_handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "candidates": [
                    {"content": {"parts": [{"text": "{bozuk json!!!"}]}}
                ]
            },
        )

    client_broken = _make_test_client(handler=broken_json_handler)
    resp_broken = client_broken.post(
        "/v1/analyses",
        json={
            "input_type": "manual",
            "ingredients_text": "Pirinç unu, gizemli toz, tuz.",
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ],
        },
    )
    assert resp_broken.status_code == 200
    assert resp_broken.json()["ai"]["status"] == "failed"
    assert resp_broken.json()["ai"]["reason"] == "gemini_malformed_json"


def test_gemini_retry_cache_and_rate_limit_fallback() -> None:
    """503 sonrası 1 yeniden deneme, metin hash önbelleği ve hız sınırı geri dönüşü."""
    attempts = 0

    def flaky_then_ok_handler(_request: httpx.Request) -> httpx.Response:
        nonlocal attempts
        attempts += 1
        if attempts == 1:
            return httpx.Response(503, json={"error": {"message": "overloaded"}})
        return _gemini_ok_response(
            {
                "ingredients": [
                    {
                        "source_text": "ozel yag",
                        "canonical_key": "sunflower_oil",
                        "normalized_name_tr": "ayçiçek yağı",
                        "e_number": None,
                        "function_category": "oil_fat",
                        "percent": None,
                    }
                ],
                "trace_statements": [],
                "unreadable_segments": [],
                "detected_language": "tr",
            }
        )

    client = _make_test_client(handler=flaky_then_ok_handler, max_rpm=1)

    # 1. İlk çağrı: 1. deneme 503 → 2. deneme 200 başarılı
    r1 = client.post(
        "/v1/analyses",
        json={
            "input_type": "manual",
            "ingredients_text": "Pirinç unu, ozel yag, tuz.",
            "restrictions": [],
        },
    )
    assert r1.status_code == 200
    assert attempts == 2
    assert r1.json()["ai"]["status"] == "used"
    assert r1.json()["ai"]["cached"] is False

    # 2. Aynı metin tekrar: önbellekten döner (Gemini'ye ek istek atmaz, kotayı tüketmez)
    r2 = client.post(
        "/v1/analyses",
        json={
            "input_type": "manual",
            "ingredients_text": "  Pirinç   unu, ozel yag, tuz.  ",
            "restrictions": [],
        },
    )
    assert r2.status_code == 200
    assert attempts == 2
    assert r2.json()["ai"]["status"] == "used"
    assert r2.json()["ai"]["cached"] is True
    assert r2.json()["ai"]["reason"] == "gemini_cache_hit"

    # 3. Farklı metin ama max_rpm=1 doldu → hız sınırı geri dönüşü (HTTP 200 deterministik)
    r3 = client.post(
        "/v1/analyses",
        json={
            "input_type": "manual",
            "ingredients_text": "Pirinç unu, baska bilinmeyen X, tuz.",
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ],
        },
    )
    assert r3.status_code == 200
    assert attempts == 2
    assert r3.json()["ai"]["status"] == "failed"
    assert r3.json()["ai"]["reason"] == "gemini_rate_limited"
    assert r3.json()["overall_status"] == "UNCERTAIN"


def test_gemini_timeout_retries_once_and_falls_back_cleanly() -> None:
    """Zaman aşımında 1 kez yeniden dener; yine başarısızsa deterministik sonuç döner."""
    attempts = 0

    def timeout_handler(request: httpx.Request) -> httpx.Response:
        nonlocal attempts
        attempts += 1
        raise httpx.ReadTimeout("timeout", request=request)

    client = _make_test_client(handler=timeout_handler)
    resp = client.post(
        "/v1/analyses",
        json={
            "input_type": "label_photo",
            "ingredients_text": "Buğday unu, bilinmeyen katkı Q7, tuz.",
            "text_confirmed_by_user": True,
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
            ],
        },
    )
    assert resp.status_code == 200
    assert attempts == 2
    body = resp.json()
    assert body["ai"]["status"] == "failed"
    assert body["ai"]["reason"] == "gemini_timeout"
    assert body["overall_status"] == "CONFLICT"


def test_gemini_3_uses_low_thinking_level_without_zero_temperature() -> None:
    """Gemini 3+ modellerinde temperature=0.0 gönderilmez ve thinkingLevel='LOW' seçilir."""
    captured_payloads: list[dict] = []

    def handler(request: httpx.Request) -> httpx.Response:
        captured_payloads.append(json.loads(request.content.decode("utf-8")))
        return _gemini_ok_response(
            {
                "ingredients": [
                    {
                        "source_text": "bugd@y unu",
                        "canonical_key": "wheat_flour",
                        "normalized_name_tr": "buğday unu",
                        "e_number": None,
                        "function_category": "grain",
                        "percent": None,
                    }
                ],
                "trace_statements": [],
                "unreadable_segments": [],
                "detected_language": "tr",
            }
        )

    settings = Settings(
        gemini_enabled=True,
        gemini_api_key="test-secret-key",
        gemini_model="gemini-3.5-flash-lite",
    )
    gemini_client = GeminiClient(settings, transport=httpx.MockTransport(handler))
    app = create_app()
    app.dependency_overrides[get_gemini_client] = lambda: gemini_client
    client = TestClient(app)

    resp = client.post(
        "/v1/analyses",
        json={
            "input_type": "manual",
            "ingredients_text": "Pirinç unu, bugd@y unu, tuz.",
            "restrictions": [],
        },
    )
    assert resp.status_code == 200
    assert resp.json()["ai"]["status"] == "used"
    gen_cfg = captured_payloads[0]["generationConfig"]
    assert "temperature" not in gen_cfg
    assert gen_cfg["thinkingConfig"] == {"thinkingLevel": "LOW"}
