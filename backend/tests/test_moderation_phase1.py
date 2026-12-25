"""Faz 1: Eksik ürün moderasyon kuyruğu (`product_submissions`), deterministik +
Gemini ön-kontrol ve yönetici `approve / reject` güvenlik testleri."""

from __future__ import annotations

import asyncio
import json

import httpx
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.routers.products import get_off_client, get_submission_gemini_client
from app.services.gemini_client import GeminiClient
from app.services.off_client import OpenFoodFactsClient
from app.services.product_store import ProductCatalogStore, get_product_store
from app.services.submission_store import SubmissionStore, get_submission_store
from app.services.supabase_db import SupabaseDatabaseClient

_ADMIN_KEY = "super-secret-foodwise-admin-key"


def _make_moderation_client(
    *,
    admin_api_key: str = _ADMIN_KEY,
    gemini_handler=None,
) -> tuple[TestClient, ProductCatalogStore, SubmissionStore]:
    settings = Settings(
        admin_api_key=admin_api_key,
        gemini_enabled=gemini_handler is not None,
        gemini_api_key="fake-gemini-key" if gemini_handler is not None else "",
        api_rate_limit_per_minute=0,
    )
    off_client = OpenFoodFactsClient(
        settings,
        transport=httpx.MockTransport(
            lambda _req: httpx.Response(200, json={"status": 0})
        ),
    )
    gemini_client = GeminiClient(
        settings,
        transport=(
            httpx.MockTransport(gemini_handler) if gemini_handler is not None else None
        ),
    )
    store = ProductCatalogStore(supabase_db=None, include_brand_csv=True)
    sub_store = SubmissionStore(supabase_db=None)
    app = create_app(settings_override=settings)
    app.dependency_overrides[get_off_client] = lambda: off_client
    app.dependency_overrides[get_product_store] = lambda: store
    app.dependency_overrides[get_submission_store] = lambda: sub_store
    app.dependency_overrides[get_submission_gemini_client] = lambda: gemini_client
    return TestClient(app), store, sub_store


def _valid_payload(barcode: str = "8699555000001") -> dict:
    return {
        "barcode": barcode,
        "name": "Doğal Bademli Yulaf Bar 45 g",
        "brand": "Test Fırın",
        "category_tag": "en:biscuits",
        "quantity_value": 45,
        "quantity_unit": "g",
        "ingredients_text": "Hurma ezmesi, pirinç unu, kakao tozu, deniz tuzu.",
        "energy_kcal": 360,
        "fat_g": 6.0,
        "saturated_fat_g": 1.2,
        "carbohydrates_g": 68.0,
        "sugars_g": 28.0,
        "fiber_g": 7.5,
        "protein_g": 8.0,
        "salt_g": 0.2,
    }


def test_submission_stays_pending_and_never_pollutes_live_catalog_before_approval() -> None:
    """Kullanıcı gönderimi pending olur; onaylanmadan diğer kullanıcılara görünmez."""
    client, _, _ = _make_moderation_client()

    resp = client.post("/v1/products", json=_valid_payload("8699555000001"))
    assert resp.status_code == 200
    body = resp.json()
    assert body["moderation_status"] == "pending"
    assert body["submission_id"]
    assert body["product"]["source"]["verification"] == "unverified"
    assert body["precheck"]["recommendation"] == "ready_for_review"
    assert body["precheck"]["is_macro_consistent"] is True

    # Onaylanmadığı için canlı katalogda bulunmamalı (mock OFF 404 döner)
    get_resp = client.get("/v1/products/8699555000001")
    assert get_resp.status_code == 404

    # Alternatif havuzuna da girmemiş olmalı
    alt_resp = client.post(
        "/v1/alternatives?limit=20",
        json={"category_tag": "en:biscuits", "restrictions": []},
    )
    assert alt_resp.status_code == 200
    barcodes = {a["barcode"] for a in alt_resp.json()["alternatives"]}
    assert "8699555000001" not in barcodes


