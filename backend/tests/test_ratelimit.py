import uuid

from httpx import AsyncClient


async def test_auth_rate_limited(client: AsyncClient):
    from app.config import get_settings

    settings = get_settings()
    original_enabled = settings.rate_limit_enabled
    original_limit = settings.rate_limit_auth_per_minute
    settings.rate_limit_enabled = True
    settings.rate_limit_auth_per_minute = 2
    try:
        payload = {
            "email": f"{uuid.uuid4().hex[:8]}@example.com",
            "password": "secret123",
        }
        first = await client.post("/api/v1/auth/login", json=payload)
        second = await client.post("/api/v1/auth/login", json=payload)
        third = await client.post("/api/v1/auth/login", json=payload)
        assert first.status_code == 401
        assert second.status_code == 401
        assert third.status_code == 429
    finally:
        settings.rate_limit_enabled = original_enabled
        settings.rate_limit_auth_per_minute = original_limit


async def test_forwarded_for_not_trusted_by_default(client: AsyncClient):
    from app.config import get_settings
    from app.core.ratelimit import limiter

    # 上一个用例可能残留同一 IP 的计数，先清空避免顺序依赖
    limiter._hits.clear()
    settings = get_settings()
    original_enabled = settings.rate_limit_enabled
    original_limit = settings.rate_limit_auth_per_minute
    settings.rate_limit_enabled = True
    settings.rate_limit_auth_per_minute = 1
    try:
        for index, status in enumerate([401, 429]):
            resp = await client.post(
                "/api/v1/auth/login",
                json={"email": f"spoof{index}@example.com", "password": "secret123"},
                headers={"X-Forwarded-For": f"203.0.113.{index + 1}"},
            )
            assert resp.status_code == status
    finally:
        settings.rate_limit_enabled = original_enabled
        settings.rate_limit_auth_per_minute = original_limit


async def test_rate_limited_response_has_cors(client: AsyncClient):
    from app.config import get_settings
    from app.core.ratelimit import limiter

    limiter._hits.clear()
    settings = get_settings()
    original_enabled = settings.rate_limit_enabled
    original_limit = settings.rate_limit_auth_per_minute
    settings.rate_limit_enabled = True
    settings.rate_limit_auth_per_minute = 1
    try:
        await client.post("/api/v1/auth/login", json={"email": "a@example.com", "password": "x"})
        resp = await client.post(
            "/api/v1/auth/login",
            json={"email": "b@example.com", "password": "x"},
            headers={"Origin": "http://localhost:1234"},
        )
        assert resp.status_code == 429
        assert resp.headers["access-control-allow-origin"] == "*"
    finally:
        settings.rate_limit_enabled = original_enabled
        settings.rate_limit_auth_per_minute = original_limit
        limiter._hits.clear()
