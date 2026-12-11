import uuid

from httpx import AsyncClient


async def _register(client: AsyncClient) -> tuple[str, str]:
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    resp = await client.post(
        "/api/v1/auth/register", json={"email": email, "password": "secret123"}
    )
    body = resp.json()
    return body["access_token"], email


async def test_sessions_list_and_revoke(client: AsyncClient):
    token, email = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await client.post("/api/v1/auth/login", json={"email": email, "password": "secret123"})

    sessions = await client.get("/api/v1/sessions", headers=headers)
    assert sessions.status_code == 200
    assert len(sessions.json()["items"]) >= 1

    family = sessions.json()["items"][0]["family_id"]
    revoked = await client.delete(f"/api/v1/sessions/{family}", headers=headers)
    assert revoked.status_code == 204


async def test_export_contains_entries(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await client.post(
        "/api/v1/entries",
        json={"text": "导出测试", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    resp = await client.get("/api/v1/export", headers=headers)
    assert resp.status_code == 200
    body = resp.json()
    assert body["user"]["email"]
    assert len(body["entries"]) == 1
    assert body["entries"][0]["raw_text"] == "导出测试"


async def test_delete_account_requires_password(client: AsyncClient):
    token, email = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    wrong = await client.request(
        "DELETE", "/api/v1/me", json={"password": "wrong-pass"}, headers=headers
    )
    assert wrong.status_code == 400

    ok = await client.request(
        "DELETE", "/api/v1/me", json={"password": "secret123"}, headers=headers
    )
    assert ok.status_code == 204

    login = await client.post(
        "/api/v1/auth/login", json={"email": email, "password": "secret123"}
    )
    assert login.status_code == 401
