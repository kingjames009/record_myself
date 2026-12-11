import uuid
from datetime import datetime, timezone
from zoneinfo import ZoneInfo

from httpx import AsyncClient
from sqlalchemy import select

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
    return body["access_token"], body["user"]["email"]


async def _seed_entry(email: str, when: datetime) -> str:
    async with SessionLocal() as session:
        user = await session.scalar(select(User).where(User.email == email))
        entry = Entry(
            user_id=user.id,
            raw_text="测试记录",
            request_id=uuid.uuid4().hex,
            input_at=when,
            status="parsed",
        )
        session.add(entry)
        await session.commit()
        await session.refresh(entry)
        return str(entry.id)


async def test_list_entries_by_date(client: AsyncClient):
    token, email = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await client.post("/api/v1/entries", json={"text": "今天的记录", "request_id": "a"}, headers=headers)

    shanghai_today = datetime.now(ZoneInfo("Asia/Shanghai")).date().isoformat()
    resp = await client.get(f"/api/v1/entries?date={shanghai_today}", headers=headers)
    assert resp.status_code == 200
    assert len(resp.json()["items"]) >= 1


async def test_cannot_read_other_users_entry(client: AsyncClient):
    token_a, email_a = await _register(client)
    token_b, _ = await _register(client)
    entry_id = await _seed_entry(email_a, datetime.now(timezone.utc))

    resp = await client.get(
        f"/api/v1/entries/{entry_id}", headers={"Authorization": f"Bearer {token_b}"}
    )
    assert resp.status_code == 404


async def test_missing_entry_returns_404(client: AsyncClient):
    token, _ = await _register(client)
    resp = await client.get(
        f"/api/v1/entries/{uuid.uuid4()}", headers={"Authorization": f"Bearer {token}"}
    )
    assert resp.status_code == 404


async def test_list_pagination_returns_next_cursor(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await client.post(
        "/api/v1/entries", json={"text": "第一条", "request_id": "p1"}, headers=headers
    )
    await client.post(
        "/api/v1/entries", json={"text": "第二条", "request_id": "p2"}, headers=headers
    )

    shanghai_today = datetime.now(ZoneInfo("Asia/Shanghai")).date().isoformat()
    first_page = await client.get(
        f"/api/v1/entries?date={shanghai_today}&limit=1", headers=headers
    )
    assert first_page.status_code == 200
    body = first_page.json()
    assert len(body["items"]) == 1
    assert body["next_cursor"] is not None

    second_page = await client.get(
        f"/api/v1/entries?date={shanghai_today}&limit=1&cursor={body['next_cursor']}",
        headers=headers,
    )
    assert second_page.status_code == 200
    assert len(second_page.json()["items"]) == 1
    assert second_page.json()["items"][0]["id"] != body["items"][0]["id"]


async def test_soft_deleted_activity_is_hidden(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    created = await client.post(
        "/api/v1/entries", json={"text": "有活动的条目", "request_id": "soft-1"}, headers=headers
    )
    entry_id = created.json()["id"]

    async with SessionLocal() as session:
        entry = await session.scalar(select(Entry).where(Entry.id == uuid.UUID(entry_id)))
        session.add(
            Activity(
                entry_id=entry.id,
                user_id=entry.user_id,
                occurred_at=datetime.now(timezone.utc),
                title="会被软删",
                category="其他",
                deleted_at=datetime.now(timezone.utc),
            )
        )
        await session.commit()

    detail = await client.get(f"/api/v1/entries/{entry_id}", headers=headers)
    assert detail.status_code == 200
    assert detail.json()["activities"] == []
