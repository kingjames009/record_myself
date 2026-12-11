import uuid

from httpx import AsyncClient


async def _register(client: AsyncClient) -> str:
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    await client.post(
        "/api/v1/auth/register", json={"email": email, "password": "secret123"}
    )
    return email


async def test_forgot_password_always_202(client: AsyncClient, fake_mailer):
    resp = await client.post(
        "/api/v1/auth/forgot-password", json={"email": "nobody@example.com"}
    )
    assert resp.status_code == 202
    assert fake_mailer.sent == []


async def test_forgot_password_sends_reset_link(client: AsyncClient, fake_mailer):
    email = await _register(client)
    resp = await client.post("/api/v1/auth/forgot-password", json={"email": email})
    assert resp.status_code == 202
    assert any("reset" in item["html"] for item in fake_mailer.sent)


async def test_reset_password_rotates_and_revokes_tokens(client: AsyncClient, fake_mailer):
    email = await _register(client)
    login = await client.post(
        "/api/v1/auth/login", json={"email": email, "password": "secret123"}
    )
    old_refresh = login.json()["refresh_token"]
    await client.post("/api/v1/auth/forgot-password", json={"email": email})
    html = [item for item in fake_mailer.sent if "reset" in item["html"]][-1]["html"]
    import re

    raw = re.search(r"token=([A-Za-z0-9_\-]+)", html).group(1)

    reset = await client.post(
        "/api/v1/auth/reset-password", json={"token": raw, "new_password": "newsecret1"}
    )
    assert reset.status_code == 202

    old = await client.post("/api/v1/auth/refresh", json={"refresh_token": old_refresh})
    assert old.status_code == 401

    relogin = await client.post(
        "/api/v1/auth/login", json={"email": email, "password": "newsecret1"}
    )
    assert relogin.status_code == 200


async def test_reset_token_single_use(client: AsyncClient, fake_mailer):
    email = await _register(client)
    await client.post("/api/v1/auth/forgot-password", json={"email": email})
    html = [item for item in fake_mailer.sent if "reset" in item["html"]][-1]["html"]
    import re

    raw = re.search(r"token=([A-Za-z0-9_\-]+)", html).group(1)
    assert (
        await client.post(
            "/api/v1/auth/reset-password", json={"token": raw, "new_password": "newsecret1"}
        )
    ).status_code == 202
    replay = await client.post(
        "/api/v1/auth/reset-password", json={"token": raw, "new_password": "otherpass1"}
    )
    assert replay.status_code == 400


async def test_reset_invalidates_other_tokens(client: AsyncClient, fake_mailer):
    email = await _register(client)
    await client.post("/api/v1/auth/forgot-password", json={"email": email})
    await client.post("/api/v1/auth/forgot-password", json={"email": email})
    import re

    tokens = [
        re.search(r"token=([A-Za-z0-9_\-]+)", item["html"]).group(1)
        for item in fake_mailer.sent
        if "reset" in item["html"]
    ]
    assert len(tokens) == 2
    first = await client.post(
        "/api/v1/auth/reset-password", json={"token": tokens[0], "new_password": "newsecret1"}
    )
    assert first.status_code == 202
    second = await client.post(
        "/api/v1/auth/reset-password", json={"token": tokens[1], "new_password": "otherpass1"}
    )
    assert second.status_code == 400
