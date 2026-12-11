import uuid

import pytest
from httpx import AsyncClient

from app.services.security import create_access_token


async def _register(client: AsyncClient) -> dict:
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    resp = await client.post(
        "/api/v1/auth/register", json={"email": email, "password": "secret123"}
    )
    return resp.json()


async def test_me_returns_current_user(client: AsyncClient):
    pair = await _register(client)
    resp = await client.get(
        "/api/v1/me", headers={"Authorization": f"Bearer {pair['access_token']}"}
    )
    assert resp.status_code == 200
    assert resp.json()["email"] == pair["user"]["email"]


async def test_me_without_token_returns_401(client: AsyncClient):
    resp = await client.get("/api/v1/me")
    assert resp.status_code == 401
    assert resp.json()["code"] == "UNAUTHORIZED"


async def test_me_with_garbage_token_returns_401(client: AsyncClient):
    resp = await client.get(
        "/api/v1/me", headers={"Authorization": "Bearer not-a-jwt"}
    )
    assert resp.status_code == 401


async def test_update_timezone(client: AsyncClient):
    pair = await _register(client)
    resp = await client.patch(
        "/api/v1/me",
        json={"timezone": "Europe/Berlin"},
        headers={"Authorization": f"Bearer {pair['access_token']}"},
    )
    assert resp.status_code == 200
    assert resp.json()["timezone"] == "Europe/Berlin"


async def test_me_with_expired_token_returns_token_expired(client: AsyncClient):
    token = create_access_token(str(uuid.uuid4()), "test-secret-key-0123456789abcdef", -1)
    resp = await client.get("/api/v1/me", headers={"Authorization": f"Bearer {token}"})
    assert resp.status_code == 401
    assert resp.json()["code"] == "TOKEN_EXPIRED"


async def test_me_with_non_uuid_sub_returns_401(client: AsyncClient):
    token = create_access_token("not-a-uuid", "test-secret-key-0123456789abcdef", 15)
    resp = await client.get("/api/v1/me", headers={"Authorization": f"Bearer {token}"})
    assert resp.status_code == 401
    assert resp.json()["code"] == "UNAUTHORIZED"


async def test_register_rejects_invalid_timezone(client: AsyncClient):
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": "tz@example.com", "password": "secret123", "timezone": "Mars/Phobos"},
    )
    assert resp.status_code == 422
    assert resp.json()["code"] == "VALIDATION_ERROR"


async def test_patch_me_rejects_unknown_field_and_bad_timezone(client: AsyncClient):
    pair = await _register(client)
    headers = {"Authorization": f"Bearer {pair['access_token']}"}

    unknown = await client.patch("/api/v1/me", json={"timeZone": "Europe/Paris"}, headers=headers)
    assert unknown.status_code == 422

    bad_tz = await client.patch(
        "/api/v1/me", json={"timezone": "Mars/Phobos"}, headers=headers
    )
    assert bad_tz.status_code == 422
