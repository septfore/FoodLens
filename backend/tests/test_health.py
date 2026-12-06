"""Aşama 2 backend sağlık ve ortak hata biçimi testleri."""

from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def test_health_returns_ok_and_expected_fields() -> None:
    response = client.get("/v1/health")

    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "ok"
    assert body["service"] == "foodwise-api"
    assert body["version"] == "0.1.0"
    assert body["environment"] == "development"
    assert body["timestamp_utc"].endswith("Z")


def test_unknown_route_returns_standard_error_format() -> None:
    response = client.get("/v1/olmayan-uc-nokta")

    assert response.status_code == 404
    body = response.json()
    assert "error" in body
    assert body["error"]["code"] == "NOT_FOUND"
    assert body["error"]["message"]
    assert body["error"]["suggested_action"] is None


def test_health_allows_local_web_cors_origin() -> None:
    response = client.get(
        "/v1/health",
        headers={"Origin": "http://localhost:51234"},
    )

    assert response.status_code == 200
    assert response.headers.get("access-control-allow-origin") == "*"
