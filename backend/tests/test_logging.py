import logging

from httpx import AsyncClient


async def test_request_id_header_present(client: AsyncClient):
    resp = await client.get("/healthz")
    assert resp.headers.get("x-request-id")


async def test_request_logged_without_body(client: AsyncClient, caplog):
    with caplog.at_level(logging.INFO):
        await client.post(
            "/api/v1/auth/login",
            json={"email": "a@example.com", "password": "super-secret-password"},
        )
    assert any("POST /api/v1/auth/login" in record.getMessage() for record in caplog.records)
    assert all("super-secret-password" not in record.getMessage() for record in caplog.records)
