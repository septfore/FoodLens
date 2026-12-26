"""Faz 4: Supabase Auth JWT doğrulama, sunucu taraflı haftalık kota,
RevenueCat webhook yaşam döngüsü, Restore Purchases ve kalıcı hesap silme testleri."""

from __future__ import annotations

import base64
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import time

from fastapi.testclient import TestClient
import httpx
import jwt

from app.config import Settings
from app.main import create_app
from app.routers.ocr import get_vision_gemini_client
from app.services.auth_verifier import SupabaseAuthVerifier
from app.services.gemini_client import GeminiClient
from app.services.quota_service import QuotaService

REPO_ROOT = Path(__file__).resolve().parents[2]
_JWT_SECRET = "test-super-secret-supabase-jwt-key-32bytes!!"
_WEBHOOK_SECRET = "Bearer rc_webhook_test_secret_12345"
_USER_ID = "11111111-2222-3333-4444-555555555555"
_USER_ID_2 = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"


def _make_jwt(
    user_id: str = _USER_ID,
    *,
    exp_offset_seconds: int = 3600,
    secret: str = _JWT_SECRET,
) -> str:
    now = int(time.time())
    payload = {
        "sub": user_id,
        "aud": "authenticated",
        "email": "apple-user@privaterelay.appleid.com",
        "app_metadata": {"provider": "apple"},
        "iat": now,
        "exp": now + exp_offset_seconds,
    }
    return jwt.encode(payload, secret, algorithm="HS256")


def _png_b64(seed: bytes) -> str:
    raw = b"\x89PNG\r\n\x1a\n" + (seed * 32)
    return base64.b64encode(raw).decode("ascii")


def _build_test_client(
    *,
    clock_box: list[datetime] | None = None,
    webhook_secret: str = _WEBHOOK_SECRET,
    rc_api_key: str = "",
    rc_handler=None,
    auth_handler=None,
    supabase_url: str = "",
    supabase_secret_key: str = "",
) -> TestClient:
    current_clock = clock_box or [datetime(2026, 12, 23, 10, 0, tzinfo=timezone.utc)]
    settings = Settings(
        gemini_enabled=True,
        gemini_api_key="fake-vision-key",
        api_rate_limit_per_minute=0,
        supabase_url=supabase_url,
        supabase_secret_key=supabase_secret_key,
        supabase_jwt_secret=_JWT_SECRET,
        quota_enforcement_enabled=True,
        free_weekly_smart_limit=3,
        guest_weekly_smart_limit=3,
        revenuecat_webhook_auth_header=webhook_secret,
        revenuecat_secret_api_key=rc_api_key,
        revenuecat_entitlement_id="pro",
    )

    def gemini_handler(_req: httpx.Request) -> httpx.Response:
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
                                            "product_name": "Örnek Ürün",
                                            "ingredients_text": "Pirinç unu, tuz.",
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

    app = create_app(settings_override=settings)
    app.state.auth_verifier = SupabaseAuthVerifier(
        settings,
        transport=(
            httpx.MockTransport(auth_handler) if auth_handler is not None else None
        ),
    )
    app.state.quota_service = QuotaService(
        settings,
        supabase_db=None,
        revenuecat_transport=(
            httpx.MockTransport(rc_handler) if rc_handler is not None else None
        ),
        clock=lambda: current_clock[0],
    )
    gemini_client = GeminiClient(settings, transport=httpx.MockTransport(gemini_handler))
    app.dependency_overrides[get_vision_gemini_client] = lambda: gemini_client
    return TestClient(app)


def _compare_payload() -> dict:
    return {
        "product_a": {
            "name": "Ürün A",
            "ingredients_text": "Buğday unu, şeker.",
            "quantity_unit": "g",
        },
        "product_b": {
            "name": "Ürün B",
            "ingredients_text": "Pirinç unu, tuz.",
            "quantity_unit": "g",
        },
        "restrictions": [],
    }


