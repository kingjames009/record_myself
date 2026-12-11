import uuid
from datetime import datetime, timezone

from httpx import AsyncClient

from app.db import SessionLocal
from app.models.activity import Activity
from app.models.entry import Entry
from app.services import stats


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
    title: str = "活动",
    category: str = "其他",
    behavior_kind: str = "did",
    behavior_key: str | None = None,
    valence: str | None = None,
    mood_score: int | None = None,
    duration_minutes: int | None = None,
    time_of_day: str = "unknown",
    time_precision: str = "period",
    deleted: bool = False,
) -> None:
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
                title=title,
                category=category,
                behavior_kind=behavior_kind,
                behavior_key=behavior_key,
                valence=valence,
                mood_score=mood_score,
                duration_minutes=duration_minutes,
                time_of_day=time_of_day,
                time_precision=time_precision,
                deleted_at=occurred_at if deleted else None,
            )
        )
        await session.commit()


def _utc(day: int, hour: int, minute: int = 0) -> datetime:
    return datetime(2026, 11, day, hour, minute, tzinfo=timezone.utc)


async def test_week_period_aggregates_behaviors_and_trend(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    # 本周：周一 22:30 本地 = 14:30 UTC
    await _seed(
        user_id, _utc(16, 14, 30), title="刷短视频", category="休息娱乐",
        behavior_key="刷短视频", duration_minutes=120, time_of_day="exact", time_precision="minute",
    )
    await _seed(
        user_id, _utc(17, 14, 0), title="刷短视频", category="休息娱乐",
        behavior_key="刷短视频", duration_minutes=60, time_of_day="exact", time_precision="minute",
    )
    await _seed(
        user_id, _utc(18, 1, 0), title="跑步", category="运动",
        behavior_key="跑步", duration_minutes=30, time_of_day="morning",
    )
    # 上周：同行为 1 次
    await _seed(
        user_id, _utc(9, 14, 30), title="刷短视频", category="休息娱乐",
        behavior_key="刷短视频", duration_minutes=90, time_of_day="evening",
    )

    resp = await client.get(
        "/api/v1/stats/period?type=week&anchor=2026-11-18", headers=headers
    )
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert body["start"] == "2026-11-16"
    assert body["end"] == "2026-11-22"
    assert body["previous_start"] == "2026-11-09"
    assert body["previous_end"] == "2026-11-15"

    assert [item["behavior_key"] for item in body["behaviors"]] == ["刷视频", "跑步"]
    video = {item["behavior_key"]: item for item in body["behaviors"]}["刷视频"]
    assert video["did_count"] == 2
    assert video["duration_minutes"] == 180
    assert video["previous_did_count"] == 1
    assert video["last_occurred_at"] is not None
    assert video["by_time_of_day"]["evening"]["did_count"] == 2
    assert set(video["by_time_of_day"]) == {
        "morning",
        "afternoon",
        "evening",
        "night",
        "unknown",
    }
    assert len(video["trend"]) == 8
    assert video["trend"][-1]["period_start"] == "2026-11-16"
    assert video["trend"][-1]["did_count"] == 2
    assert video["trend"][-2]["did_count"] == 1

    assert body["summary"]["did_count"] == 3
    assert body["summary"]["total_duration_minutes"] == 210
    assert body["previous"]["did_count"] == 1

    categories = {item["category"]: item for item in body["categories"]}
    assert categories["休息娱乐"]["duration_minutes"] == 180
    assert categories["运动"]["duration_minutes"] == 30
    assert body["missing_duration_count"] == 0


async def test_period_missing_duration_count(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await _seed(user_id, _utc(16, 2), title="跑步", category="运动", behavior_key="跑步", duration_minutes=10)
    await _seed(user_id, _utc(16, 3), title="开会", category="工作", behavior_key="开会")

    body = (
        await client.get(
            "/api/v1/stats/period?type=week&anchor=2026-11-16",
            headers=headers,
        )
    ).json()
    assert body["missing_duration_count"] == 1
    categories = {item["category"]: item for item in body["categories"]}
    assert categories["工作"]["count"] == 1
    assert categories["工作"]["duration_minutes"] == 0


async def test_month_and_year_normalize_anchor(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    month = await client.get(
        "/api/v1/stats/period?type=month&anchor=2026-11-18", headers=headers
    )
    assert month.status_code == 200
    assert month.json()["start"] == "2026-11-01"
    assert month.json()["end"] == "2026-11-30"

    year = await client.get(
        "/api/v1/stats/period?type=year&anchor=2026-11-18", headers=headers
    )
    assert year.status_code == 200
    assert year.json()["start"] == "2026-01-01"
    assert year.json()["end"] == "2026-12-31"


async def test_period_rejects_bad_type_and_requires_auth(client: AsyncClient):
    assert (
        await client.get("/api/v1/stats/period?type=week&anchor=2026-11-18")
    ).status_code == 401
    token, _ = await _register(client)
    resp = await client.get(
        "/api/v1/stats/period?type=day&anchor=2026-11-18",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert resp.status_code == 422


async def test_period_is_user_scoped(client: AsyncClient):
    token_a, user_a = await _register(client)
    token_b, user_b = await _register(client)
    await _seed(user_a, _utc(16, 2), title="跑步", behavior_key="跑步", category="运动")
    await _seed(user_b, _utc(16, 3), title="开会", behavior_key="开会", category="工作")

    body = (
        await client.get(
            "/api/v1/stats/period?type=week&anchor=2026-11-16",
            headers={"Authorization": f"Bearer {token_a}"},
        )
    ).json()
    assert [item["behavior_key"] for item in body["behaviors"]] == ["跑步"]


async def test_month_and_year_full_contract(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    await _seed(
        user_id, _utc(17, 2), title="刷短视频", category="休息娱乐",
        behavior_key="刷短视频", duration_minutes=60,
    )
    await _seed(
        user_id, datetime(2026, 10, 20, 2, 0, tzinfo=timezone.utc),
        title="刷短视频", category="休息娱乐", behavior_key="刷短视频", duration_minutes=30,
    )
    await _seed(
        user_id, datetime(2025, 6, 15, 2, 0, tzinfo=timezone.utc),
        title="刷短视频", category="休息娱乐", behavior_key="刷短视频", duration_minutes=45,
    )

    month = (
        await client.get(
            "/api/v1/stats/period?type=month&anchor=2026-11-18", headers=headers
        )
    ).json()
    assert month["start"] == "2026-11-01"
    assert month["end"] == "2026-11-30"
    assert month["previous_start"] == "2026-10-01"
    assert month["previous_end"] == "2026-10-31"
    assert month["previous"]["did_count"] == 1
    assert len(month["behaviors"]) == 1
    month_video = month["behaviors"][0]
    assert month_video["behavior_key"] == "刷视频"
    assert month_video["did_count"] == 1
    assert month_video["previous_did_count"] == 1
    assert len(month_video["trend"]) == 8
    assert month_video["trend"][-1]["period_start"] == "2026-11-01"
    assert month_video["trend"][-1]["did_count"] == 1
    assert month_video["trend"][-2]["period_start"] == "2026-10-01"
    assert month_video["trend"][-2]["did_count"] == 1

    year = (
        await client.get(
            "/api/v1/stats/period?type=year&anchor=2026-11-18", headers=headers
        )
    ).json()
    assert year["start"] == "2026-01-01"
    assert year["end"] == "2026-12-31"
    assert year["previous_start"] == "2025-01-01"
    assert year["previous_end"] == "2025-12-31"
    assert year["previous"]["did_count"] == 1
    assert len(year["behaviors"]) == 1
    year_video = year["behaviors"][0]
    assert year_video["did_count"] == 2
    assert year_video["previous_did_count"] == 1
    assert len(year_video["trend"]) == 5
    assert year_video["trend"][-1]["period_start"] == "2026-01-01"
    assert year_video["trend"][-1]["did_count"] == 2
    assert year_video["trend"][-2]["period_start"] == "2025-01-01"
    assert year_video["trend"][-2]["did_count"] == 1


async def test_did_not_and_summary_metrics(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await _seed(
        user_id, _utc(16, 2), title="跑步", category="运动", behavior_key="跑步",
        duration_minutes=30, mood_score=2, time_of_day="morning",
    )
    await _seed(
        user_id, _utc(17, 11), title="玩手机", category="休息娱乐",
        behavior_kind="did_not", behavior_key="玩手机", valence="positive",
        time_of_day="evening",
    )

    body = (
        await client.get(
            "/api/v1/stats/period?type=week&anchor=2026-11-18", headers=headers
        )
    ).json()
    summary = body["summary"]
    assert summary["did_count"] == 1
    assert summary["did_not_count"] == 1
    assert summary["total_duration_minutes"] == 30
    assert summary["self_control_count"] == 1
    assert summary["missed_count"] == 0
    assert summary["self_control_rate"] == 1.0
    assert summary["mood_average"] == 2.0

    phone = {item["behavior_key"]: item for item in body["behaviors"]}["玩手机"]
    assert phone["did_count"] == 0
    assert phone["duration_minutes"] == 0
    assert phone["by_time_of_day"]["evening"]["did_not_count"] == 1


async def test_sort_tie_and_cap(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    for day in (16, 17):
        await _seed(user_id, _utc(day, 2), title="b", behavior_key="b", duration_minutes=30)
        await _seed(user_id, _utc(day, 3), title="a", behavior_key="a", duration_minutes=30)
    for index in range(101):
        name = f"cap-{index:03d}"
        await _seed(user_id, _utc(16, 4), title=name, behavior_key=name, duration_minutes=10)

    body = (
        await client.get(
            "/api/v1/stats/period?type=week&anchor=2026-11-16", headers=headers
        )
    ).json()
    keys = [item["behavior_key"] for item in body["behaviors"]]
    assert keys[:2] == ["a", "b"]
    assert len(body["behaviors"]) == stats.MAX_PERIOD_BEHAVIORS


async def test_invalid_and_edge_anchors(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    invalid_urls = [
        "/api/v1/stats/period?type=week&anchor=not-a-date",
        "/api/v1/stats/period?type=week",
        "/api/v1/stats/period?type=week&anchor=9999-12-31",
        "/api/v1/stats/period?type=year&anchor=9999-12-31",
        "/api/v1/stats/period?type=week&anchor=0001-01-01",
        "/api/v1/stats/period?type=month&anchor=0001-01-01",
    ]
    for url in invalid_urls:
        resp = await client.get(url, headers=headers)
        assert resp.status_code == 422, (url, resp.text)
        assert resp.json()["code"] == "VALIDATION_ERROR", (url, resp.text)

    empty = await client.get(
        "/api/v1/stats/period?type=week&anchor=2030-01-07", headers=headers
    )
    assert empty.status_code == 200
    body = empty.json()
    assert body["start"] == "2030-01-07"
    assert body["end"] == "2030-01-13"
    assert body["summary"]["did_count"] == 0
    assert body["summary"]["did_not_count"] == 0
    assert body["summary"]["total_duration_minutes"] == 0
    assert body["summary"]["mood_average"] is None
    assert body["summary"]["self_control_rate"] is None
    assert body["previous"]["did_count"] == 0
    assert body["behaviors"] == []


async def test_timezone_boundary_for_week(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    # 上海 11-16 00:30 = UTC 11-15 16:30，属于本周
    await _seed(
        user_id, datetime(2026, 11, 15, 16, 30, tzinfo=timezone.utc),
        title="边界内", behavior_key="边界内",
    )
    # 上海 11-23 00:00 = UTC 11-22 16:00，已跨出本周
    await _seed(
        user_id, datetime(2026, 11, 22, 16, 0, tzinfo=timezone.utc),
        title="边界外", behavior_key="边界外",
    )

    body = (
        await client.get(
            "/api/v1/stats/period?type=week&anchor=2026-11-16", headers=headers
        )
    ).json()
    assert body["summary"]["did_count"] == 1
    assert [item["behavior_key"] for item in body["behaviors"]] == ["边界内"]


async def test_behavior_key_normalization_at_endpoint(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await _seed(user_id, _utc(16, 2), title="Run 1", behavior_key=" Run ", duration_minutes=10)
    await _seed(user_id, _utc(16, 3), title="run 2", behavior_key="run", duration_minutes=20)

    body = (
        await client.get(
            "/api/v1/stats/period?type=week&anchor=2026-11-16", headers=headers
        )
    ).json()
    assert len(body["behaviors"]) == 1
    behavior = body["behaviors"][0]
    assert behavior["behavior_key"] == "run"
    assert behavior["did_count"] == 2
    assert behavior["duration_minutes"] == 30


async def test_previous_only_behavior_is_absent(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await _seed(user_id, _utc(9, 2), title="旧行为", behavior_key="旧行为")
    await _seed(user_id, _utc(16, 2), title="新行为", behavior_key="新行为")

    body = (
        await client.get(
            "/api/v1/stats/period?type=week&anchor=2026-11-16", headers=headers
        )
    ).json()
    assert [item["behavior_key"] for item in body["behaviors"]] == ["新行为"]
    assert body["previous"]["did_count"] == 1


async def test_legacy_previous_carries_new_summary_fields(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    # 上周一条正向 did_not：legacy previous 的 did_not_count / self_control_rate 必须是真实值
    await _seed(
        user_id, _utc(9, 2), title="没玩手机", category="休息娱乐",
        behavior_kind="did_not", behavior_key="玩手机", valence="positive",
    )

    week = await client.get("/api/v1/stats/week?week_start=2026-11-16", headers=headers)
    assert week.status_code == 200
    previous = week.json()["previous"]
    assert previous["did_count"] == 0
    assert previous["did_not_count"] == 1
    assert previous["self_control_count"] == 1
    assert previous["self_control_rate"] == 1.0


async def test_period_and_legacy_week_totals_agree(client: AsyncClient):
    token, user_id = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    # 本周（11-16 ~ 11-22）：did 30 分钟 + 正向 did_not，另加一条被软删的 did 60 分钟
    await _seed(
        user_id, _utc(16, 2), title="跑步", category="运动",
        behavior_key="跑步", duration_minutes=30,
    )
    await _seed(
        user_id, _utc(17, 11), title="没玩手机", category="休息娱乐",
        behavior_kind="did_not", behavior_key="玩手机", valence="positive",
        time_of_day="evening",
    )
    await _seed(
        user_id, _utc(18, 10), title="被删的跑步", category="运动",
        behavior_key="跑步", duration_minutes=60, deleted=True,
    )
    # 上周：did 20 分钟
    await _seed(
        user_id, _utc(9, 2), title="跑步", category="运动",
        behavior_key="跑步", duration_minutes=20,
    )

    period = (
        await client.get(
            "/api/v1/stats/period?type=week&anchor=2026-11-18", headers=headers
        )
    ).json()
    week = (
        await client.get("/api/v1/stats/week?week_start=2026-11-18", headers=headers)
    ).json()

    assert period["start"] == week["week_start"] == "2026-11-16"
    for field in ("did_count", "did_not_count", "total_duration_minutes"):
        assert period["summary"][field] == week[field], field
        assert period["previous"][field] == week["previous"][field], field
    for field in ("self_control_count", "missed_count", "self_control_rate"):
        assert period["previous"][field] == week["previous"][field], field

    # 软删活动不计入，两侧口径一致
    assert week["did_count"] == 1
    assert week["total_duration_minutes"] == 30
    assert week["previous"]["did_count"] == 1
    assert week["previous"]["total_duration_minutes"] == 20
