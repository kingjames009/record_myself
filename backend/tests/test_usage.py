import uuid
from datetime import date

from httpx import AsyncClient


async def _register(client: AsyncClient) -> dict[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    return {"Authorization": f"Bearer {resp.json()['access_token']}"}


def _payload(day: str, apps: list[dict] | None = None) -> dict:
    return {
        "date": day,
        "tz": "Asia/Shanghai",
        "unlock_count": 12,
        "screen_on_minutes": 120,
        "apps": apps
        or [
            {
                "package": "com.ss.android.ugc.aweme",
                "label": "抖音",
                "foreground_minutes": 42,
                "launch_count": 5,
            },
            {
                "package": "com.unknown.app",
                "label": "未知",
                "foreground_minutes": 10,
                "launch_count": 1,
            },
        ],
    }


async def test_usage_sync_is_idempotent_and_classifies(client: AsyncClient):
    headers = await _register(client)
    day = date.today().isoformat()
    first = await client.post("/api/v1/usage/sync", json=_payload(day), headers=headers)
    assert first.status_code == 200
    body = first.json()
    assert body["apps"] == 2
    assert body["short_video_minutes"] == 42

    second = await client.post("/api/v1/usage/sync", json=_payload(day), headers=headers)
    assert second.status_code == 200
    detail = await client.get(f"/api/v1/usage/day?date={day}", headers=headers)
    assert detail.status_code == 200
    data = detail.json()
    assert data["synced"] is True
    assert data["short_video_minutes"] == 42
    assert data["unlock_count"] == 12
    assert {app["package"] for app in data["apps"]} == {
        "com.ss.android.ugc.aweme",
        "com.unknown.app",
    }
    unknown = next(app for app in data["apps"] if app["package"] == "com.unknown.app")
    assert unknown["category"] == "other"


async def test_usage_sync_deletes_missing_apps(client: AsyncClient):
    headers = await _register(client)
    day = date.today().isoformat()
    await client.post("/api/v1/usage/sync", json=_payload(day), headers=headers)
    await client.post(
        "/api/v1/usage/sync",
        json=_payload(
            day,
            apps=[
                {
                    "package": "com.ss.android.ugc.aweme",
                    "label": "抖音",
                    "foreground_minutes": 30,
                    "launch_count": 2,
                }
            ],
        ),
        headers=headers,
    )
    detail = await client.get(f"/api/v1/usage/day?date={day}", headers=headers)
    assert len(detail.json()["apps"]) == 1


async def test_usage_range_fills_missing_days(client: AsyncClient):
    headers = await _register(client)
    day = date.today().isoformat()
    await client.post("/api/v1/usage/sync", json=_payload(day), headers=headers)
    resp = await client.get(
        f"/api/v1/usage/range?start={day}&end={day}", headers=headers
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["days"][0]["short_video_minutes"] == 42
    assert body["total_unlock_count"] == 12


async def test_usage_date_out_of_range(client: AsyncClient):
    headers = await _register(client)
    resp = await client.post(
        "/api/v1/usage/sync",
        json=_payload("2000-01-01"),
        headers=headers,
    )
    assert resp.status_code == 422