def test_guest_weekly_quota_blocks_fourth_smart_action_but_keeps_analyses_free() -> None:
    client = _build_test_client()
    guest_headers = {"X-Guest-Id": "guest_device_install_0001"}

    status0 = client.get("/v1/me/entitlement", headers=guest_headers)
    assert status0.status_code == 200
    assert status0.headers.get("cache-control") == "no-store"
    body0 = status0.json()
    assert body0["plan"] == "free"
    assert body0["is_pro"] is False
    assert body0["is_authenticated"] is False
    assert body0["quota"]["weekly_limit"] == 3
    assert body0["quota"]["remaining_this_week"] == 3

    # 1. ve 2. akıllı işlem: Vision OCR
    r1 = client.post(
        "/v1/ocr/extract",
        headers=guest_headers,
        json={"image_base64": _png_b64(b"img1"), "mime_type": "image/png"},
    )
    assert r1.status_code == 200

    # Aynı görselin önbellekten dönen tekrarı ek kota HARCAMAMALI
    r1_cached = client.post(
        "/v1/ocr/extract",
        headers=guest_headers,
        json={"image_base64": _png_b64(b"img1"), "mime_type": "image/png"},
    )
    assert r1_cached.status_code == 200
    assert r1_cached.json()["cached"] is True

    r2 = client.post(
        "/v1/ocr/extract",
        headers=guest_headers,
        json={"image_base64": _png_b64(b"img2"), "mime_type": "image/png"},
    )
    assert r2.status_code == 200

    # 3. akıllı işlem: A vs B karşılaştırma
    r3 = client.post("/v1/compare", headers=guest_headers, json=_compare_payload())
    assert r3.status_code == 200

    # 4. akıllı işlem: 402 WEEKLY_QUOTA_EXCEEDED + OPEN_PAYWALL
    r4 = client.post("/v1/compare", headers=guest_headers, json=_compare_payload())
    assert r4.status_code == 402
    assert r4.json()["error"]["code"] == "WEEKLY_QUOTA_EXCEEDED"
    assert r4.json()["error"]["suggested_action"] == "OPEN_PAYWALL"

    r4_ocr = client.post(
        "/v1/ocr/extract",
        headers=guest_headers,
        json={"image_base64": _png_b64(b"img3"), "mime_type": "image/png"},
    )
    assert r4_ocr.status_code == 402
    assert r4_ocr.json()["error"]["code"] == "WEEKLY_QUOTA_EXCEEDED"

    # Standart metin/barkod analizi her zaman ücretsiz ve sınırsız kalır
    free_analysis = client.post(
        "/v1/analyses",
        headers=guest_headers,
        json={
            "input_type": "manual",
            "ingredients_text": "Pirinç unu, tuz.",
            "restrictions": [],
        },
    )
    assert free_analysis.status_code == 200


def test_authenticated_user_quota_survives_reinstall_and_resets_next_iso_week() -> None:
    # 2026-12-23 Çarşamba (2026-W52)
    clock_box = [datetime(2026, 12, 23, 12, 0, tzinfo=timezone.utc)]
    client = _build_test_client(clock_box=clock_box)
    token = _make_jwt(_USER_ID)
    auth_headers_install_1 = {
        "Authorization": f"Bearer {token}",
        "X-Guest-Id": "old_install_id_1111",
    }

    for _ in range(3):
        resp = client.post(
            "/v1/compare",
            headers=auth_headers_install_1,
            json=_compare_payload(),
        )
        assert resp.status_code == 200

    # Uygulamayı silip yeniden yüklemeyi simüle et (yeni X-Guest-Id ama aynı Apple/Supabase hesabı)
    auth_headers_install_2 = {
        "Authorization": f"Bearer {token}",
        "X-Guest-Id": "brand_new_reinstalled_id_9999",
    }
    blocked = client.post(
        "/v1/compare",
        headers=auth_headers_install_2,
        json=_compare_payload(),
    )
    assert blocked.status_code == 402
    assert blocked.json()["error"]["code"] == "WEEKLY_QUOTA_EXCEEDED"

    # Sonraki hafta (2026-12-28 Pazartesi -> yeni ISO hafta) kota otomatik yenilenir
    clock_box[0] = datetime(2026, 12, 28, 0, 5, tzinfo=timezone.utc)
    ent_next_week = client.get("/v1/me/entitlement", headers=auth_headers_install_2)
    assert ent_next_week.status_code == 200
    assert ent_next_week.json()["quota"]["used_this_week"] == 0
    assert ent_next_week.json()["quota"]["remaining_this_week"] == 3

    allowed_next_week = client.post(
        "/v1/compare",
        headers=auth_headers_install_2,
        json=_compare_payload(),
    )
    assert allowed_next_week.status_code == 200


