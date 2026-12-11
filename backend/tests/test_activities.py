import uuid

from httpx import AsyncClient


async def _headers(client: AsyncClient) -> dict[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    return {"Authorization": f"Bearer {resp.json()['access_token']}"}


async def _create_entry(client: AsyncClient, headers: dict[str, str]) -> str:
    resp = await client.post(
        "/api/v1/entries",
        json={"text": "测试", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    return resp.json()["id"]


async def _create_activity(client: AsyncClient, headers: dict[str, str], entry_id: str) -> dict:
    resp = await client.post(
        "/api/v1/activities",
        json={
            "entry_id": entry_id,
            "occurred_at": "2026-11-16T14:00:00+08:00",
            "title": "开会",
            "category": "工作",
            "time_precision": "period",
            "time_of_day": "afternoon",
            "source": "manual",
        },
        headers=headers,
    )
    assert resp.status_code == 201, resp.text
    return resp.json()


async def test_create_and_patch_activity_with_version(client: AsyncClient):
    headers = await _headers(client)
    entry_id = await _create_entry(client, headers)
    activity = await _create_activity(client, headers, entry_id)
    assert activity["version"] == 1

    resp = await client.patch(
        f"/api/v1/activities/{activity['id']}",
        json={"title": "跟客户开会"},
        headers={**headers, "If-Match": "1"},
    )
    assert resp.status_code == 200
    assert resp.json()["title"] == "跟客户开会"
    assert resp.json()["version"] == 2


async def test_patch_with_stale_version_returns_409(client: AsyncClient):
    headers = await _headers(client)
    entry_id = await _create_entry(client, headers)
    activity = await _create_activity(client, headers, entry_id)

    await client.patch(
        f"/api/v1/activities/{activity['id']}",
        json={"title": "第一次改"},
        headers={**headers, "If-Match": "1"},
    )
    resp = await client.patch(
        f"/api/v1/activities/{activity['id']}",
        json={"title": "第二次改"},
        headers={**headers, "If-Match": "1"},
    )
    assert resp.status_code == 409
    assert resp.json()["code"] == "VERSION_CONFLICT"


async def test_delete_activity_and_entry(client: AsyncClient):
    headers = await _headers(client)
    entry_id = await _create_entry(client, headers)
    activity = await _create_activity(client, headers, entry_id)

    assert (
        await client.delete(f"/api/v1/activities/{activity['id']}", headers=headers)
    ).status_code == 204
    assert (await client.delete(f"/api/v1/entries/{entry_id}", headers=headers)).status_code == 204
    assert (
        await client.get(f"/api/v1/entries/{entry_id}", headers=headers)
    ).status_code == 404


async def test_did_not_cannot_have_duration(client: AsyncClient):
    headers = await _headers(client)
    entry_id = await _create_entry(client, headers)
    resp = await client.post(
        "/api/v1/activities",
        json={
            "entry_id": entry_id,
            "occurred_at": "2026-11-16T08:00:00+08:00",
            "title": "没玩手机",
            "category": "休息娱乐",
            "behavior_kind": "did_not",
            "duration_minutes": 30,
        },
        headers=headers,
    )
    assert resp.status_code == 422


async def test_patch_did_not_cannot_set_duration(client: AsyncClient):
    headers = await _headers(client)
    entry_id = await _create_entry(client, headers)
    created = await client.post(
        "/api/v1/activities",
        json={
            "entry_id": entry_id,
            "occurred_at": "2026-11-16T08:00:00+08:00",
            "title": "没玩手机",
            "category": "休息娱乐",
            "behavior_kind": "did_not",
        },
        headers=headers,
    )
    activity = created.json()
    resp = await client.patch(
        f"/api/v1/activities/{activity['id']}",
        json={"duration_minutes": 30},
        headers={**headers, "If-Match": "1"},
    )
    assert resp.status_code == 422


async def test_patch_null_required_field_returns_422(client: AsyncClient):
    headers = await _headers(client)
    entry_id = await _create_entry(client, headers)
    activity = await _create_activity(client, headers, entry_id)
    resp = await client.patch(
        f"/api/v1/activities/{activity['id']}",
        json={"title": None},
        headers={**headers, "If-Match": "1"},
    )
    assert resp.status_code == 422
    assert resp.json()["code"] == "VALIDATION_ERROR"


async def test_version_conflict_returns_current_entity(client: AsyncClient):
    headers = await _headers(client)
    entry_id = await _create_entry(client, headers)
    activity = await _create_activity(client, headers, entry_id)
    await client.patch(
        f"/api/v1/activities/{activity['id']}",
        json={"title": "第一次"},
        headers={**headers, "If-Match": "1"},
    )
    resp = await client.patch(
        f"/api/v1/activities/{activity['id']}",
        json={"title": "第二次"},
        headers={**headers, "If-Match": "1"},
    )
    assert resp.status_code == 409
    assert resp.json()["details"]["current"]["version"] == 2


async def test_deleting_entry_soft_deletes_activities(client: AsyncClient):
    headers = await _headers(client)
    entry_id = await _create_entry(client, headers)
    activity = await _create_activity(client, headers, entry_id)

    assert (await client.delete(f"/api/v1/entries/{entry_id}", headers=headers)).status_code == 204

    resp = await client.patch(
        f"/api/v1/activities/{activity['id']}",
        json={"title": "删除后还能改吗"},
        headers={**headers, "If-Match": "1"},
    )
    assert resp.status_code == 404


async def test_native_datetime_rejected(client: AsyncClient):
    headers = await _headers(client)
    entry_id = await _create_entry(client, headers)
    resp = await client.post(
        "/api/v1/activities",
        json={
            "entry_id": entry_id,
            "occurred_at": "2026-11-16T14:00:00",
            "title": "无时区",
            "category": "其他",
        },
        headers=headers,
    )
    assert resp.status_code == 422


async def test_cannot_touch_other_users_activity(client: AsyncClient):
    headers_a = await _headers(client)
    headers_b = await _headers(client)
    entry_id = await _create_entry(client, headers_a)
    activity = await _create_activity(client, headers_a, entry_id)

    patched = await client.patch(
        f"/api/v1/activities/{activity['id']}",
        json={"title": "越权"},
        headers={**headers_b, "If-Match": "1"},
    )
    assert patched.status_code == 404
    assert (
        await client.delete(f"/api/v1/activities/{activity['id']}", headers=headers_b)
    ).status_code == 404
    created = await client.post(
        "/api/v1/activities",
        json={
            "entry_id": entry_id,
            "occurred_at": "2026-11-16T14:00:00+08:00",
            "title": "越权新建",
            "category": "其他",
        },
        headers=headers_b,
    )
    assert created.status_code == 404


async def test_patch_entry_preserves_manual_activities(client: AsyncClient):
    headers = await _headers(client)
    entry_id = await _create_entry(client, headers)
    manual = await _create_activity(client, headers, entry_id)

    updated = await client.patch(
        f"/api/v1/entries/{entry_id}", json={"raw_text": "改过的原文"}, headers=headers
    )
    assert updated.status_code == 200
    ids = [item["id"] for item in updated.json()["activities"]]
    assert manual["id"] in ids
