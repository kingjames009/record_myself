import uuid
from datetime import datetime, timezone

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


async def _seed(
    user_id: str,
    occurred_at: datetime,
    *,
    deleted: bool = False,
    delete_entry_only: bool = False,
    delete_activity_only: bool = False,
) -> None:
    entry_deleted = deleted or delete_entry_only
    activity_deleted = deleted or delete_activity_only
    async with SessionLocal() as session:
        entry = Entry(
            user_id=uuid.UUID(user_id),
            raw_text="测试",
            request_id=uuid.uuid4().hex,
            input_at=occurred_at,
            status="parsed",
            deleted_at=occurred_at if entry_deleted else None,
        )
        session.add(entry)
        await session.flush()
        session.add(
            Activity(
                entry_id=entry.id,
                user_id=uuid.UUID(user_id),
                occurred_at=occurred_at,
                title="活动",
                category="其他",
                deleted_at=occurred_at if activity_deleted else None,
            )
        )
        await session.commit()


async def test_deleted_entry_and_activity_excluded(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    # 上海 2026-11-17 00:30（UTC 16:30）归 17 号
    await _seed(user_id, datetime(2026, 11, 16, 16, 30, tzinfo=timezone.utc))
    await _seed(user_id, datetime(2026, 11, 16, 16, 40, tzinfo=timezone.utc), deleted=True)

    day = await client.get("/api/v1/stats/day?date=2026-11-17", headers=headers)
    assert day.json()["did_count"] == 1


async def test_single_side_soft_delete_entry_only_excluded(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await _seed(
        user_id,
        datetime(2026, 11, 16, 4, 0, tzinfo=timezone.utc),
        delete_entry_only=True,
    )
    resp = await client.get("/api/v1/stats/day?date=2026-11-16", headers=headers)
    assert resp.json()["did_count"] == 0


async def test_single_side_soft_delete_activity_only_excluded(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await _seed(
        user_id,
        datetime(2026, 11, 16, 4, 0, tzinfo=timezone.utc),
        delete_activity_only=True,
    )
    resp = await client.get("/api/v1/stats/day?date=2026-11-16", headers=headers)
    assert resp.json()["did_count"] == 0


async def test_cross_user_isolated(client: AsyncClient):
    token_a, user_a = await _register(client)
    _, user_b = await _register(client)
    await _seed(user_b, datetime(2026, 11, 16, 4, 0, tzinfo=timezone.utc))

    resp = await client.get(
        "/api/v1/stats/day?date=2026-11-16",
        headers={"Authorization": f"Bearer {token_a}"},
    )
    assert resp.json()["did_count"] == 0
