"""Aşama 4: ES256 JWKS JWT doğrulama, KVKK açık rıza, kullanıcı izolasyonu ve hesap silme testleri."""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
import json
from typing import Any

from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient
import httpx
import jwt

from app.auth import SupabaseJwtVerifier, get_jwt_verifier
from app.config import Settings
from app.main import create_app
from app.services.supabase_db import SupabaseDatabaseClient, get_supabase_db

_TEST_SUPABASE_URL = "https://ornek.supabase.co"
_TEST_KID = "test-ec-key-1"


def _generate_ec_keypair():
    private_key = ec.generate_private_key(ec.SECP256R1())
    jwk_str = jwt.algorithms.ECAlgorithm.to_jwk(private_key.public_key())
    jwk_dict = json.loads(jwk_str)
    jwk_dict["kid"] = _TEST_KID
    jwk_dict["alg"] = "ES256"
    jwk_dict["use"] = "sig"
    return private_key, jwk_dict


def _make_token(
    private_key,
    *,
    sub: str = "user-a-uuid",
    email: str = "ayse@foodwise.test",
    expired: bool = False,
    kid: str = _TEST_KID,
) -> str:
    now = datetime.now(timezone.utc)
    exp = now - timedelta(minutes=5) if expired else now + timedelta(minutes=30)
    return jwt.encode(
        {
            "sub": sub,
            "email": email,
            "aud": "authenticated",
            "role": "authenticated",
            "iss": f"{_TEST_SUPABASE_URL}/auth/v1",
            "exp": int(exp.timestamp()),
        },
        private_key,
        algorithm="ES256",
        headers={"kid": kid},
    )


class _InMemorySupabaseMock:
    """Supabase PostgREST + Auth Admin + JWKS uçlarını bellek içinde simüle eder."""

    def __init__(self, jwk_dict: dict[str, Any]) -> None:
        self.jwk_dict = jwk_dict
        self.profiles: dict[str, dict[str, Any]] = {}
        self.user_restrictions: list[dict[str, Any]] = []
        self.deleted_auth_users: list[str] = []
        self.catalog = [
            {
                "code": "gluten",
                "name_tr": "Glüten (Buğday, Arpa, Çavdar, Yulaf)",
                "group_type": "allergen",
                "default_kind": "medical",
                "is_major_allergen": True,
            },
            {
                "code": "nuts",
                "name_tr": "Sert Kabuklu Yemişler",
                "group_type": "allergen",
                "default_kind": "allergy",
                "is_major_allergen": True,
            },
            {
                "code": "lactose",
                "name_tr": "Laktoz",
                "group_type": "substance",
                "default_kind": "intolerance",
                "is_major_allergen": False,
            },
        ]
        self._next_id = 1

    def handler(self, request: httpx.Request) -> httpx.Response:
        path = request.url.path
        params = request.url.params

        if path == "/auth/v1/.well-known/jwks.json":
            return httpx.Response(200, json={"keys": [self.jwk_dict]})

        if path.startswith("/auth/v1/admin/users/") and request.method == "DELETE":
            uid = path.rsplit("/", 1)[-1]
            self.deleted_auth_users.append(uid)
            self.profiles.pop(uid, None)
            self.user_restrictions = [
                r for r in self.user_restrictions if r["user_id"] != uid
            ]
            return httpx.Response(200, json={"id": uid})

        if path == "/rest/v1/restrictions" and request.method == "GET":
            return httpx.Response(200, json=self.catalog)

        if path == "/rest/v1/profiles":
            if request.method == "GET":
                uid = params.get("id", "").removeprefix("eq.")
                row = self.profiles.get(uid)
                return httpx.Response(200, json=[row] if row else [])
            if request.method == "POST":
                body = json.loads(request.content)
                uid = body["id"]
                if uid not in self.profiles:
                    self.profiles[uid] = {
                        "id": uid,
                        "display_name": body.get("display_name"),
                        "health_consent_at": None,
                    }
                return httpx.Response(201, json=[self.profiles[uid]])
            if request.method == "PATCH":
                uid = params.get("id", "").removeprefix("eq.")
                body = json.loads(request.content)
                self.profiles[uid]["health_consent_at"] = body.get("health_consent_at")
                return httpx.Response(200, json=[self.profiles[uid]])

        if path == "/rest/v1/user_restrictions":
            uid = params.get("user_id", "").removeprefix("eq.")
            if request.method == "GET":
                name_by_code = {c["code"]: c["name_tr"] for c in self.catalog}
                rows = []
                for r in self.user_restrictions:
                    if r["user_id"] == uid:
                        code = r.get("restriction_code")
                        rows.append(
                            {
                                **r,
                                "restrictions": (
                                    {"name_tr": name_by_code[code]}
                                    if code and code in name_by_code
                                    else None
                                ),
                            }
                        )
                return httpx.Response(200, json=rows)
            if request.method == "DELETE":
                self.user_restrictions = [
                    r for r in self.user_restrictions if r["user_id"] != uid
                ]
                return httpx.Response(204)
            if request.method == "POST":
                items = json.loads(request.content)
                for item in items:
                    self.user_restrictions.append(
                        {"id": f"ur-{self._next_id}", **item}
                    )
                    self._next_id += 1
                return httpx.Response(201)

        return httpx.Response(404, json={"code": "PGRST205"})


