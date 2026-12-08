"""Ortak kısıtlama kataloğu (`/v1/restrictions`) testleri."""

from fastapi.testclient import TestClient
import httpx

from app.config import Settings
from app.main import create_app
from app.services.supabase_db import SupabaseDatabaseClient, get_supabase_db


def _client_with_mock_db(handler) -> TestClient:
    settings = Settings(
        supabase_url="https://ornek.supabase.co",
        supabase_secret_key="sb_secret_test",
    )
    db = SupabaseDatabaseClient(
        settings,
        transport=httpx.MockTransport(handler),
    )
    test_app = create_app()
    test_app.dependency_overrides[get_supabase_db] = lambda: db
    return TestClient(test_app)


def test_list_restrictions_returns_catalog_items() -> None:
    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json=[
                {
                    "code": "gluten",
                    "name_tr": "Glüten (Buğday, Arpa, Çavdar, Yulaf)",
                    "group_type": "allergen",
                    "default_kind": "medical",
                    "is_major_allergen": True,
                },
                {
                    "code": "lactose",
                    "name_tr": "Laktoz",
                    "group_type": "substance",
                    "default_kind": "intolerance",
                    "is_major_allergen": False,
                },
            ],
        )

    client = _client_with_mock_db(handler)
    response = client.get("/v1/restrictions")
    assert response.status_code == 200
    body = response.json()
    assert len(body) == 2
    assert body[0]["code"] == "gluten"
    assert body[0]["is_major_allergen"] is True


def test_missing_schema_returns_clear_503_message() -> None:
    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(404, json={"code": "PGRST205"})

    client = _client_with_mock_db(handler)
    response = client.get("/v1/restrictions")
    assert response.status_code == 503
    assert response.json()["error"]["code"] == "SCHEMA_NOT_MIGRATED"


def test_sb_secret_key_uses_apikey_header_without_bearer() -> None:
    captured_headers: dict[str, str] = {}

    def handler(request: httpx.Request) -> httpx.Response:
        captured_headers.update(dict(request.headers))
        return httpx.Response(200, json=[])

    client = _client_with_mock_db(handler)
    response = client.get("/v1/restrictions")
    assert response.status_code == 200
    assert captured_headers.get("apikey") == "sb_secret_test"
    assert "authorization" not in captured_headers


def test_missing_unique_constraint_42p10_returns_clear_guidance() -> None:
    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            400,
            json={
                "code": "42P10",
                "message": "there is no unique or exclusion constraint matching the ON CONFLICT specification",
            },
        )

    client = _client_with_mock_db(handler)
    response = client.get("/v1/restrictions")
    assert response.status_code == 503
    assert response.json()["error"]["code"] == "SCHEMA_CONSTRAINT_MISSING"
