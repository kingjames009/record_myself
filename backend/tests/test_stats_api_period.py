import uuid
from datetime import datetime, timedelta, timezone

from httpx import AsyncClient

from app.db import SessionLocal
from app.models.activity import Activity
from app.models.entry import Entry


async def _register(client: AsyncClient) -> tuple[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    body = resp.json()
    return body["access_token"], body["user"]["id"]


async def _seed(user_id: str, occurred_at: datetime, **fields) -> None:
    async with SessionLocal() as session:
        entry = Entry(
            user_id=uuid.UUID(user_id),
            raw_text="测试",
            request_id=uuid.uuid4().hex,
            input_at=occurred_at,
            status="parsed",
        )
        session.add(entry)
        await session.flush()
        session.add(
            Activity(
                entry_id=entry.id,
                user_id=uuid.UUID(user_id),
                occurred_at=occurred_at,
                title=fields.get("title", "活动"),
                category=fields.get("category", "其他"),
                behavior_kind=fields.get("behavior_kind", "did"),
                behavior_key=fields.get("behavior_key"),
                valence=fields.get("valence"),
                duration_minutes=fields.get("duration_minutes"),
                mood_score=fields.get("mood_score"),
                tags=fields.get("tags", []),
            )
        )
        await session.commit()


async def test_week_stats_buckets_and_consistency(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    # 2026-11-16 周一；上海时间 10:00 = UTC 02:00
    monday = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)
    await _seed(user_id, monday, title="周一跑步", category="运动", duration_minutes=30, mood_score=2)
    await _seed(user_id, monday + timedelta(days=1), title="周二开会", category="工作", duration_minutes=60)
    await _seed(
        user_id,
        monday + timedelta(days=2),
        title="周三没玩手机",
        category="休息娱乐",
        behavior_kind="did_not",
        behavior_key="玩手机",
        valence="positive",
    )

    week = await client.get("/api/v1/stats/week?week_start=2026-11-16", headers=headers)
    assert week.status_code == 200
    body = week.json()
    assert body["week_start"] == "2026-11-16"
    assert len(body["days"]) == 7
    assert body["did_count"] == 2
    assert body["total_duration_minutes"] == 90
    assert body["days"][0]["did_count"] == 1
    assert body["days"][1]["did_count"] == 1
    assert body["days"][2]["did_count"] == 0
    assert body["self_control_count"] == 1
    assert body["previous"]["did_count"] == 0

    day = await client.get("/api/v1/stats/day?date=2026-11-16", headers=headers)
    assert day.json()["did_count"] == body["days"][0]["did_count"]
    assert day.json()["total_duration_minutes"] == body["days"][0]["total_duration_minutes"]


async def test_month_stats_bounds(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await _seed(user_id, datetime(2026, 11, 30, 15, 0, tzinfo=timezone.utc), title="月末", duration_minutes=10)
    await _seed(user_id, datetime(2026, 12, 1, 1, 0, tzinfo=timezone.utc), title="下月", duration_minutes=10)

    resp = await client.get("/api/v1/stats/month?month=2026-11", headers=headers)
    assert resp.status_code == 200
    body = resp.json()
    assert body["month"] == "2026-11"
    assert body["did_count"] == 1
    assert len(body["days"]) == 30


async def test_invalid_month_returns_422(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    for value in ["2026-13", "2026-00", "abc"]:
        resp = await client.get(f"/api/v1/stats/month?month={value}", headers=headers)
        assert resp.status_code == 422


async def test_week_start_is_normalized_to_monday(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    resp = await client.get("/api/v1/stats/week?week_start=2026-11-19", headers=headers)
    assert resp.status_code == 200
    assert resp.json()["week_start"] == "2026-11-16"


async def test_month_boundary_uses_local_time(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    # 上海 12-01 00:30 = UTC 11-30 16:30
    await _seed(user_id, datetime(2026, 11, 30, 16, 30, tzinfo=timezone.utc), title="跨月")
    nov = await client.get("/api/v1/stats/month?month=2026-11", headers=headers)
    dec = await client.get("/api/v1/stats/month?month=2026-12", headers=headers)
    assert nov.json()["did_count"] == 0
    assert dec.json()["did_count"] == 1


async def test_previous_week_is_previous(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await _seed(user_id, datetime(2026, 11, 9, 2, 0, tzinfo=timezone.utc), title="上周")  # 上海 11-09 10:00
    resp = await client.get("/api/v1/stats/week?week_start=2026-11-16", headers=headers)
    assert resp.json()["previous"]["did_count"] == 1
    assert resp.json()["did_count"] == 0
