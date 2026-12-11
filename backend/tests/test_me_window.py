import uuid

from httpx import AsyncClient


async def _register(client: AsyncClient) -> str:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    return resp.json()["access_token"]


async def test_set_get_and_clear_day_window(client: AsyncClient):
    token = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    resp = await client.patch(
        "/api/v1/me",
        json={"day_window_start": "06:00", "day_window_end": "22:00"},
        headers=headers,
    )
    assert resp.status_code == 200
    assert resp.json()["day_window_start"] == "06:00"
    assert resp.json()["day_window_end"] == "22:00"

    me = await client.get("/api/v1/me", headers=headers)
    assert me.status_code == 200
    assert me.json()["day_window_start"] == "06:00"
    assert me.json()["day_window_end"] == "22:00"

    cleared = await client.patch(
        "/api/v1/me",
        json={"day_window_start": None, "day_window_end": None},
        headers=headers,
    )
    assert cleared.status_code == 200
    assert cleared.json()["day_window_start"] is None
    assert cleared.json()["day_window_end"] is None


async def test_day_window_requires_both_bounds(client: AsyncClient):
    token = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    only_start = await client.patch(
        "/api/v1/me", json={"day_window_start": "06:00"}, headers=headers
    )
    assert only_start.status_code == 422

    only_end = await client.patch(
        "/api/v1/me", json={"day_window_end": "22:00"}, headers=headers
    )
    assert only_end.status_code == 422


async def test_day_window_rejects_invalid_order_and_format(client: AsyncClient):
    token = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    reversed_window = await client.patch(
        "/api/v1/me",
        json={"day_window_start": "22:00", "day_window_end": "06:00"},
        headers=headers,
    )
    assert reversed_window.status_code == 422

    same = await client.patch(
        "/api/v1/me",
        json={"day_window_start": "08:00", "day_window_end": "08:00"},
        headers=headers,
    )
    assert same.status_code == 422

    bad = await client.patch(
        "/api/v1/me",
        json={"day_window_start": "25:00", "day_window_end": "26:00"},
        headers=headers,
    )
    assert bad.status_code == 422
