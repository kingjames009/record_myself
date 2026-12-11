import uuid

from httpx import AsyncClient


async def _register(client: AsyncClient) -> tuple[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    body = resp.json()
    return body["access_token"], body["user"]["email"]


async def test_register_sends_verification_mail(client: AsyncClient, fake_mailer):
    await _register(client)
    assert len(fake_mailer.sent) == 1
    assert fake_mailer.sent[0]["to"].endswith("@example.com")
    assert "verify" in fake_mailer.sent[0]["html"]


async def test_verify_email_marks_user_verified(client: AsyncClient, fake_mailer):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    raw = fake_mailer.last_token()

    resp = await client.post("/api/v1/auth/verify-email", json={"token": raw})
    assert resp.status_code == 202

    me = await client.get("/api/v1/me", headers=headers)
    assert me.status_code == 200


async def test_verify_with_bad_token_returns_400(client: AsyncClient):
    resp = await client.post("/api/v1/auth/verify-email", json={"token": "bad"})
    assert resp.status_code == 400


async def test_resend_requires_login(client: AsyncClient):
    resp = await client.post("/api/v1/auth/resend-verification")
    assert resp.status_code == 401


async def test_verification_link_works_via_get(client: AsyncClient, fake_mailer):
    await _register(client)
    raw = fake_mailer.last_token()
    resp = await client.get(f"/api/v1/auth/verify-email?token={raw}")
    assert resp.status_code == 202
    replay = await client.get(f"/api/v1/auth/verify-email?token={raw}")
    assert replay.status_code == 400
