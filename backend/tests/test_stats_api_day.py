import uuid
from datetime import datetime, timedelta, timezone

from httpx import AsyncClient

from app.db import SessionLocal
from app.models.activity import Activity
from app.models.entry import Entry
from app.models.user import User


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
            raw_text="测试记录",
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


async def test_day_stats_aggregates_and_excludes_deleted(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    local_2330 = datetime(2026, 11, 16, 15, 30, tzinfo=timezone.utc)  # 上海 23:30
    await _seed(user_id, local_2330, title="开会", category="工作", duration_minutes=120, mood_score=-1)
    await _seed(
        user_id,
        local_2330 + timedelta(minutes=10),
        title="没玩手机",
        category="休息娱乐",
        behavior_kind="did_not",
        behavior_key="玩手机",
        valence="positive",
    )
    await _seed(
        user_id,
        local_2330 + timedelta(days=1, minutes=5),
        title="第二天",
        category="运动",
        duration_minutes=30,
    )

    resp = await client.get("/api/v1/stats/day?date=2026-11-16", headers=headers)
    assert resp.status_code == 200
    body = resp.json()
    assert body["date"] == "2026-11-16"
    assert body["did_count"] == 1
    assert body["did_not_count"] == 1
    assert body["total_duration_minutes"] == 120
    assert body["self_control_count"] == 1
    assert body["mood_average"] == -1.0
    assert [item["category"] for item in body["categories"]] == ["工作"]
    assert body["missing_duration_count"] == 0
    assert all(item["title"] != "第二天" for item in body["timeline"])


async def test_day_stats_requires_auth(client: AsyncClient):
    resp = await client.get("/api/v1/stats/day?date=2026-11-16")
    assert resp.status_code == 401
