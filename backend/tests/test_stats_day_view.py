import uuid
from datetime import datetime, timedelta, timezone

from httpx import AsyncClient
from sqlalchemy import select, update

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


async def _seed_entry(
    user_id: str,
    *,
    input_at: datetime,
    status: str = "parsed",
    raw_text: str = "测试",
    activity: dict | None = None,
) -> uuid.UUID:
    async with SessionLocal() as session:
        entry = Entry(
            user_id=uuid.UUID(user_id),
            raw_text=raw_text,
            request_id=uuid.uuid4().hex,
            input_at=input_at,
            status=status,
        )
        session.add(entry)
        await session.flush()
        if activity is not None:
            session.add(
                Activity(
                    entry_id=entry.id,
                    user_id=uuid.UUID(user_id),
                    occurred_at=activity["occurred_at"],
                    title=activity.get("title", "跑步"),
                    category=activity.get("category", "运动"),
                    behavior_kind=activity.get("behavior_kind", "did"),
                    behavior_key=activity.get("behavior_key", "跑步"),
                    duration_minutes=activity.get("duration_minutes", 30),
                    outcomes=activity.get("outcomes", []),
                    valence=activity.get("valence"),
                    mood_score=activity.get("mood_score"),
                    time_of_day=activity.get("time_of_day", "morning"),
                    time_precision=activity.get("time_precision", "period"),
                )
            )
        await session.commit()
        return entry.id


