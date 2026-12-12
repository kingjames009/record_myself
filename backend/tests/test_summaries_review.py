import types
import uuid
from datetime import date, datetime, timedelta, timezone

from httpx import AsyncClient

from app.db import SessionLocal
from app.models.activity import Activity
from app.models.entry import Entry
from app.models.summary import Summary
from app.services import summaries


async def _register(client: AsyncClient) -> tuple[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    body = resp.json()
    return body["access_token"], body["user"]["id"]


async def _seed_activity(user_id: str, occurred_at: datetime, title: str, **fields) -> None:
    async with SessionLocal() as session:
        entry = Entry(
            user_id=uuid.UUID(user_id),
            raw_text=f"原话：{title}",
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
                title=title,
                category=fields.get("category", "休息娱乐"),
                behavior_kind=fields.get("behavior_kind", "did"),
                behavior_key=fields.get("behavior_key", title),
                duration_minutes=fields.get("duration_minutes"),
                time_of_day=fields.get("time_of_day", "evening"),
                time_precision=fields.get("time_precision", "period"),
                detail=fields.get("detail"),
                tags=fields.get("tags", []),
                outcomes=fields.get("outcomes", []),
            )
        )
        await session.commit()


async def _seed_previous_review(user_id: str, period_start: str, content: str) -> None:
    async with SessionLocal() as session:
        session.add(
            Summary(
                user_id=uuid.UUID(user_id),
                period_type="week",
                period_start=datetime.fromisoformat(period_start).date(),
                content=content,
                model="test",
                prompt_version="m4-v1",
            )
        )
        await session.commit()


FIVE_SECTIONS = """【上期对照】上期没有复盘，本期建立基线。
【本期事实】晚上刷短视频 5 次，共 6 小时。
【正负模式】负面：晚上刷短视频；正面：跑步 1 次。
【建议】1. 触发场景：下班回家后；动作：把手机放客厅充电；怎么衡量：21 点后不碰手机。
【下期观察】21 点后刷短视频 ≤ 3 次。"""


async def test_review_returns_sections_and_enriched_payload(client: AsyncClient, fake_llm):
    fake_llm.responses = [{"content": FIVE_SECTIONS}]
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    monday = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)

    await _seed_activity(
        user_id, monday, "刷短视频", duration_minutes=120, time_of_day="evening",
        detail="下班躺床上", tags=["下班后"], outcomes=["感觉不错"],
    )
    await _seed_activity(
        user_id, monday + timedelta(days=1), "刷短视频", duration_minutes=60,
        time_of_day="evening",
    )
    await _seed_activity(
        user_id, monday + timedelta(days=2), "跑步", category="运动",
        duration_minutes=30, time_of_day="morning",
    )
    await _seed_previous_review(
        user_id, "2026-11-09", "上期观察：21 点后刷短视频 ≤ 3 次。"
    )

    resp = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "week", "period_start": "2026-11-16"},
        headers=headers,
    )
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert [item["title"] for item in body["sections"]] == [
        "上期对照", "本期事实", "正负模式", "建议", "下期观察",
    ]
    assert body["sections"][0]["body"].startswith("上期没有复盘")

    user_message = fake_llm.calls[0][1]["content"]
    assert "时段" in user_message
    assert "最近活动" in user_message
    assert "21 点后刷短视频 ≤ 3 次" in user_message
    assert "下班躺床上" in user_message
    assert "标签：下班后" in user_message
    assert "效果：感觉不错" in user_message


async def test_recent_activities_take_last_30_not_first_30(client: AsyncClient, fake_llm):
    fake_llm.responses = [{"content": FIVE_SECTIONS}]
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    start = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)
    for index in range(35):
        await _seed_activity(
            user_id, start + timedelta(minutes=index), f"a{index:02d}", category="其他",
            behavior_key="活动",
        )

    resp = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "week", "period_start": "2026-11-16"},
        headers=headers,
    )
    assert resp.status_code == 200
    user_message = fake_llm.calls[0][1]["content"]
    assert "a34" in user_message
    assert "a04" not in user_message
    assert user_message.index("a34") < user_message.index("a05")
    assert "上期复盘（原文，最多 800 字）：\n无" in user_message


async def test_old_summary_without_sections_falls_back(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    monday = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)
    await _seed_activity(user_id, monday, "跑步", category="运动")
    await _seed_activity(user_id, monday + timedelta(days=1), "开会", category="工作")
    async with SessionLocal() as session:
        session.add(
            Summary(
                user_id=uuid.UUID(user_id),
                period_type="week",
                period_start=monday.date(),
                content="旧版总结，没有分节标题，但内容足够长，可以正常显示。",
                model="test",
                prompt_version="m4-v1",
                source_updated_at=monday,
            )
        )
        await session.commit()

    resp = await client.get(
        "/api/v1/summaries?period_type=week&period_start=2026-11-16", headers=headers
    )
    assert resp.status_code == 200
    assert resp.json()["sections"] == []
    assert "旧版总结" in resp.json()["content"]