def test_admin_endpoints_fail_closed_when_key_missing_or_wrong() -> None:
    """ADMIN_API_KEY boşsa 503, yanlış/eksik X-Admin-Key ile 403 döner."""
    unconfigured_client, _, _ = _make_moderation_client(admin_api_key="")
    res_503 = unconfigured_client.get(
        "/v1/admin/submissions",
        headers={"X-Admin-Key": "anything"},
    )
    assert res_503.status_code == 503
    assert res_503.json()["error"]["code"] == "ADMIN_NOT_CONFIGURED"

    client, _, _ = _make_moderation_client(admin_api_key=_ADMIN_KEY)
    assert client.get("/v1/admin/submissions").status_code == 403
    assert (
        client.get(
            "/v1/admin/submissions",
            headers={"X-Admin-Key": "wrong-key"},
        ).status_code
        == 403
    )

    ok_resp = client.get(
        "/v1/admin/submissions",
        headers={"X-Admin-Key": _ADMIN_KEY},
    )
    assert ok_resp.status_code == 200
    assert ok_resp.headers.get("cache-control") == "no-store"
    assert ok_resp.json()["total"] == 0


def test_precheck_flags_inconsistent_macros_calories_and_unknown_ingredients() -> None:
    """Ön-kontrol motoru makro/kalori tutarsızlıklarını ve tanınmayan içerikleri yakalar."""
    client, _, _ = _make_moderation_client()
    bad_payload = _valid_payload("8699555000002")
    bad_payload.update(
        {
            "ingredients_text": "Buğday unu, Xylotrin-99, şeker.",
            "energy_kcal": 40,  # 40 g yağ = ~360 kcal; 40 kcal imkânsız!
            "fat_g": 40.0,
            "saturated_fat_g": 45.0,  # doymuş yağ > toplam yağ
            "carbohydrates_g": 50.0,
            "sugars_g": 55.0,  # şeker > karbonhidrat
            "protein_g": 20.0,  # toplam 110 g > 105 g
        }
    )

    resp = client.post("/v1/products", json=bad_payload)
    assert resp.status_code == 200
    precheck = resp.json()["precheck"]
    assert precheck["recommendation"] == "needs_attention"
    assert precheck["is_macro_consistent"] is False
    warnings_joined = "\n".join(precheck["warnings_tr"])
    assert "Doymuş yağ" in warnings_joined
    assert "Şeker" in warnings_joined
    assert "100 g sınırını aşıyor" in warnings_joined
    assert "Enerji tutarsız" in warnings_joined
    assert any("Xylotrin-99" in u for u in precheck["unknown_ingredients"])
    assert any("Glüten" in a for a in precheck["detected_allergens"])


def test_precheck_runs_optional_gemini_review_and_handles_failure_gracefully() -> None:
    """İsteğe bağlı Gemini ön-kontrolü çalışır; hata verse de gönderimi bozmaz."""
    captured_body = {}

    def ok_gemini(request: httpx.Request) -> httpx.Response:
        nonlocal captured_body
        captured_body = json.loads(request.content.decode("utf-8"))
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
                                            "summary_tr": "İçerik ve besin değerleri bisküvi kategorisiyle uyumlu görünüyor.",
                                            "flags": [],
                                        }
                                    )
                                }
                            ]
                        }
                    }
                ]
            },
        )

    client, _, _ = _make_moderation_client(gemini_handler=ok_gemini)
    resp = client.post("/v1/products", json=_valid_payload("8699555000003"))
    assert resp.status_code == 200
    precheck = resp.json()["precheck"]
    assert precheck["ai_status"] == "used"
    assert "uyumlu" in (precheck["ai_summary_tr"] or "")
    # Gizlilik denetimi: Gemini isteğinde kısıtlama / kullanıcı verisi yok
    assert "restrictions" not in json.dumps(captured_body)

    # Gemini 503 verirse bile kullanıcı gönderimi başarılı olmalı
    fail_client, _, _ = _make_moderation_client(
        gemini_handler=lambda _req: httpx.Response(503, text="overloaded")
    )
    fail_resp = fail_client.post("/v1/products", json=_valid_payload("8699555000004"))
    assert fail_resp.status_code == 200
    assert fail_resp.json()["moderation_status"] == "pending"
    assert fail_resp.json()["precheck"]["ai_status"] == "failed"


