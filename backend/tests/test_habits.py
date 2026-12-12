import uuid
from datetime import date

from httpx import AsyncClient


async def _register(client: AsyncClient) -> dict[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    return {"Authorization": f"Bearer {resp.json()['access_token']}"}


async def test_overview_seeds_habits_and_environment(client: AsyncClient):
    headers = await _register(client)
    resp = await client.get("/api/v1/habits/overview?date=2026-12-11", headers=headers)
    assert resp.status_code == 200
    body = resp.json()
    assert body["identity_statement"] is None
    assert len(body["habits"]) >= 4
    assert len(body["environment"]) == 5
    assert body["votes"] == 0


async def test_identity_habit_urge_and_environment_flow(client: AsyncClient):
    headers = await _register(client)
    day = date.today().isoformat()
    identity = await client.patch(
        "/api/v1/me",
        json={"identity_statement": "我想成为一个先做两分钟的人"},
        headers=headers,
    )
    assert identity.status_code == 200

    overview = await client.get(
        f"/api/v1/habits/overview?date={day}", headers=headers
    )
    body = overview.json()
    assert body["identity_statement"] == "我想成为一个先做两分钟的人"
    habit = next(item for item in body["habits"] if item["kind"] == "good")
    item = body["environment"][0]

    logged = await client.post(
        f"/api/v1/habits/{habit['id']}/log",
        json={"status": "two_minute", "minutes": 2},
        headers=headers,
    )
    assert logged.status_code == 200

    urge = await client.post(
        "/api/v1/habits/urges",
        json={"trigger": "bored", "action": "substitute", "resisted": True},
        headers=headers,
    )
    assert urge.status_code == 201

    env = await client.put(
        f"/api/v1/habits/environment/{item['id']}/configure",
        json={"configured": True},
        headers=headers,
    )
    assert env.status_code == 200

    refreshed = await client.get(
        f"/api/v1/habits/overview?date={day}", headers=headers
    )
    body = refreshed.json()
    habit_after = next(
        item for item in body["habits"] if item["id"] == habit["id"]
    )
    assert habit_after["today_status"] == "two_minute"
    assert body["two_minute_count"] == 1
    assert body["urge_count"] == 1
    assert body["resisted_count"] == 1
    assert body["votes"] >= 3


async def test_period_stats_include_habit_summary(client: AsyncClient):
    headers = await _register(client)
    await client.get("/api/v1/habits/overview?date=2026-12-11", headers=headers)
    resp = await client.get(
        "/api/v1/stats/period?type=week&anchor=2026-12-11", headers=headers
    )
    assert resp.status_code == 200
    summary = resp.json()["habit_summary"]
    assert summary["two_minute_count"] == 0
    assert summary["urge_count"] == 0


async def test_unknown_habit_returns_404(client: AsyncClient):
    headers = await _register(client)
    resp = await client.post(
        f"/api/v1/habits/{uuid.uuid4()}/log",
        json={"status": "two_minute", "minutes": 2},
        headers=headers,
    )
    assert resp.status_code == 404

async def test_habit_log_creates_activity_once(client: AsyncClient):
    from sqlalchemy import select
    from app.db import SessionLocal
    from app.models.activity import Activity

    headers = await _register(client)
    day = date.today().isoformat()
    body = (await client.get(f"/api/v1/habits/overview?date={day}", headers=headers)).json()
    habit = next(item for item in body["habits"] if item["kind"] == "good")
    for _ in range(2):
        resp = await client.post(
            f"/api/v1/habits/{habit['id']}/log",
            json={"status": "two_minute", "minutes": 2, "source": "timer"},
            headers=headers,
        )
        assert resp.status_code == 200
    async with SessionLocal() as session:
        rows = list(
            await session.scalars(
                select(Activity).where(Activity.habit_id == habit["id"])
            )
        )
    assert len(rows) == 1
    assert rows[0].source == "habit"
    assert rows[0].duration_minutes == 2
