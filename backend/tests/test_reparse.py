import uuid

from httpx import AsyncClient


async def _setup(client: AsyncClient, fake_llm):
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    headers = {"Authorization": f"Bearer {resp.json()['access_token']}"}
    return headers


async def test_reparse_replaces_ai_activities_keeps_manual(client: AsyncClient, fake_llm):
    headers = await _setup(client, fake_llm)
    fake_llm.responses = [
        {
            "activities": [
                {
                    "occurred_at": "2026-11-16T11:40:00+08:00",
                    "title": "第一次解析",
                    "category": "其他",
                }
            ]
        }
    ]
    created = await client.post(
        "/api/v1/entries",
        json={"text": "原始输入", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    entry_id = created.json()["id"]

    manual = await client.post(
        "/api/v1/activities",
        json={
            "entry_id": entry_id,
            "occurred_at": "2026-11-16T12:00:00+08:00",
            "title": "手动补充",
            "category": "其他",
        },
        headers=headers,
    )
    assert manual.status_code == 201

    fake_llm.responses = [
        {
            "activities": [
                {
                    "occurred_at": "2026-11-16T11:40:00+08:00",
                    "title": "第二次解析",
                    "category": "其他",
                }
            ]
        }
    ]
    resp = await client.post(f"/api/v1/entries/{entry_id}/reparse", headers=headers)
    assert resp.status_code == 200
    titles = [item["title"] for item in resp.json()["activities"]]
    assert "第二次解析" in titles
    assert "手动补充" in titles
    assert "第一次解析" not in titles


async def test_reparse_failure_keeps_entry_and_old_activities(client: AsyncClient, fake_llm):
    from app.services.llm import LlmError

    headers = await _setup(client, fake_llm)
    fake_llm.responses = [
        {
            "activities": [
                {
                    "occurred_at": "2026-11-16T11:40:00+08:00",
                    "title": "原活动",
                    "category": "其他",
                }
            ]
        }
    ]
    created = await client.post(
        "/api/v1/entries",
        json={"text": "原始输入", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    entry_id = created.json()["id"]

    fake_llm.responses = [LlmError("boom")]
    resp = await client.post(f"/api/v1/entries/{entry_id}/reparse", headers=headers)
    assert resp.status_code == 200
    assert resp.json()["status"] == "failed"
    assert [item["title"] for item in resp.json()["activities"]] == ["原活动"]
