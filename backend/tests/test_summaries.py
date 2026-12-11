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
                duration_minutes=fields.get("duration_minutes"),
                mood_score=fields.get("mood_score"),
                valence=fields.get("valence"),
                tags=fields.get("tags", []),
            )
        )
        await session.commit()


async def test_generate_and_cache_summary(client: AsyncClient, fake_llm):
    fake_llm.responses = [
        {
            "content": (
                "本周整体不错，运动 2 次，情绪偏正面。周三晚上跑步 30 分钟，"
                "周四上午开会 60 分钟，整体节奏比上周更稳定，建议下周继续保持这个节奏，"
                "并留意晚上刷手机的时间。"
            )
        }
    ]
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    monday = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)
    await _seed(user_id, monday, title="跑步", category="运动", duration_minutes=30, mood_score=2)
    await _seed(user_id, monday + timedelta(days=1), title="开会", category="工作", duration_minutes=60)

    first = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "week", "period_start": "2026-11-16"},
        headers=headers,
    )
    assert first.status_code == 200, first.text
    assert "运动 2 次" in first.json()["content"]

    cached = await client.get(
        "/api/v1/summaries?period_type=week&period_start=2026-11-16", headers=headers
    )
    assert cached.status_code == 200
    assert cached.json()["content"] == first.json()["content"]
    assert len(fake_llm.calls) == 1


async def test_insufficient_data_returns_422(client: AsyncClient, fake_llm):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await _seed(user_id, datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc))
    resp = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "week", "period_start": "2026-11-16"},
        headers=headers,
    )
    assert resp.status_code == 422
    assert resp.json()["code"] == "INSUFFICIENT_DATA"
    assert fake_llm.calls == []


async def test_missing_summary_returns_404(client: AsyncClient):
    token, _ = await _register(client)
    resp = await client.get(
        "/api/v1/summaries?period_type=day&period_start=2026-11-16",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert resp.status_code == 404


async def test_month_summary_normalizes_period_start(client: AsyncClient, fake_llm):
    fake_llm.responses = [
        {
            "content": (
                "本月总结内容：运动与工作都有安排，整体节奏比较稳定。前两周跑步 4 次，"
                "每次 30 分钟；后两周开会较多，晚上加班 3 次，建议下月把运动安排在早上，"
                "避免被工作挤掉，并记录每次运动后的感受。"
            )
        }
    ]
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    monday = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)
    await _seed(user_id, monday, title="跑步", category="运动")
    await _seed(user_id, monday + timedelta(days=1), title="开会", category="工作")

    first = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "month", "period_start": "2026-11-20"},
        headers=headers,
    )
    assert first.status_code == 200
    assert first.json()["period_start"] == "2026-11-01"
    second = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "month", "period_start": "2026-11-01"},
        headers=headers,
    )
    assert second.status_code == 200
    assert len(fake_llm.calls) == 1


async def test_summary_prompt_includes_previous_period(client: AsyncClient, fake_llm):
    fake_llm.responses = [
        {
            "content": (
                "对比上一周期有进步，运动频率提升，继续保持当前节奏。上周跑步 2 次，"
                "本周跑步 3 次；开会时间从 5 小时降到 3 小时，晚上刷手机的次数也减少了，"
                "建议下周把运动固定到周一和周四晚上。"
            )
        }
    ]
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    monday = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)
    await _seed(user_id, monday - timedelta(days=7), title="上周跑步", category="运动")
    await _seed(user_id, monday, title="本周跑步", category="运动")
    await _seed(user_id, monday + timedelta(days=1), title="本周开会", category="工作")

    resp = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "week", "period_start": "2026-11-16"},
        headers=headers,
    )
    assert resp.status_code == 200
    user_message = fake_llm.calls[0][1]["content"]
    assert "上一周期" in user_message

async def test_summary_prompt_includes_plan(client: AsyncClient, fake_llm):
    fake_llm.responses = [{"content": "【上期对照】上期没有复盘，本期建立基线。【本期事实】本期计划是写完产品分析，状态为未完成，原因是刷视频；当天还记录了学习、运动和刷视频。【正负模式】正面：有学习和运动记录；负面：计划被刷视频替代。【建议】如果晚上想刷视频，就先打开文档写十分钟。【下期观察】观察计划完成情况。"}]
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await client.put(
        "/api/v1/plans/2026-11-16",
        json={"title": "写完产品分析", "expected_minutes": 60},
        headers=headers,
    )
    await client.post(
        "/api/v1/plans/2026-11-16/check",
        json={"status": "missed", "blocker": "刷视频"},
        headers=headers,
    )
    await _seed(
        user_id,
        datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc),
        title="刷视频",
        category="休息娱乐",
    )
    await _seed(
        user_id,
        datetime(2026, 11, 16, 3, 0, tzinfo=timezone.utc),
        title="学习",
        category="学习",
    )
    await _seed(
        user_id,
        datetime(2026, 11, 16, 4, 0, tzinfo=timezone.utc),
        title="运动",
        category="运动",
    )

    resp = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "day", "period_start": "2026-11-16"},
        headers=headers,
    )
    assert resp.status_code == 200
    user_message = fake_llm.calls[0][1]["content"]
    assert "计划：" in user_message
    assert "写完产品分析" in user_message
    assert "missed" in user_message
    assert "刷视频" in user_message