def test_summary_prompt_is_five_sections():
    assert summaries.SUMMARY_PROMPT_VERSION == "m4-v4"
    for title in ("【上期对照】", "【本期事实】", "【正负模式】", "【建议】", "【下期观察】"):
        assert title in summaries.SYSTEM_PROMPT


def test_previous_period_start():
    assert summaries._previous_period_start("day", date(2026, 11, 16)) == date(2026, 11, 15)
    assert summaries._previous_period_start("week", date(2026, 11, 16)) == date(2026, 11, 9)
    assert summaries._previous_period_start("month", date(2026, 11, 1)) == date(2026, 10, 1)
    assert summaries._previous_period_start("month", date(2026, 1, 1)) == date(2025, 12, 1)


async def test_behavior_lines_include_all_slots_and_metrics(client: AsyncClient, fake_llm):
    fake_llm.responses = [{"content": FIVE_SECTIONS}]
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    monday = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)
    await _seed_activity(
        user_id, monday, "刷短视频", duration_minutes=120, time_of_day="evening"
    )
    await _seed_activity(
        user_id, monday + timedelta(days=1), "刷短视频", duration_minutes=30,
        time_of_day="unknown", time_precision="period",
    )

    resp = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "week", "period_start": "2026-11-16"},
        headers=headers,
    )
    assert resp.status_code == 200, resp.text
    user_message = fake_llm.calls[0][1]["content"]
    assert "晚上(did1/120m,not0)" in user_message
    assert "未注明(did1/30m,not0)" in user_message


async def test_previous_review_capped_at_800_chars(client: AsyncClient, fake_llm):
    fake_llm.responses = [{"content": FIVE_SECTIONS}]
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    monday = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)
    await _seed_activity(user_id, monday, "刷短视频", duration_minutes=120)
    await _seed_activity(user_id, monday + timedelta(days=1), "跑步", category="运动")
    await _seed_previous_review(user_id, "2026-11-09", "x" * 900)

    resp = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "week", "period_start": "2026-11-16"},
        headers=headers,
    )
    assert resp.status_code == 200, resp.text
    user_message = fake_llm.calls[0][1]["content"]
    assert "x" * 800 in user_message
    assert "x" * 801 not in user_message


def test_time_label_table():
    occurred_at = datetime(2026, 11, 16, 2, 24, tzinfo=timezone.utc)
    cases = [
        ("minute", "exact", "11/16 10:24"),
        ("hour", "exact", "11/16 10 点左右"),
        ("period", "evening", "11/16 晚上"),
        ("period", "unknown", "11/16 未注明"),
        ("day", "unknown", "11/16 当天"),
    ]
    for precision, time_of_day, expected in cases:
        activity = types.SimpleNamespace(
            occurred_at=occurred_at, time_precision=precision, time_of_day=time_of_day
        )
        assert summaries._time_label(activity, "Asia/Shanghai") == expected


def test_split_sections_parses_multiline_and_crlf():
    content = "【上期对照】第一行\r\n第二行\r\n【本期事实】事实\r\n"
    sections = summaries.split_sections(content)
    assert [item["title"] for item in sections] == ["上期对照", "本期事实"]
    assert sections[0]["body"] == "第一行\n第二行"
    assert sections[1]["body"] == "事实"
    assert summaries.split_sections("旧版总结，没有分节标题。") == []


async def test_short_content_returns_502(client: AsyncClient, fake_llm):
    fake_llm.responses = [{"content": "太短"}]
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    monday = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)
    await _seed_activity(user_id, monday, "跑步", category="运动")
    await _seed_activity(user_id, monday + timedelta(days=1), "开会", category="工作")

    resp = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "week", "period_start": "2026-11-16"},
        headers=headers,
    )
    assert resp.status_code == 502
    assert resp.json()["code"] == "SUMMARY_FAILED"


async def test_non_string_content_returns_502(client: AsyncClient, fake_llm):
    fake_llm.responses = [{"content": {"bad": "x" * 100}}]
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    monday = datetime(2026, 11, 16, 2, 0, tzinfo=timezone.utc)
    await _seed_activity(user_id, monday, "跑步", category="运动")
    await _seed_activity(user_id, monday + timedelta(days=1), "开会", category="工作")

    resp = await client.post(
        "/api/v1/summaries/generate",
        json={"period_type": "week", "period_start": "2026-11-16"},
        headers=headers,
    )
    assert resp.status_code == 502
    assert resp.json()["code"] == "SUMMARY_FAILED"


