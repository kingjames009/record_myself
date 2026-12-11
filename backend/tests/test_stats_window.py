import uuid
from datetime import datetime, timezone

from httpx import AsyncClient

from app.db import SessionLocal
from app.models.activity import Activity
from app.models.entry import Entry


async def _register(client: AsyncClient) -> tuple[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={
            "email": f"{uuid.uuid4().hex[:8]}@example.com",
            "password": "secret123",
            "timezone": "Asia/Shanghai",
        },
    )
    body = resp.json()
    return body["access_token"], body["user"]["id"]


async def _seed(user_id: str, occurred_at: datetime, **fields) -> None:
    async with SessionLocal() as session:
        entry = Entry(
            user_id=uuid.UUID(user_id),
            raw_text="test",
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
                time_precision=fields.get("time_precision", "period"),
                time_of_day=fields.get("time_of_day", "unknown"),
                duration_minutes=fields.get("duration_minutes"),
            )
        )
        await session.commit()


async def _set_window(client: AsyncClient, headers: dict, start: str, end: str) -> None:
    resp = await client.patch(
        "/api/v1/me",
        json={"day_window_start": start, "day_window_end": end},
        headers=headers,
    )
    assert resp.status_code == 200


async def test_day_window_clips_and_reports_counts(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await _set_window(client, headers, "06:00", "22:00")

    await _seed(
        user_id,
        datetime(2026, 11, 16, 0, 0, tzinfo=timezone.utc),  # 08:00 上海
        title="学习",
        category="学习",
        duration_minutes=60,
    )
    await _seed(
        user_id,
        datetime(2026, 11, 16, 13, 30, tzinfo=timezone.utc),  # 21:30
        title="刷视频",
        category="休息娱乐",
        duration_minutes=60,
    )
    await _seed(
        user_id,
        datetime(2026, 11, 16, 15, 0, tzinfo=timezone.utc),  # 23:00，窗口外
        title="刷视频",
        category="休息娱乐",
        duration_minutes=30,
    )
    await _seed(
        user_id,
        datetime(2026, 11, 16, 4, 0, tzinfo=timezone.utc),  # 12:00，无时长
        title="玩手机",
        category="休息娱乐",
    )
    await _seed(
        user_id,
        datetime(2026, 11, 16, 1, 0, tzinfo=timezone.utc),  # 09:00，时段不明
        title="学习",
        category="学习",
        duration_minutes=30,
        time_precision="day",
    )

    resp = await client.get("/api/v1/stats/day?date=2026-11-16", headers=headers)
    assert resp.status_code == 200
    window = resp.json()["window"]
    assert window["enabled"] is True
    assert window["start"] == "06:00"
    assert window["end"] == "22:00"
    assert window["total_minutes"] == 960
    assert window["recorded_minutes"] == 90
    assert window["unrecorded_minutes"] == 870
    assert window["unknown_time_count"] == 1
    assert window["outside_count"] == 1
    assert window["overlapping"] is False
    assert window["categories"] == [
        {"category": "学习", "count": 1, "duration_minutes": 60},
        {"category": "休息娱乐", "count": 1, "duration_minutes": 30},
    ]


async def test_day_window_marks_overlapping_records(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await _set_window(client, headers, "06:00", "22:00")

    await _seed(
        user_id,
        datetime(2026, 11, 16, 0, 0, tzinfo=timezone.utc),
        title="长记录一",
        category="学习",
        duration_minutes=600,
    )
    await _seed(
        user_id,
        datetime(2026, 11, 16, 1, 0, tzinfo=timezone.utc),
        title="长记录二",
        category="学习",
        duration_minutes=600,
    )

    resp = await client.get("/api/v1/stats/day?date=2026-11-16", headers=headers)
    window = resp.json()["window"]
    assert window["recorded_minutes"] == 1200
    assert window["overlapping"] is True
    assert window["unrecorded_minutes"] == 0


async def test_day_without_window_keeps_previous_behavior(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await _seed(
        user_id,
        datetime(2026, 11, 16, 0, 0, tzinfo=timezone.utc),
        title="学习",
        category="学习",
        duration_minutes=60,
    )

    resp = await client.get("/api/v1/stats/day?date=2026-11-16", headers=headers)
    assert resp.status_code == 200
    assert resp.json()["window"] is None
    assert resp.json()["total_duration_minutes"] == 60
