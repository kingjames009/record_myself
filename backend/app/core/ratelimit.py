import ipaddress
import time
from collections import defaultdict

from fastapi import Request
from fastapi.responses import JSONResponse


class SlidingWindowLimiter:
    def __init__(self) -> None:
        self._hits: dict[tuple[str, str], list[float]] = defaultdict(list)

    def allow(self, bucket: str, identity: str, limit: int) -> bool:
        now = time.monotonic()
        window = self._hits[(bucket, identity)]
        cutoff = now - 60
        while window and window[0] < cutoff:
            window.pop(0)
        if len(window) >= limit:
            return False
        window.append(now)
        if len(self._hits) > 1000:
            empty = [key for key, hits in self._hits.items() if not hits]
            for key in empty:
                del self._hits[key]
        return True


def bucket_for(path: str) -> str | None:
    if path.startswith("/api/v1/auth/"):
        return "auth"
    if path.startswith("/api/v1/entries"):
        return "entries"
    if path.startswith("/api/v1/summaries"):
        return "summaries"
    if path.startswith("/api/v1/usage"):
        return "usage"
    return None


def limit_for(bucket: str, settings) -> int:
    if bucket == "auth":
        return settings.rate_limit_auth_per_minute
    if bucket == "summaries":
        return settings.rate_limit_summaries_per_minute
    if bucket == "usage":
        return settings.rate_limit_usage_per_minute
    return settings.rate_limit_entries_per_minute


def _trusted_proxies() -> set[str]:
    from app.config import get_settings

    raw = get_settings().trusted_proxies
    return {item.strip() for item in raw.split(",") if item.strip()}


def _is_trusted(host: str) -> bool:
    for item in _trusted_proxies():
        try:
            if "/" in item:
                if ipaddress.ip_address(host) in ipaddress.ip_network(item, strict=False):
                    return True
            elif host == item:
                return True
        except ValueError:
            continue
    return False


def identity_for(request: Request) -> str:
    client_host = request.client.host if request.client else "unknown"
    forwarded = request.headers.get("x-forwarded-for")
    # 只有直连方在可信代理名单里才采信 XFF，否则任何人都能伪造来源绕过限流。
    if forwarded and _is_trusted(client_host):
        candidate = forwarded.split(",")[0].strip()
        try:
            return str(ipaddress.ip_address(candidate))
        except ValueError:
            return client_host
    return client_host


limiter = SlidingWindowLimiter()


async def rate_limit_middleware(request: Request, call_next):
    from app.config import get_settings

    settings = get_settings()
    if settings.rate_limit_enabled:
        bucket = bucket_for(request.url.path)
        if bucket is not None:
            identity = identity_for(request)
            if not limiter.allow(bucket, identity, limit_for(bucket, settings)):
                return JSONResponse(
                    status_code=429,
                    content={"code": "RATE_LIMITED", "message": "请求过于频繁，请稍后再试"},
                    headers={"Retry-After": "60"},
                )
    return await call_next(request)