def test_revenuecat_webhook_lifecycle_auth_idempotency_and_pro_unlock() -> None:
    clock_box = [datetime(2026, 12, 26, 12, 0, tzinfo=timezone.utc)]
    client = _build_test_client(clock_box=clock_box)
    token = _make_jwt(_USER_ID)
    user_headers = {"Authorization": f"Bearer {token}"}

    # Yanlış webhook anahtarı -> 401
    bad_auth = client.post(
        "/v1/webhooks/revenuecat",
        headers={"Authorization": "Bearer wrong-secret"},
        json={"event": {"id": "evt_bad", "type": "TEST", "app_user_id": _USER_ID}},
    )
    assert bad_auth.status_code == 401

    # Önce ücretsiz 3 hakkı tüket -> 4. istek 402 döner
    for _ in range(3):
        assert client.post("/v1/compare", headers=user_headers, json=_compare_payload()).status_code == 200
    assert client.post("/v1/compare", headers=user_headers, json=_compare_payload()).status_code == 402

    # RevenueCat INITIAL_PURCHASE webhook'u -> Pro açılır
    future_ms = int((clock_box[0] + timedelta(days=30)).timestamp() * 1000)
    purchase_payload = {
        "api_version": "1.0",
        "event": {
            "id": "evt_purchase_001",
            "type": "INITIAL_PURCHASE",
            "app_user_id": _USER_ID,
            "entitlement_ids": ["pro"],
            "product_id": "foodwise_pro_monthly",
            "store": "APP_STORE",
            "expiration_at_ms": future_ms,
        },
    }
    wh1 = client.post(
        "/v1/webhooks/revenuecat",
        headers={"Authorization": _WEBHOOK_SECRET},
        json=purchase_payload,
    )
    assert wh1.status_code == 200
    assert wh1.json()["already_processed"] is False
    assert wh1.json()["updated_user_ids"] == [_USER_ID]

    # Aynı event.id tekrarı idempotent olmalı
    wh1_dup = client.post(
        "/v1/webhooks/revenuecat",
        headers={"Authorization": _WEBHOOK_SECRET},
        json=purchase_payload,
    )
    assert wh1_dup.status_code == 200
    assert wh1_dup.json()["already_processed"] is True

    # Artık Pro kullanıcı sınırsız karşılaştırma ve Vision OCR yapabilir
    ent_pro = client.get("/v1/me/entitlement", headers=user_headers).json()
    assert ent_pro["plan"] == "pro"
    assert ent_pro["is_pro"] is True
    assert ent_pro["will_renew"] is True
    assert ent_pro["quota"]["is_unlimited"] is True
    assert client.post("/v1/compare", headers=user_headers, json=_compare_payload()).status_code == 200
    assert client.post("/v1/compare", headers=user_headers, json=_compare_payload()).status_code == 200

    # CANCELLATION dönem sonuna kadar Pro bırakır, will_renew=False yapar
    wh_cancel = client.post(
        "/v1/webhooks/revenuecat",
        headers={"Authorization": _WEBHOOK_SECRET},
        json={
            "event": {
                "id": "evt_cancel_002",
                "type": "CANCELLATION",
                "app_user_id": _USER_ID,
                "entitlement_ids": ["pro"],
                "product_id": "foodwise_pro_monthly",
                "store": "APP_STORE",
                "expiration_at_ms": future_ms,
            }
        },
    )
    assert wh_cancel.status_code == 200
    ent_cancelled = client.get("/v1/me/entitlement", headers=user_headers).json()
    assert ent_cancelled["is_pro"] is True
    assert ent_cancelled["subscription_status"] == "cancelled"
    assert ent_cancelled["will_renew"] is False

    # EXPIRATION kullanıcıyı ücretsiz plana düşürür
    wh_exp = client.post(
        "/v1/webhooks/revenuecat",
        headers={"Authorization": _WEBHOOK_SECRET},
        json={
            "event": {
                "id": "evt_expire_003",
                "type": "EXPIRATION",
                "app_user_id": _USER_ID,
                "entitlement_ids": ["pro"],
                "product_id": "foodwise_pro_monthly",
                "store": "APP_STORE",
            }
        },
    )
    assert wh_exp.status_code == 200
    ent_expired = client.get("/v1/me/entitlement", headers=user_headers).json()
    assert ent_expired["plan"] == "free"
    assert ent_expired["is_pro"] is False
    assert ent_expired["subscription_status"] == "expired"
    assert client.post("/v1/compare", headers=user_headers, json=_compare_payload()).status_code == 402


def test_webhook_returns_503_when_secret_not_configured() -> None:
    client = _build_test_client(webhook_secret="")
    resp = client.post(
        "/v1/webhooks/revenuecat",
        headers={"Authorization": "Bearer anything"},
        json={"event": {"id": "evt_1", "type": "TEST", "app_user_id": _USER_ID}},
    )
    assert resp.status_code == 503
    assert resp.json()["error"]["code"] == "WEBHOOK_NOT_CONFIGURED"