def test_approve_promotes_and_reject_blocks_and_double_review_returns_409() -> None:
    """Onaylanan ürün curated olur, reddedilen kataloğa girmez, çift işlem 409 döner."""
    client, _, _ = _make_moderation_client()
    headers = {"X-Admin-Key": _ADMIN_KEY}

    # İki gönderim oluştur
    s1 = client.post("/v1/products", json=_valid_payload("8699555000011")).json()
    s2 = client.post("/v1/products", json=_valid_payload("8699555000012")).json()

    list_pending = client.get("/v1/admin/submissions?status=pending", headers=headers)
    assert list_pending.status_code == 200
    assert list_pending.json()["total"] == 2

    # 1) Onayla
    app_resp = client.post(
        f"/v1/admin/submissions/{s1['submission_id']}/approve",
        headers=headers,
        json={"reviewer_note": "Etiketle doğrulandı."},
    )
    assert app_resp.status_code == 200
    assert app_resp.json()["submission"]["status"] == "approved"
    assert app_resp.json()["promoted_product"]["source"]["verification"] == "curated"

    # Canlı katalogda artık görünmeli
    live_prod = client.get("/v1/products/8699555000011")
    assert live_prod.status_code == 200
    assert live_prod.json()["source"]["verification"] == "curated"

    # Tekrar onaylama / reddetme 409 dönmeli
    again = client.post(
        f"/v1/admin/submissions/{s1['submission_id']}/approve",
        headers=headers,
    )
    assert again.status_code == 409
    assert again.json()["error"]["code"] == "SUBMISSION_ALREADY_REVIEWED"

    # 2) Reddet
    rej_resp = client.post(
        f"/v1/admin/submissions/{s2['submission_id']}/reject",
        headers=headers,
        json={"reviewer_note": "Yanlış besin değerleri."},
    )
    assert rej_resp.status_code == 200
    assert rej_resp.json()["submission"]["status"] == "rejected"
    assert rej_resp.json()["promoted_product"] is None

    # Reddedilen ürün canlı kataloğa ASLA girmemeli
    assert client.get("/v1/products/8699555000012").status_code == 404

    # Pending kuyruğu artık boş olmalı
    list_after = client.get("/v1/admin/submissions?status=pending", headers=headers)
    assert list_after.json()["total"] == 0


def test_supabase_submission_methods_reject_invalid_uuid_filter_injection() -> None:
    """Geçersiz UUID sorguları PostgREST'e ulaşmadan reddedilir."""
    db = SupabaseDatabaseClient(
        Settings(
            supabase_url="https://example.supabase.co",
            supabase_secret_key="sb_secret_test",
        ),
        transport=httpx.MockTransport(
            lambda _req: (_ for _ in ()).throw(AssertionError("Ağa çıkılmamalı!"))
        ),
    )
    assert asyncio.run(db.get_product_submission("not-a-uuid,or(status.eq.approved)")) is None
    assert (
        asyncio.run(
            db.update_product_submission_status(
                submission_id="bad-id",
                status="approved",
                reviewer_note=None,
                reviewed_at="2026-12-25T00:00:00Z",
            )
        )
        is None
    )


def test_admin_web_panel_serves_safe_html_without_leaking_secrets() -> None:
    """GET /admin XSS/önbellek güvenli HTML döner ve asla ADMIN_API_KEY sızdırmaz."""
    client, _, _ = _make_moderation_client(admin_api_key=_ADMIN_KEY)
    resp = client.get("/admin")
    assert resp.status_code == 200
    assert "text/html" in resp.headers.get("content-type", "")
    assert resp.headers.get("cache-control") == "no-store"
    assert resp.headers.get("x-frame-options") == "DENY"
    assert _ADMIN_KEY not in resp.text
    assert "FoodWise" in resp.text
    assert "/v1/admin/submissions" in resp.text

