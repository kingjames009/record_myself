import uuid

from httpx import AsyncClient


async def _register(client: AsyncClient) -> dict:
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    resp = await client.post(
        "/api/v1/auth/register", json={"email": email, "password": "secret123"}
    )
    return resp.json()


async def test_login_returns_tokens(client: AsyncClient):
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    await client.post("/api/v1/auth/register", json={"email": email, "password": "secret123"})
    resp = await client.post(
        "/api/v1/auth/login", json={"email": email, "password": "secret123"}
    )
    assert resp.status_code == 200
    assert resp.json()["access_token"]


async def test_login_wrong_password_returns_generic_401(client: AsyncClient):
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    await client.post("/api/v1/auth/register", json={"email": email, "password": "secret123"})
    resp = await client.post(
        "/api/v1/auth/login", json={"email": email, "password": "wrong-pass"}
    )
    assert resp.status_code == 401
    assert resp.json()["code"] == "INVALID_CREDENTIALS"
    assert "邮箱或密码错误" == resp.json()["message"]


async def test_refresh_rotates_and_invalidates_old_token(client: AsyncClient):
    pair = await _register(client)
    resp = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": pair["refresh_token"]}
    )
    assert resp.status_code == 200
    new_pair = resp.json()
    assert new_pair["refresh_token"] != pair["refresh_token"]

    replay = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": pair["refresh_token"]}
    )
    assert replay.status_code == 401


async def test_logout_revokes_refresh_token(client: AsyncClient):
    pair = await _register(client)
    resp = await client.post(
        "/api/v1/auth/logout", json={"refresh_token": pair["refresh_token"]}
    )
    assert resp.status_code == 204
    replay = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": pair["refresh_token"]}
    )
    assert replay.status_code == 401


async def test_login_unknown_email_returns_generic_401(client: AsyncClient):
    resp = await client.post(
        "/api/v1/auth/login", json={"email": "nobody@example.com", "password": "secret123"}
    )
    assert resp.status_code == 401
    assert resp.json()["message"] == "邮箱或密码错误"


async def test_logout_revokes_token_family(client: AsyncClient):
    pair = await _register(client)
    rotated = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": pair["refresh_token"]}
    )
    new_refresh = rotated.json()["refresh_token"]

    assert (
        await client.post(
            "/api/v1/auth/logout", json={"refresh_token": pair["refresh_token"]}
        )
    ).status_code == 204

    replay = await client.post("/api/v1/auth/refresh", json={"refresh_token": new_refresh})
    assert replay.status_code == 401


async def test_logout_unknown_token_is_idempotent(client: AsyncClient):
    resp = await client.post("/api/v1/auth/logout", json={"refresh_token": "not-a-token"})
    assert resp.status_code == 204
