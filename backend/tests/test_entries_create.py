import asyncio
import uuid
from datetime import datetime, timezone

from httpx import AsyncClient

from app.db import SessionLocal
from app.models.entry import Entry


async def _auth_headers(client: AsyncClient) -> dict[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    return {"Authorization": f"Bearer {resp.json()['access_token']}"}


async def _soft_delete_entry(entry_id: str) -> None:
    # Task 12 才会有 DELETE /entries/{id}，这里直接写入 deleted_at 做等价软删除。
    async with SessionLocal() as session:
        entry = await session.get(Entry, uuid.UUID(entry_id))
        assert entry is not None
        entry.deleted_at = datetime.now(timezone.utc)
        await session.commit()


async def test_create_entry_returns_parsed_entry(client: AsyncClient):
    headers = await _auth_headers(client)
    resp = await client.post(
        "/api/v1/entries",
        json={"text": "刚锻炼了30分钟，散步为主", "request_id": "r1"},
        headers=headers,
    )
    assert resp.status_code == 201
    body = resp.json()
    assert body["raw_text"] == "刚锻炼了30分钟，散步为主"
    assert body["status"] == "parsed"
    assert body["activities"] == []


async def test_create_entry_is_idempotent(client: AsyncClient):
    headers = await _auth_headers(client)
    payload = {"text": "跑步", "request_id": "same-id"}
    first = await client.post("/api/v1/entries", json=payload, headers=headers)
    second = await client.post("/api/v1/entries", json=payload, headers=headers)
    assert first.status_code == 201
    assert second.status_code == 200
    assert first.json()["id"] == second.json()["id"]


async def test_create_entry_rejects_empty_text(client: AsyncClient):
    headers = await _auth_headers(client)
    for text in ("", "   ", "\t\n"):
        resp = await client.post(
            "/api/v1/entries", json={"text": text, "request_id": "r2"}, headers=headers
        )
        assert resp.status_code == 422, text


async def test_create_entry_requires_auth(client: AsyncClient):
    resp = await client.post("/api/v1/entries", json={"text": "x", "request_id": "r3"})
    assert resp.status_code == 401


async def test_concurrent_same_request_id_is_idempotent(client: AsyncClient):
    headers = await _auth_headers(client)
    payload = {"text": "并发记录", "request_id": "concurrent-1"}

    async def create():
        return await client.post("/api/v1/entries", json=payload, headers=headers)

    first, second = await asyncio.gather(create(), create())
    statuses = sorted([first.status_code, second.status_code])
    assert statuses == [200, 201]
    assert first.json()["id"] == second.json()["id"]


async def test_recreate_same_request_id_after_delete(client: AsyncClient):
    headers = await _auth_headers(client)
    payload = {"text": "删除后重建", "request_id": "recreate-1"}
    created = await client.post("/api/v1/entries", json=payload, headers=headers)
    entry_id = created.json()["id"]
    await _soft_delete_entry(entry_id)

    rebuilt = await client.post("/api/v1/entries", json=payload, headers=headers)
    assert rebuilt.status_code == 201
    assert rebuilt.json()["id"] != entry_id


async def test_concurrent_same_request_id_waits_for_parse(client: AsyncClient, fake_llm):
    import asyncio

    from app.services.llm import JsonLlm

    class SlowLlm:
        async def complete_json(self, messages):
            await asyncio.sleep(0.5)
            return {"activities": []}

    from app.api.deps import get_llm
    from app.main import app as fastapi_app

    fastapi_app.dependency_overrides[get_llm] = lambda: SlowLlm()
    try:
        headers = await _auth_headers(client)
        payload = {"text": "并发解析", "request_id": "concurrent-parse-1"}

        async def create():
            return await client.post("/api/v1/entries", json=payload, headers=headers)

        first, second = await asyncio.gather(create(), create())
        statuses = sorted([first.status_code, second.status_code])
        assert statuses == [200, 201]
        assert first.json()["id"] == second.json()["id"]
        assert first.json()["status"] == "parsed"
        assert second.json()["status"] == "parsed"
    finally:
        fastapi_app.dependency_overrides.pop(get_llm, None)