def _build_test_client():
    private_key, jwk_dict = _generate_ec_keypair()
    mock = _InMemorySupabaseMock(jwk_dict)
    transport = httpx.MockTransport(mock.handler)
    settings = Settings(
        supabase_url=_TEST_SUPABASE_URL,
        supabase_secret_key="sb_secret_test_only",
    )

    verifier = SupabaseJwtVerifier(settings, transport=transport)
    db = SupabaseDatabaseClient(settings, transport=transport)

    test_app = create_app()
    test_app.dependency_overrides[get_jwt_verifier] = lambda: verifier
    test_app.dependency_overrides[get_supabase_db] = lambda: db
    return TestClient(test_app), private_key, mock


def test_unauthenticated_profile_request_returns_401() -> None:
    client, _, _ = _build_test_client()
    response = client.get("/v1/me/profile")
    assert response.status_code == 401
    assert response.json()["error"]["code"] == "UNAUTHORIZED"


def test_expired_and_forged_jwt_are_rejected() -> None:
    client, private_key, _ = _build_test_client()

    expired_token = _make_token(private_key, expired=True)
    resp_expired = client.get(
        "/v1/me/profile",
        headers={"Authorization": f"Bearer {expired_token}"},
    )
    assert resp_expired.status_code == 401
    assert resp_expired.json()["error"]["code"] == "TOKEN_EXPIRED"

    # Farklı anahtarla imzalanmış sahte JWT reddedilmeli
    attacker_key, _ = _generate_ec_keypair()
    forged_token = _make_token(attacker_key)
    resp_forged = client.get(
        "/v1/me/profile",
        headers={"Authorization": f"Bearer {forged_token}"},
    )
    assert resp_forged.status_code == 401
    assert resp_forged.json()["error"]["code"] == "INVALID_TOKEN"


def test_consent_required_before_saving_restrictions_and_withdrawal_clears_data() -> None:
    client, private_key, _ = _build_test_client()
    token = _make_token(private_key, sub="user-a", email="ayse@foodwise.test")
    headers = {"Authorization": f"Bearer {token}"}

    # Başlangıçta açık rıza yok
    profile_resp = client.get("/v1/me/profile", headers=headers)
    assert profile_resp.status_code == 200
    assert profile_resp.json()["has_health_consent"] is False

    # Rıza olmadan kısıtlama kaydetme -> 403 HEALTH_CONSENT_REQUIRED
    blocked = client.put(
        "/v1/me/restrictions",
        headers=headers,
        json={
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True}
            ]
        },
    )
    assert blocked.status_code == 403
    assert blocked.json()["error"]["code"] == "HEALTH_CONSENT_REQUIRED"

    # Açık rıza ver
    consent_resp = client.post(
        "/v1/me/consent",
        headers=headers,
        json={"granted": True},
    )
    assert consent_resp.status_code == 200
    assert consent_resp.json()["has_health_consent"] is True

    # Kısıtlamaları kaydet (standart + özel terim)
    saved = client.put(
        "/v1/me/restrictions",
        headers=headers,
        json={
            "restrictions": [
                {"restriction_code": "gluten", "kind": "medical", "warn_traces": True},
                {"custom_term": "tarçın", "kind": "preference", "warn_traces": False},
            ]
        },
    )
    assert saved.status_code == 200
    items = saved.json()["restrictions"]
    assert len(items) == 2
    assert items[0]["restriction_code"] == "gluten"
    assert "Glüten" in items[0]["display_name"]
    assert items[1]["custom_term"] == "tarçın"

    # Açık rızayı geri çek -> kısıtlamalar da silinmeli
    revoked = client.post(
        "/v1/me/consent",
        headers=headers,
        json={"granted": False},
    )
    assert revoked.status_code == 200
    assert revoked.json()["has_health_consent"] is False
    assert revoked.json()["restrictions"] == []


def test_users_are_strictly_isolated_and_delete_only_removes_self() -> None:
    client, private_key, mock = _build_test_client()
    headers_a = {"Authorization": f"Bearer {_make_token(private_key, sub='user-a')}"}
    headers_b = {"Authorization": f"Bearer {_make_token(private_key, sub='user-b')}"}

    # Kullanıcı A rıza verip kısıtlama ekler
    assert client.post("/v1/me/consent", headers=headers_a, json={"granted": True}).status_code == 200
    assert (
        client.put(
            "/v1/me/restrictions",
            headers=headers_a,
            json={
                "restrictions": [
                    {"restriction_code": "nuts", "kind": "allergy", "warn_traces": True}
                ]
            },
        ).status_code
        == 200
    )

    # Kullanıcı B kendi profilinde A'nın kısıtlamalarını görmez
    profile_b = client.get("/v1/me/profile", headers=headers_b)
    assert profile_b.status_code == 200
    assert profile_b.json()["user_id"] == "user-b"
    assert profile_b.json()["restrictions"] == []

    # Kullanıcı B hesabını siler -> yalnızca user-b silinir, user-a etkilenmez
    del_resp = client.delete("/v1/me", headers=headers_b)
    assert del_resp.status_code == 200
    assert mock.deleted_auth_users == ["user-b"]

    profile_a_after = client.get("/v1/me/profile", headers=headers_a)
    assert profile_a_after.status_code == 200
    assert len(profile_a_after.json()["restrictions"]) == 1