def test_restore_purchases_syncs_from_revenuecat_rest_api() -> None:
    clock_box = [datetime(2026, 12, 26, 12, 0, tzinfo=timezone.utc)]
    expires_iso = (clock_box[0] + timedelta(days=365)).isoformat().replace("+00:00", "Z")

    def rc_handler(request: httpx.Request) -> httpx.Response:
        assert request.url.path == f"/v1/subscribers/{_USER_ID}"
        assert request.headers.get("authorization") == "Bearer sk_test_rc_key"
        return httpx.Response(
            200,
            json={
                "subscriber": {
                    "entitlements": {
                        "pro": {
                            "expires_date": expires_iso,
                            "product_identifier": "foodwise_pro_yearly",
                        }
                    },
                    "subscriptions": {
                        "foodwise_pro_yearly": {
                            "store": "app_store",
                            "unsubscribe_detected_at": None,
                        }
                    },
                }
            },
        )

    client = _build_test_client(
        clock_box=clock_box,
        rc_api_key="sk_test_rc_key",
        rc_handler=rc_handler,
    )
    # Misafir restore çağıramaz -> 401
    assert client.post("/v1/me/restore").status_code == 401

    token = _make_jwt(_USER_ID)
    resp = client.post(
        "/v1/me/restore",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["restored"] is True
    assert body["source"] == "revenuecat_api"
    assert body["entitlement"]["is_pro"] is True
    assert body["entitlement"]["product_id"] == "foodwise_pro_yearly"


def test_account_deletion_removes_auth_user_and_entitlement_data() -> None:
    deleted_paths: list[str] = []

    def auth_handler(request: httpx.Request) -> httpx.Response:
        deleted_paths.append(f"{request.method} {request.url.path}")
        return httpx.Response(200, json={})

    client = _build_test_client(
        supabase_url="https://demo.supabase.co",
        supabase_secret_key="sb_secret_test_key",
        auth_handler=auth_handler,
    )

    # Misafir hesap silemez -> 401
    assert client.delete("/v1/me/account").status_code == 401

    token = _make_jwt(_USER_ID)
    headers = {"Authorization": f"Bearer {token}"}
    assert client.post("/v1/compare", headers=headers, json=_compare_payload()).status_code == 200

    del_resp = client.delete("/v1/me/account", headers=headers)
    assert del_resp.status_code == 200
    body = del_resp.json()
    assert body["deleted"] is True
    assert body["user_id"] == _USER_ID
    assert body["auth_user_deleted"] is True
    assert body["entitlement_data_deleted"] is True
    assert f"DELETE /auth/v1/admin/users/{_USER_ID}" in deleted_paths


def test_expired_or_tampered_jwt_is_rejected_with_401() -> None:
    client = _build_test_client()

    expired = _make_jwt(_USER_ID, exp_offset_seconds=-60)
    r_exp = client.get(
        "/v1/me/entitlement",
        headers={"Authorization": f"Bearer {expired}"},
    )
    assert r_exp.status_code == 401
    assert r_exp.json()["error"]["code"] == "AUTH_TOKEN_EXPIRED"

    tampered = _make_jwt(_USER_ID, secret="completely-wrong-signing-key-32bytes!")
    r_bad = client.get(
        "/v1/me/entitlement",
        headers={"Authorization": f"Bearer {tampered}"},
    )
    assert r_bad.status_code == 401
    assert r_bad.json()["error"]["code"] == "AUTH_INVALID_TOKEN"


def test_migration_004_enables_rls_and_stores_zero_health_data() -> None:
    sql = (
        REPO_ROOT / "database" / "migrations" / "004_usage_and_entitlements.sql"
    ).read_text(encoding="utf-8")
    lower = sql.lower()

    assert "create table if not exists public.user_entitlements" in lower
    assert "create table if not exists public.weekly_usage" in lower
    assert "create table if not exists public.revenuecat_webhook_events" in lower
    assert "alter table public.user_entitlements enable row level security" in lower
    assert "alter table public.weekly_usage enable row level security" in lower
    assert "alter table public.revenuecat_webhook_events enable row level security" in lower
    # Kişisel sağlık/alerji verisi tablo sütunu olarak asla yer almamalı
    for forbidden_col in ("allergen", "restriction_code", "profile_photo", "disease"):
        assert forbidden_col not in lower