async def test_day_timeline_has_entry_context_and_pending(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    today = datetime(2026, 11, 18, 2, 0, tzinfo=timezone.utc)  # 上海 10:00

    await _seed_entry(
        user_id,
        input_at=today,
        raw_text="今天上午跑了半小时，感觉很不错",
        activity={
            "occurred_at": today,
            "title": "跑步",
            "outcomes": ["感觉很不错"],
            "duration_minutes": 30,
            "valence": "positive",
            "mood_score": 2,
        },
    )
    # 补记：今天记录，活动发生在昨天
    await _seed_entry(
        user_id,
        input_at=today,
        raw_text="昨天开会",
        activity={"occurred_at": today.replace(day=17), "title": "开会", "category": "工作"},
    )
    # 解析失败
    await _seed_entry(user_id, input_at=today, status="failed", raw_text="坏句子")
    # 解析成功但 0 活动（计划句）
    await _seed_entry(user_id, input_at=today, raw_text="明天打算跑步")
    # 并发解析中：不应出现在 pending
    await _seed_entry(user_id, input_at=today, status="parsing", raw_text="解析中")

    body = (
        await client.get("/api/v1/stats/day?date=2026-11-18", headers=headers)
    ).json()

    titles = [item["title"] for item in body["timeline"]]
    assert titles == ["跑步"]
    item = body["timeline"][0]
    assert item["entry_id"]
    assert item["raw_text"] == "今天上午跑了半小时，感觉很不错"
    assert item["input_at"].startswith("2026-11-18T02:00")
    assert item["time_precision"] == "period"
    assert item["time_of_day"] == "morning"
    assert item["outcomes"] == ["感觉很不错"]
    assert item["valence"] == "positive"
    assert item["mood_score"] == 2
    assert item["duration_minutes"] == 30

    pending = {item["raw_text"]: item["status"] for item in body["pending_entries"]}
    assert pending == {"坏句子": "failed", "明天打算跑步": "parsed"}
    assert "解析中" not in pending


async def test_soft_deleted_only_activity_keeps_entry_pending(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    today = datetime(2026, 11, 18, 2, 0, tzinfo=timezone.utc)

    entry_id = await _seed_entry(
        user_id,
        input_at=today,
        raw_text="删掉的活动",
        activity={"occurred_at": today, "title": "跑步"},
    )
    async with SessionLocal() as session:
        await session.execute(
            update(Activity)
            .where(Activity.entry_id == entry_id)
            .values(deleted_at=datetime(2026, 11, 18, 3, 0, tzinfo=timezone.utc))
        )
        await session.commit()

    body = (
        await client.get("/api/v1/stats/day?date=2026-11-18", headers=headers)
    ).json()

    assert body["timeline"] == []
    assert [item["raw_text"] for item in body["pending_entries"]] == ["删掉的活动"]
    assert body["pending_entries"][0]["status"] == "parsed"


async def test_pending_entries_order_and_timezone_boundary(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    # 上海时区：15:59Z = 当日 23:59；01:00Z = 当日 09:00；16:00Z = 次日 00:00
    await _seed_entry(
        user_id,
        input_at=datetime(2026, 11, 18, 15, 59, tzinfo=timezone.utc),
        status="failed",
        raw_text="深夜",
    )
    await _seed_entry(
        user_id,
        input_at=datetime(2026, 11, 18, 1, 0, tzinfo=timezone.utc),
        status="failed",
        raw_text="凌晨",
    )
    await _seed_entry(
        user_id,
        input_at=datetime(2026, 11, 18, 16, 0, tzinfo=timezone.utc),
        status="failed",
        raw_text="次日",
    )

    body = (
        await client.get("/api/v1/stats/day?date=2026-11-18", headers=headers)
    ).json()

    assert [item["raw_text"] for item in body["pending_entries"]] == ["凌晨", "深夜"]


async def test_entry_with_two_activities_repeats_entry_context(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    today = datetime(2026, 11, 18, 2, 0, tzinfo=timezone.utc)

    entry_id = await _seed_entry(
        user_id,
        input_at=today,
        raw_text="上午跑步，下午开会",
        activity={"occurred_at": today, "title": "跑步"},
    )
    async with SessionLocal() as session:
        session.add(
            Activity(
                entry_id=entry_id,
                user_id=uuid.UUID(user_id),
                occurred_at=today.replace(hour=6),
                title="开会",
                category="工作",
                behavior_kind="did",
                behavior_key="开会",
                duration_minutes=60,
                outcomes=[],
                time_of_day="afternoon",
                time_precision="period",
            )
        )
        await session.commit()

    body = (
        await client.get("/api/v1/stats/day?date=2026-11-18", headers=headers)
    ).json()

    assert [item["title"] for item in body["timeline"]] == ["跑步", "开会"]
    assert {item["entry_id"] for item in body["timeline"]} == {str(entry_id)}
    assert {item["raw_text"] for item in body["timeline"]} == {"上午跑步，下午开会"}


async def test_pending_entries_are_not_capped_at_100(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    base = datetime(2026, 11, 18, 0, 0, tzinfo=timezone.utc)

    async with SessionLocal() as session:
        session.add_all(
            [
                Entry(
                    user_id=uuid.UUID(user_id),
                    raw_text=f"批量{index}",
                    request_id=uuid.uuid4().hex,
                    input_at=base + timedelta(seconds=index),
                    status="failed",
                )
                for index in range(101)
            ]
        )
        await session.commit()

    body = (
        await client.get("/api/v1/stats/day?date=2026-11-18", headers=headers)
    ).json()

    pending = body["pending_entries"]
    assert len(pending) == 101
    assert pending[0]["raw_text"] == "批量0"
    assert pending[-1]["raw_text"] == "批量100"


async def test_soft_deleted_entry_excluded_from_pending(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    today = datetime(2026, 11, 18, 2, 0, tzinfo=timezone.utc)

    await _seed_entry(user_id, input_at=today, status="failed", raw_text="被删的条目")
    async with SessionLocal() as session:
        entry_id = await session.scalar(
            select(Entry.id).where(
                Entry.user_id == uuid.UUID(user_id),
                Entry.raw_text == "被删的条目",
            )
        )
        await session.execute(
            update(Entry)
            .where(Entry.id == entry_id)
            .values(deleted_at=datetime(2026, 11, 18, 3, 0, tzinfo=timezone.utc))
        )
        await session.commit()

    body = (
        await client.get("/api/v1/stats/day?date=2026-11-18", headers=headers)
    ).json()

    assert body["timeline"] == []
    assert [item["raw_text"] for item in body["pending_entries"]] == []


async def test_pending_entries_tie_break_by_id(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    at = datetime(2026, 11, 18, 2, 0, tzinfo=timezone.utc)

    async with SessionLocal() as session:
        session.add_all(
            [
                Entry(
                    id=uuid.UUID(int=index),
                    user_id=uuid.UUID(user_id),
                    raw_text=f"并列{index}",
                    request_id=uuid.uuid4().hex,
                    input_at=at,
                    status="failed",
                )
                for index in (1, 2)
            ]
        )
        await session.commit()

    body = (
        await client.get("/api/v1/stats/day?date=2026-11-18", headers=headers)
    ).json()

    assert [item["id"] for item in body["pending_entries"]] == [
        str(uuid.UUID(int=1)),
        str(uuid.UUID(int=2)),
    ]


async def test_pending_entries_include_lower_day_boundary(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    await _seed_entry(
        user_id,
        input_at=datetime(2026, 11, 17, 16, 0, tzinfo=timezone.utc),
        status="failed",
        raw_text="零点整",
    )

    body = (
        await client.get("/api/v1/stats/day?date=2026-11-18", headers=headers)
    ).json()

    assert [item["raw_text"] for item in body["pending_entries"]] == ["零点整"]
    assert body["pending_entries"][0]["input_at"].startswith("2026-11-17T16:00")
    assert body["pending_entries"][0]["id"]
