import uuid

from httpx import AsyncClient


async def _headers(client: AsyncClient) -> dict[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    return {"Authorization": f"Bearer {resp.json()['access_token']}"}


async def test_creates_activity_from_llm(client: AsyncClient, fake_llm):
    fake_llm.responses = [
        {
            "activities": [
                {
                    "occurred_at": "2026-11-16T11:40:00+08:00",
                    "time_precision": "minute",
                    "time_of_day": "exact",
                    "title": "散步 30 分钟",
                    "behavior_kind": "did",
                    "behavior_key": "散步",
                    "category": "运动",
                    "duration_minutes": 30,
                    "components": [{"label": "散步", "role": "main"}],
                    "outcomes": ["神清气爽"],
                    "intensity": "low",
                    "mood_score": 2,
                    "valence": "positive",
                }
            ]
        }
    ]
    headers = await _headers(client)
    resp = await client.post(
        "/api/v1/entries",
        json={"text": "刚锻炼了30分钟，散步为主", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    assert resp.status_code == 201
    body = resp.json()
    assert body["status"] == "parsed"
    assert len(body["activities"]) == 1
    assert body["activities"][0]["components"][0]["label"] == "散步"
    assert body["activities"][0]["outcomes"] == ["神清气爽"]


async def test_llm_failure_keeps_entry_as_failed(client: AsyncClient, fake_llm):
    from app.services.llm import LlmError

    fake_llm.responses = [LlmError("timeout")]
    headers = await _headers(client)
    resp = await client.post(
        "/api/v1/entries",
        json={"text": "刚跑步了", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    assert resp.status_code == 201
    body = resp.json()
    assert body["status"] == "failed"
    assert body["activities"] == []
    assert body["raw_text"] == "刚跑步了"


async def test_prompt_version_recorded(client: AsyncClient, fake_llm):
    from sqlalchemy import select

    from app.db import SessionLocal
    from app.models.entry import Entry
    from app.services import prompt

    fake_llm.responses = [
        {
            "activities": [
                {
                    "occurred_at": "2026-11-16T11:40:00+08:00",
                    "title": "跑步",
                    "category": "运动",
                }
            ]
        }
    ]
    headers = await _headers(client)
    resp = await client.post(
        "/api/v1/entries",
        json={"text": "刚跑步了", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    entry_id = uuid.UUID(resp.json()["id"])

    async with SessionLocal() as session:
        entry = await session.scalar(select(Entry).where(Entry.id == entry_id))
        assert entry.status == "parsed"
        assert entry.prompt_version == prompt.PROMPT_VERSION
        assert entry.llm_model


async def test_failure_persists_error_message(client: AsyncClient, fake_llm):
    from sqlalchemy import select

    from app.db import SessionLocal
    from app.models.entry import Entry
    from app.services.llm import LlmError

    fake_llm.responses = [LlmError("模型超时")]
    headers = await _headers(client)
    resp = await client.post(
        "/api/v1/entries",
        json={"text": "刚跑步了", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    entry_id = uuid.UUID(resp.json()["id"])

    async with SessionLocal() as session:
        entry = await session.scalar(select(Entry).where(Entry.id == entry_id))
        assert entry.status == "failed"
        assert entry.error_message is not None and "模型超时" in entry.error_message
        assert entry.raw_text == "刚跑步了"


async def test_patch_failure_drops_stale_ai_activities(client: AsyncClient, fake_llm):
    from app.services.llm import LlmError

    headers = await _headers(client)
    fake_llm.responses = [
        {
            "activities": [
                {
                    "occurred_at": "2026-11-16T11:40:00+08:00",
                    "title": "旧活动",
                    "category": "其他",
                }
            ]
        }
    ]
    created = await client.post(
        "/api/v1/entries",
        json={"text": "旧原文", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    entry_id = created.json()["id"]

    fake_llm.responses = [LlmError("坏了")]
    resp = await client.patch(
        f"/api/v1/entries/{entry_id}", json={"raw_text": "新原文"}, headers=headers
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["status"] == "failed"
    assert body["raw_text"] == "新原文"
    assert body["activities"] == []


async def test_unexpected_error_marks_failed(client: AsyncClient, fake_llm):
    fake_llm.responses = [RuntimeError("boom")]
    headers = await _headers(client)
    resp = await client.post(
        "/api/v1/entries",
        json={"text": "刚跑步了", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    assert resp.status_code == 201
    assert resp.json()["status"] == "failed"

async def test_second_entry_receives_recent_context(client: AsyncClient, fake_llm):
    from datetime import datetime, timezone

    now = datetime.now(timezone.utc).isoformat()
    fake_llm.responses = [
        {
            "activities": [
                {
                    "occurred_at": now,
                    "title": "学习《动手学深度学习》40分钟",
                    "behavior_kind": "did",
                    "behavior_key": "学习《动手学深度学习》",
                    "category": "学习",
                    "duration_minutes": 40,
                }
            ]
        },
        {
            "activities": [
                {
                    "occurred_at": now,
                    "title": "继续《动手学深度学习》操作25分钟",
                    "behavior_kind": "did",
                    "behavior_key": "跟书操作深度学习",
                    "category": "学习",
                    "duration_minutes": 25,
                }
            ]
        },
    ]
    headers = await _headers(client)
    first = await client.post(
        "/api/v1/entries",
        json={"text": "学了《动手学深度学习》40分钟", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    assert first.status_code == 201
    second = await client.post(
        "/api/v1/entries",
        json={"text": "又操作了25分钟", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    assert second.status_code == 201
    user_message = fake_llm.calls[1][1]["content"]
    assert "最近记录" in user_message
    assert "学习《动手学深度学习》40分钟" in user_message
    assert "当前输入：又操作了25分钟" in user_message
