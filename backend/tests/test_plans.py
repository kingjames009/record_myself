import uuid

from httpx import AsyncClient


async def _register(client: AsyncClient) -> tuple[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    body = resp.json()
    return body["access_token"], body["user"]["id"]


async def test_plan_upsert_get_and_check(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    created = await client.put(
        "/api/v1/plans/2026-11-22",
        json={"title": "写完产品分析", "expected_minutes": 60},
        headers=headers,
    )
    assert created.status_code == 200
    body = created.json()
    assert body["title"] == "写完产品分析"
    assert body["expected_minutes"] == 60
    assert body["status"] == "pending"
    assert body["checked_at"] is None

    fetched = await client.get("/api/v1/plans/2026-11-22", headers=headers)
    assert fetched.status_code == 200
    assert fetched.json()["id"] == body["id"]

    checked = await client.post(
        "/api/v1/plans/2026-11-22/check",
        json={"status": "missed", "blocker": "刷视频"},
        headers=headers,
    )
    assert checked.status_code == 200
    assert checked.json()["status"] == "missed"
    assert checked.json()["blocker"] == "刷视频"
    assert checked.json()["checked_at"] is not None

    updated = await client.put(
        "/api/v1/plans/2026-11-22",
        json={"title": "改成写完产品设计"},
        headers=headers,
    )
    assert updated.status_code == 200
    assert updated.json()["title"] == "改成写完产品设计"
    assert updated.json()["status"] == "missed"


async def test_plan_missing_returns_404(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    assert (
        await client.get("/api/v1/plans/2026-11-22", headers=headers)
    ).status_code == 404
    assert (
        await client.post(
            "/api/v1/plans/2026-11-22/check",
            json={"status": "done"},
            headers=headers,
        )
    ).status_code == 404


async def test_plan_validation(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    assert (
        await client.put(
            "/api/v1/plans/2026-11-22", json={"title": ""}, headers=headers
        )
    ).status_code == 422
    assert (
        await client.put(
            "/api/v1/plans/2026-11-22",
            json={"title": "x", "expected_minutes": 0},
            headers=headers,
        )
    ).status_code == 422
    await client.put("/api/v1/plans/2026-11-22", json={"title": "x"}, headers=headers)
    assert (
        await client.post(
            "/api/v1/plans/2026-11-22/check",
            json={"status": "unknown"},
            headers=headers,
        )
    ).status_code == 422


async def test_day_stats_and_period_plan_summary(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}

    await client.put(
        "/api/v1/plans/2026-11-16",
        json={"title": "写需求", "expected_minutes": 30},
        headers=headers,
    )
    await client.post(
        "/api/v1/plans/2026-11-16/check",
        json={"status": "done"},
        headers=headers,
    )
    await client.put(
        "/api/v1/plans/2026-11-17",
        json={"title": "写代码"},
        headers=headers,
    )
    await client.post(
        "/api/v1/plans/2026-11-17/check",
        json={"status": "missed", "blocker": "刷视频"},
        headers=headers,
    )

    day = await client.get("/api/v1/stats/day?date=2026-11-16", headers=headers)
    assert day.status_code == 200
    assert day.json()["plan"]["title"] == "写需求"
    assert day.json()["plan"]["status"] == "done"

    period = await client.get(
        "/api/v1/stats/period?type=week&anchor=2026-11-18", headers=headers
    )
    assert period.status_code == 200
    summary = period.json()["plan_summary"]
    assert summary["planned"] == 2
    assert summary["done"] == 1
    assert summary["missed"] == 1
    assert summary["completion_rate"] == 0.5
    assert summary["top_blocker"] == "刷视频"


async def test_plan_is_user_scoped(client: AsyncClient):
    token_a, _ = await _register(client)
    token_b, _ = await _register(client)
    headers_a = {"Authorization": f"Bearer {token_a}"}
    headers_b = {"Authorization": f"Bearer {token_b}"}

    await client.put(
        "/api/v1/plans/2026-11-22", json={"title": "A 的计划"}, headers=headers_a
    )
    assert (
        await client.get("/api/v1/plans/2026-11-22", headers=headers_b)
    ).status_code == 404
