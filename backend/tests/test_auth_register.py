from httpx import AsyncClient

from app.config import get_settings


async def test_register_returns_tokens(client: AsyncClient):
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": "a@example.com", "password": "secret123", "timezone": "Asia/Shanghai"},
    )
    assert resp.status_code == 201
    body = resp.json()
    assert body["user"]["email"] == "a@example.com"
    assert body["access_token"]
    assert body["refresh_token"]
    assert body["token_type"] == "bearer"


async def test_register_duplicate_email_returns_409(client: AsyncClient):
    payload = {"email": "dup@example.com", "password": "secret123"}
    assert (await client.post("/api/v1/auth/register", json=payload)).status_code == 201
    resp = await client.post("/api/v1/auth/register", json=payload)
    assert resp.status_code == 409
    assert resp.json()["code"] == "EMAIL_TAKEN"


async def test_register_rejects_short_password(client: AsyncClient):
    resp = await client.post(
        "/api/v1/auth/register", json={"email": "short@example.com", "password": "123"}
    )
    assert resp.status_code == 422


async def test_register_response_hides_password_hash(client):
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": "hide@example.com", "password": "secret123"},
    )
    assert resp.status_code == 201
    assert "password_hash" not in resp.json()["user"]


async def test_register_can_be_disabled(client):
    settings = get_settings()
    original = settings.allow_registration
    settings.allow_registration = False
    try:
        resp = await client.post(
            "/api/v1/auth/register",
            json={"email": "closed@example.com", "password": "secret123"},
        )
    finally:
        settings.allow_registration = original
    assert resp.status_code == 403
    assert resp.json()["code"] == "REGISTRATION_CLOSED"


async def test_register_validation_uses_unified_error_format(client):
    resp = await client.post(
        "/api/v1/auth/register", json={"email": "not-an-email", "password": "123"}
    )
    assert resp.status_code == 422
    assert resp.json()["code"] == "VALIDATION_ERROR"
