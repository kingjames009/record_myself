"""对运行中的 API 做端到端冒烟：注册 → 登录 → 建条目 → 查条目 → 删条目。"""
import os
import uuid
from datetime import datetime
from zoneinfo import ZoneInfo

import httpx

BASE = os.environ.get("SMOKE_BASE_URL", "http://127.0.0.1:8000")


def main() -> None:
    email = f"smoke-{uuid.uuid4().hex[:8]}@example.com"
    with httpx.Client(base_url=BASE, timeout=15) as client:
        assert client.get("/healthz").json() == {"status": "ok"}
        assert client.get("/readyz").status_code == 200

        reg = client.post(
            "/api/v1/auth/register",
            json={"email": email, "password": "secret123"},
        )
        assert reg.status_code == 201, reg.text
        token = reg.json()["access_token"]
        headers = {"Authorization": f"Bearer {token}"}

        login = client.post(
            "/api/v1/auth/login", json={"email": email, "password": "secret123"}
        )
        assert login.status_code == 200

        entry = client.post(
            "/api/v1/entries",
            json={"text": "冒烟测试：散步 30 分钟", "request_id": uuid.uuid4().hex},
            headers=headers,
        )
        assert entry.status_code == 201, entry.text
        entry_id = entry.json()["id"]

        detail = client.get(f"/api/v1/entries/{entry_id}", headers=headers)
        assert detail.status_code == 200

        today = datetime.now(ZoneInfo("Asia/Shanghai")).date().isoformat()
        listed = client.get(f"/api/v1/entries?date={today}", headers=headers)
        assert listed.status_code == 200, listed.text
        assert any(item["id"] == entry_id for item in listed.json()["items"])

        stats = client.get(f"/api/v1/stats/day?date={today}", headers=headers)
        assert stats.status_code == 200, stats.text

        assert client.delete(f"/api/v1/entries/{entry_id}", headers=headers).status_code == 204
    print("smoke ok")


if __name__ == "__main__":
    main()
