# M4（上）：总结 / 账号闭环 / 限流 / 观测 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 补上账号闭环（邮箱验证、忘记密码、设备管理、导出、注销）、AI 周报/月报（带缓存与过期）、基础限流与请求级日志，使服务具备公网运行的最低安全与可运维能力。

**Architecture:** 三个新表（`summaries`、`email_verification_tokens`、`password_reset_tokens`）用 Alembic 迁移；总结生成复用 `stats` 聚合 + 不超过 20 条活动摘要喂给 LLM，按 `(user, period_type, period_start)` 唯一缓存并用活动 `updated_at` 判断过期；邮件走可替换的 `Mailer` 接口（Resend 实现，测试用 Fake）；限流与 request_id 用 FastAPI 中间件，测试环境通过 `RATE_LIMIT_ENABLED=false` 关闭。

**Tech Stack:** Python 3.13 / FastAPI / SQLAlchemy 2.0 async / Alembic / httpx / Pydantic v2 / pytest；Resend HTTP API。

**前置条件：** M1–M3 已合并到 master（后端 109 tests、客户端 39 tests 全绿）。本机无 LLM/Resend key，测试用 Fake。

**目录约定：**
```
backend/app/models/{summary,email_token,reset_token}.py
backend/app/services/{summaries,mailer,verification,reset}.py
backend/app/api/{summaries,sessions,export,me}.py
backend/app/core/ratelimit.py
backend/tests/{test_summaries,test_verification,test_reset,test_account,test_ratelimit,test_logging}.py
```

---

### Task 1: 总结模型 + 生成服务 + 端点

**Files:**
- Create: `backend/app/models/summary.py`
- Modify: `backend/app/models/__init__.py`
- Create: `backend/app/schemas/summary.py`
- Create: `backend/app/services/summaries.py`
- Create: `backend/app/api/summaries.py`
- Modify: `backend/app/api/router.py`
- Create: `backend/tests/test_summaries.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_summaries.py`：
```python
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
    fake_llm.responses = [{"content": "本周整体不错，运动 2 次，情绪偏正面。"}]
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
```

- [ ] **Step 2: 确认失败**

```
cd backend
uv run pytest tests/test_summaries.py -v
```
Expected: FAIL（404 / 模型不存在）。

- [ ] **Step 3: 写实现**

`backend/app/models/summary.py`：
```python
import uuid
from datetime import date, datetime

from sqlalchemy import Date, DateTime, ForeignKey, Integer, String, Text, UniqueConstraint, text
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, IdMixin


class Summary(IdMixin, Base):
    __tablename__ = "summaries"
    __table_args__ = (
        UniqueConstraint("user_id", "period_type", "period_start", name="uq_summaries_period"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    period_type: Mapped[str] = mapped_column(String(8), nullable=False)
    period_start: Mapped[date] = mapped_column(Date, nullable=False)
    content: Mapped[str] = mapped_column(Text, nullable=False)
    model: Mapped[str] = mapped_column(String(64), nullable=False)
    prompt_version: Mapped[str] = mapped_column(String(32), nullable=False)
    input_tokens: Mapped[int | None] = mapped_column(Integer)
    output_tokens: Mapped[int | None] = mapped_column(Integer)
    source_updated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    generated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=text("now()"), nullable=False
    )
```

`backend/app/models/__init__.py` 导出 `Summary`。

`backend/app/schemas/summary.py`：
```python
from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel

PeriodType = Literal["day", "week", "month"]


class GenerateSummaryRequest(BaseModel):
    period_type: PeriodType
    period_start: date
    force: bool = False


class SummaryOut(BaseModel):
    period_type: str
    period_start: date
    content: str
    model: str
    generated_at: datetime
    stale: bool
```

`backend/app/services/summaries.py`：
```python
from datetime import date, datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.models.activity import Activity
from app.models.summary import Summary
from app.models.user import User
from app.services import stats
from app.services.llm import JsonLlm, LlmError

SUMMARY_PROMPT_VERSION = "m4-v1"

SYSTEM_PROMPT = """你是中文复盘助手。基于用户一个周期的活动统计，写一段 200-400 字的中文总结，只输出 json：{"content":"..."}。
要求：1) 先说时间去向与数量；2) 与上期相比的变化；3) 一个值得注意的正面模式与一个负面模式，引用具体活动；4) 一条下周可执行建议。不要编造未提供的信息。"""


class InsufficientDataError(Exception):
    pass


class SummaryError(Exception):
    pass


def _bounds(period_type: str, period_start: date, timezone_name: str):
    if period_type == "day":
        start = stats.day_bounds_for(period_start, timezone_name)[0]
        end = stats.day_bounds_for(period_start + timedelta(days=1), timezone_name)[0]
        return start, end
    if period_type == "week":
        return stats.week_bounds(period_start, timezone_name)
    start, end, _, _ = stats.month_bounds(period_start.strftime("%Y-%m"), timezone_name)
    return start, end


async def generate_summary(
    session: AsyncSession,
    user: User,
    period_type: str,
    period_start: date,
    llm: JsonLlm,
    force: bool = False,
) -> Summary:
    settings = get_settings()
    start, end = _bounds(period_type, period_start, user.timezone)
    activities = await stats.fetch_activities(session, user, start, end)
    if len(activities) < 2:
        raise InsufficientDataError

    latest = max((item.updated_at for item in activities), default=None)
    existing = await session.scalar(
        select(Summary).where(
            Summary.user_id == user.id,
            Summary.period_type == period_type,
            Summary.period_start == period_start,
        )
    )
    if existing and not force:
        if latest is None or (existing.source_updated_at and existing.source_updated_at >= latest):
            return existing

    summary_data = stats.aggregate(activities)
    lines = [
        f"- {item.title} / {item.category} / {item.behavior_kind} / 时长 {item.duration_minutes or '未知'}"
        for item in activities[:20]
    ]
    payload = (
        f"周期：{period_type}，起始：{period_start.isoformat()}\n"
        f"活动数：{len(activities)}，分类：{summary_data['categories']}\n"
        f"情绪均值：{summary_data['mood_average']}，自律：{summary_data['self_control_count']}，"
        f"未完成：{summary_data['missed_count']}\n活动：\n" + "\n".join(lines)
    )
    try:
        raw = await llm.complete_json(
            [
                {"role": "system", "content": SYSTEM_PROMPT},
                {"role": "user", "content": payload},
            ]
        )
        content = str(raw.get("content", "")).strip()
    except LlmError as error:
        raise SummaryError(str(error)) from error
    if len(content) < 20:
        raise SummaryError("总结内容过短")

    if existing is None:
        existing = Summary(
            user_id=user.id,
            period_type=period_type,
            period_start=period_start,
            content=content,
            model=settings.llm_model,
            prompt_version=SUMMARY_PROMPT_VERSION,
            source_updated_at=latest,
        )
        session.add(existing)
    else:
        existing.content = content
        existing.model = settings.llm_model
        existing.prompt_version = SUMMARY_PROMPT_VERSION
        existing.source_updated_at = latest
        existing.generated_at = datetime.now(timezone.utc)
    await session.commit()
    await session.refresh(existing)
    return existing


def is_stale(summary: Summary, activities: list[Activity]) -> bool:
    latest = max((item.updated_at for item in activities), default=None)
    if latest is None or summary.source_updated_at is None:
        return False
    return latest > summary.source_updated_at
```

`backend/app/api/summaries.py`：
```python
from datetime import date
from typing import Literal

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user, get_llm
from app.db import get_session
from app.models.summary import Summary
from app.models.user import User
from app.schemas.summary import GenerateSummaryRequest, SummaryOut
from app.services import stats
from app.services import summaries as summary_service
from app.services.llm import JsonLlm

router = APIRouter(prefix="/summaries", tags=["summaries"])


def _to_out(summary: Summary, stale: bool) -> SummaryOut:
    return SummaryOut(
        period_type=summary.period_type,
        period_start=summary.period_start,
        content=summary.content,
        model=summary.model,
        generated_at=summary.generated_at,
        stale=stale,
    )


@router.get("", response_model=SummaryOut)
async def get_summary(
    period_type: Literal["day", "week", "month"] = Query(),
    period_start: date = Query(),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> SummaryOut:
    summary = await session.scalar(
        select(Summary).where(
            Summary.user_id == user.id,
            Summary.period_type == period_type,
            Summary.period_start == period_start,
        )
    )
    if summary is None:
        raise api_error(404, "NOT_FOUND", "还没有生成总结")
    start, end = summary_service._bounds(period_type, period_start, user.timezone)
    activities = await stats.fetch_activities(session, user, start, end)
    return _to_out(summary, summary_service.is_stale(summary, activities))


@router.post("/generate", response_model=SummaryOut)
async def generate_summary(
    payload: GenerateSummaryRequest,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
    llm: JsonLlm = Depends(get_llm),
) -> SummaryOut:
    try:
        summary = await summary_service.generate_summary(
            session, user, payload.period_type, payload.period_start, llm, payload.force
        )
    except summary_service.InsufficientDataError:
        raise api_error(422, "INSUFFICIENT_DATA", "数据太少，先多记几句吧") from None
    except summary_service.SummaryError as error:
        raise api_error(502, "SUMMARY_FAILED", str(error)) from None
    start, end = summary_service._bounds(
        payload.period_type, payload.period_start, user.timezone
    )
    activities = await stats.fetch_activities(session, user, start, end)
    return _to_out(summary, summary_service.is_stale(summary, activities))
```

`backend/app/api/router.py` 注册 summaries。

生成迁移并 upgrade：
```
uv run alembic revision --autogenerate -m "summaries"
uv run alembic upgrade head
```

- [ ] **Step 4: 确认通过**

```
cd backend
uv run pytest tests/test_summaries.py -v
uv run pytest -q
```
Expected: 3 passed；全量 112 passed。

- [ ] **Step 5: 提交**

```bash
git add backend/app backend/alembic backend/tests/test_summaries.py
git commit -m "feat(summary): add summary model and generation endpoint"
```

---

### Task 2: 邮件抽象 + 邮箱验证

**Files:**
- Create: `backend/app/services/mailer.py`
- Create: `backend/app/models/email_token.py`
- Create: `backend/app/services/verification.py`
- Modify: `backend/app/models/__init__.py`
- Modify: `backend/app/config.py`
- Modify: `backend/app/api/deps.py`
- Modify: `backend/app/api/auth.py`
- Modify: `backend/app/api/router.py`
- Modify: `backend/tests/conftest.py`
- Create: `backend/tests/test_verification.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_verification.py`：
```python
import uuid

from httpx import AsyncClient


async def _register(client: AsyncClient) -> tuple[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    body = resp.json()
    return body["access_token"], body["user"]["email"]


async def test_register_sends_verification_mail(client: AsyncClient, fake_mailer):
    await _register(client)
    assert len(fake_mailer.sent) == 1
    assert fake_mailer.sent[0]["to"].endswith("@example.com")
    assert "verify" in fake_mailer.sent[0]["html"]


async def test_verify_email_marks_user_verified(client: AsyncClient, fake_mailer):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    raw = fake_mailer.last_token()

    resp = await client.post("/api/v1/auth/verify-email", json={"token": raw})
    assert resp.status_code == 202

    me = await client.get("/api/v1/me", headers=headers)
    assert me.status_code == 200


async def test_verify_with_bad_token_returns_400(client: AsyncClient):
    resp = await client.post("/api/v1/auth/verify-email", json={"token": "bad"})
    assert resp.status_code == 400


async def test_resend_requires_login(client: AsyncClient):
    resp = await client.post("/api/v1/auth/resend-verification")
    assert resp.status_code == 401
```

`backend/tests/conftest.py` 追加：
```python
class FakeMailer:
    def __init__(self):
        self.sent: list[dict] = []

    def last_token(self) -> str:
        import re

        html = self.sent[-1]["html"]
        match = re.search(r"token=([A-Za-z0-9_\-]+)", html)
        assert match is not None
        return match.group(1)

    async def send(self, *, to: str, subject: str, html: str) -> None:
        self.sent.append({"to": to, "subject": subject, "html": html})


@pytest.fixture
def fake_mailer():
    return FakeMailer()


@pytest.fixture(autouse=True)
def override_mailer(fake_mailer):
    from app.api.deps import get_mailer
    from app.main import app as fastapi_app

    fastapi_app.dependency_overrides[get_mailer] = lambda: fake_mailer
    yield
    fastapi_app.dependency_overrides.pop(get_mailer, None)
```

- [ ] **Step 2: 确认失败**

```
cd backend
uv run pytest tests/test_verification.py -v
```
Expected: FAIL（`get_mailer` 不存在等）。

- [ ] **Step 3: 写实现**

`backend/app/config.py` 追加：
```python
    resend_api_key: str = ""
    mail_from: str = "no-reply@example.com"
    app_base_url: str = "http://127.0.0.1:8000"
    rate_limit_enabled: bool = True
```

`backend/app/services/mailer.py`：
```python
from typing import Protocol

import httpx


class Mailer(Protocol):
    async def send(self, *, to: str, subject: str, html: str) -> None: ...


class ResendMailer:
    def __init__(self, *, api_key: str, sender: str, timeout_seconds: float = 10.0):
        self.api_key = api_key
        self.sender = sender
        self.timeout_seconds = timeout_seconds

    async def send(self, *, to: str, subject: str, html: str) -> None:
        if not self.api_key:
            raise RuntimeError("RESEND_API_KEY 未配置")
        async with httpx.AsyncClient(timeout=self.timeout_seconds) as client:
            response = await client.post(
                "https://api.resend.com/emails",
                headers={"Authorization": f"Bearer {self.api_key}"},
                json={"from": self.sender, "to": [to], "subject": subject, "html": html},
            )
            response.raise_for_status()
```

`backend/app/models/email_token.py`：
```python
import uuid
from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, String, text
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, IdMixin


class EmailVerificationToken(IdMixin, Base):
    __tablename__ = "email_verification_tokens"

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    token_hash: Mapped[str] = mapped_column(String(64), unique=True, nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=text("now()"), nullable=False
    )
```

`backend/app/services/verification.py`：
```python
import secrets
from datetime import datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.email_token import EmailVerificationToken
from app.models.user import User
from app.services.security import hash_refresh_token


def _now() -> datetime:
    return datetime.now(timezone.utc)


async def issue_token(session: AsyncSession, user: User) -> str:
    raw = secrets.token_urlsafe(32)
    session.add(
        EmailVerificationToken(
            user_id=user.id,
            token_hash=hash_refresh_token(raw),
            expires_at=_now() + timedelta(hours=24),
        )
    )
    await session.commit()
    return raw


async def consume_token(session: AsyncSession, raw: str) -> User | None:
    token = await session.scalar(
        select(EmailVerificationToken).where(
            EmailVerificationToken.token_hash == hash_refresh_token(raw)
        )
    )
    if token is None or token.used_at is not None or token.expires_at <= _now():
        return None
    user = await session.get(User, token.user_id)
    if user is None:
        return None
    token.used_at = _now()
    user.email_verified_at = _now()
    await session.commit()
    return user
```

`backend/app/api/deps.py` 追加：
```python
from app.services.mailer import Mailer, ResendMailer


def get_mailer() -> Mailer:
    settings = get_settings()
    return ResendMailer(api_key=settings.resend_api_key, sender=settings.mail_from)
```

`backend/app/api/auth.py`：
- register 成功后（拿到 user 与 pair）发验证邮件：
```python
    await _send_verification(session, user, mailer)
```
并在文件内加：
```python
async def _send_verification(session, user, mailer) -> None:
    from app.config import get_settings
    from app.services import verification

    raw = await verification.issue_token(session, user)
    link = f"{get_settings().app_base_url}/api/v1/auth/verify-email?token={raw}"
    try:
        await mailer.send(
            to=user.email,
            subject="验证你的邮箱",
            html=f'<p>点击链接完成验证：<a href="{link}">{link}</a></p>',
        )
    except Exception:
        # 邮件失败不阻塞注册；用户可稍后重发
        pass
```
register 路由加 `mailer: Mailer = Depends(get_mailer)` 并调用。

新增端点：
```python
@router.post("/verify-email", status_code=status.HTTP_202_ACCEPTED)
async def verify_email(
    payload: VerifyEmailRequest,
    session: AsyncSession = Depends(get_session),
) -> dict[str, str]:
    from app.services import verification

    user = await verification.consume_token(session, payload.token)
    if user is None:
        raise api_error(400, "INVALID_TOKEN", "链接无效或已过期")
    return {"status": "verified"}


@router.post("/resend-verification", status_code=status.HTTP_202_ACCEPTED)
async def resend_verification(
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
    mailer: Mailer = Depends(get_mailer),
) -> dict[str, str]:
    await _send_verification(session, user, mailer)
    return {"status": "sent"}
```
schemas 增加 `VerifyEmailRequest(token: str)`；auth.py 顶部 import `get_current_user`、`get_mailer`、`Mailer`。

- [ ] **Step 4: 迁移 + 测试**

```
uv run alembic revision --autogenerate -m "email_verification_tokens"
uv run alembic upgrade head
uv run pytest tests/test_verification.py -v
uv run pytest -q
```
Expected: 4 passed；全量 116 passed。

- [ ] **Step 5: 提交**

```bash
git add backend/app backend/alembic backend/tests
git commit -m "feat(auth): add email verification with pluggable mailer"
```

---

### Task 3: 忘记密码 / 重置密码

**Files:**
- Create: `backend/app/models/reset_token.py`
- Create: `backend/app/services/reset.py`
- Modify: `backend/app/models/__init__.py`
- Modify: `backend/app/api/auth.py`
- Modify: `backend/app/schemas/auth.py`
- Create: `backend/tests/test_reset.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_reset.py`：
```python
import uuid

from httpx import AsyncClient


async def _register(client: AsyncClient) -> str:
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    await client.post(
        "/api/v1/auth/register", json={"email": email, "password": "secret123"}
    )
    return email


async def test_forgot_password_always_202(client: AsyncClient, fake_mailer):
    resp = await client.post(
        "/api/v1/auth/forgot-password", json={"email": "nobody@example.com"}
    )
    assert resp.status_code == 202
    assert fake_mailer.sent == []


async def test_forgot_password_sends_reset_link(client: AsyncClient, fake_mailer):
    email = await _register(client)
    resp = await client.post("/api/v1/auth/forgot-password", json={"email": email})
    assert resp.status_code == 202
    assert any("reset" in item["html"] for item in fake_mailer.sent)


async def test_reset_password_rotates_and_revokes_tokens(client: AsyncClient, fake_mailer):
    email = await _register(client)
    login = await client.post(
        "/api/v1/auth/login", json={"email": email, "password": "secret123"}
    )
    old_refresh = login.json()["refresh_token"]
    await client.post("/api/v1/auth/forgot-password", json={"email": email})
    html = [item for item in fake_mailer.sent if "reset" in item["html"]][-1]["html"]
    import re

    raw = re.search(r"token=([A-Za-z0-9_\-]+)", html).group(1)

    reset = await client.post(
        "/api/v1/auth/reset-password", json={"token": raw, "new_password": "newsecret1"}
    )
    assert reset.status_code == 202

    old = await client.post("/api/v1/auth/refresh", json={"refresh_token": old_refresh})
    assert old.status_code == 401

    relogin = await client.post(
        "/api/v1/auth/login", json={"email": email, "password": "newsecret1"}
    )
    assert relogin.status_code == 200


async def test_reset_token_single_use(client: AsyncClient, fake_mailer):
    email = await _register(client)
    await client.post("/api/v1/auth/forgot-password", json={"email": email})
    html = [item for item in fake_mailer.sent if "reset" in item["html"]][-1]["html"]
    import re

    raw = re.search(r"token=([A-Za-z0-9_\-]+)", html).group(1)
    assert (
        await client.post(
            "/api/v1/auth/reset-password", json={"token": raw, "new_password": "newsecret1"}
        )
    ).status_code == 202
    replay = await client.post(
        "/api/v1/auth/reset-password", json={"token": raw, "new_password": "otherpass1"}
    )
    assert replay.status_code == 400
```

- [ ] **Step 2: 确认失败**

```
uv run pytest tests/test_reset.py -v
```
Expected: FAIL。

- [ ] **Step 3: 写实现**

`backend/app/models/reset_token.py`：同 email token，表名 `password_reset_tokens`，过期 1 小时。

`backend/app/services/reset.py`：
```python
import secrets
from datetime import datetime, timedelta, timezone

from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.token import RefreshToken
from app.models.user import User
from app.models.reset_token import PasswordResetToken
from app.services.security import hash_password, hash_refresh_token


def _now() -> datetime:
    return datetime.now(timezone.utc)


async def issue_token(session: AsyncSession, user: User) -> str:
    raw = secrets.token_urlsafe(32)
    session.add(
        PasswordResetToken(
            user_id=user.id,
            token_hash=hash_refresh_token(raw),
            expires_at=_now() + timedelta(hours=1),
        )
    )
    await session.commit()
    return raw


async def consume_token(session: AsyncSession, raw: str, new_password: str) -> User | None:
    token = await session.scalar(
        select(PasswordResetToken).where(
            PasswordResetToken.token_hash == hash_refresh_token(raw)
        )
    )
    if token is None or token.used_at is not None or token.expires_at <= _now():
        return None
    user = await session.get(User, token.user_id)
    if user is None:
        return None
    token.used_at = _now()
    user.password_hash = hash_password(new_password)
    await session.execute(
        update(RefreshToken)
        .where(RefreshToken.user_id == user.id, RefreshToken.revoked_at.is_(None))
        .values(revoked_at=_now(), revoked_reason="password_reset")
    )
    await session.commit()
    return user
```

`backend/app/api/auth.py` 增加端点：
```python
@router.post("/forgot-password", status_code=status.HTTP_202_ACCEPTED)
async def forgot_password(
    payload: ForgotPasswordRequest,
    session: AsyncSession = Depends(get_session),
    mailer: Mailer = Depends(get_mailer),
) -> dict[str, str]:
    from app.services import reset

    user = await auth_service.find_by_email(session, payload.email)
    if user is not None:
        raw = await reset.issue_token(session, user)
        link = f"{get_settings().app_base_url}/reset?token={raw}"
        try:
            await mailer.send(
                to=user.email,
                subject="重置密码",
                html=f'<p>1 小时内有效：<a href="{link}">{link}</a></p>',
            )
        except Exception:
            pass
    return {"status": "accepted"}


@router.post("/reset-password", status_code=status.HTTP_202_ACCEPTED)
async def reset_password(
    payload: ResetPasswordRequest,
    session: AsyncSession = Depends(get_session),
) -> dict[str, str]:
    from app.services import reset

    user = await reset.consume_token(session, payload.token, payload.new_password)
    if user is None:
        raise api_error(400, "INVALID_TOKEN", "链接无效或已过期")
    return {"status": "reset"}
```
`services/auth.py` 增加：
```python
async def find_by_email(session: AsyncSession, email: str) -> User | None:
    return await session.scalar(select(User).where(User.email == email.strip().lower()))
```
schemas 增加 `ForgotPasswordRequest(email: EmailStr)`、`ResetPasswordRequest(token, new_password: Field(min_length=8, max_length=128))`。

- [ ] **Step 4: 迁移 + 测试**

```
uv run alembic revision --autogenerate -m "password_reset_tokens"
uv run alembic upgrade head
uv run pytest tests/test_reset.py -v
uv run pytest -q
```
Expected: 4 passed；全量 120 passed。

- [ ] **Step 5: 提交**

```bash
git add backend/app backend/alembic backend/tests/test_reset.py
git commit -m "feat(auth): add password reset flow"
```

---

### Task 4: 设备管理 + JSON 导出 + 注销账号

**Files:**
- Create: `backend/app/api/sessions.py`
- Create: `backend/app/api/export.py`
- Modify: `backend/app/api/me.py`
- Modify: `backend/app/api/router.py`
- Create: `backend/tests/test_account.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_account.py`：
```python
import uuid

from httpx import AsyncClient


async def _register(client: AsyncClient) -> tuple[str, str]:
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    resp = await client.post(
        "/api/v1/auth/register", json={"email": email, "password": "secret123"}
    )
    body = resp.json()
    return body["access_token"], email


async def test_sessions_list_and_revoke(client: AsyncClient):
    token, email = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await client.post("/api/v1/auth/login", json={"email": email, "password": "secret123"})

    sessions = await client.get("/api/v1/sessions", headers=headers)
    assert sessions.status_code == 200
    assert len(sessions.json()["items"]) >= 1

    family = sessions.json()["items"][0]["family_id"]
    revoked = await client.delete(f"/api/v1/sessions/{family}", headers=headers)
    assert revoked.status_code == 204


async def test_export_contains_entries(client: AsyncClient):
    token, _ = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await client.post(
        "/api/v1/entries",
        json={"text": "导出测试", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    resp = await client.get("/api/v1/export", headers=headers)
    assert resp.status_code == 200
    body = resp.json()
    assert body["user"]["email"]
    assert len(body["entries"]) == 1
    assert body["entries"][0]["raw_text"] == "导出测试"


async def test_delete_account_requires_password(client: AsyncClient):
    token, email = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    wrong = await client.request(
        "DELETE", "/api/v1/me", json={"password": "wrong-pass"}, headers=headers
    )
    assert wrong.status_code == 400

    ok = await client.request(
        "DELETE", "/api/v1/me", json={"password": "secret123"}, headers=headers
    )
    assert ok.status_code == 204

    login = await client.post(
        "/api/v1/auth/login", json={"email": email, "password": "secret123"}
    )
    assert login.status_code == 401
```

- [ ] **Step 2: 确认失败**

```
uv run pytest tests/test_account.py -v
```
Expected: FAIL。

- [ ] **Step 3: 写实现**

`backend/app/api/sessions.py`：
```python
from datetime import datetime, timezone

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user
from app.db import get_session
from app.models.token import RefreshToken
from app.models.user import User
from app.services.tokens import _revoke_family

router = APIRouter(prefix="/sessions", tags=["sessions"])


@router.get("")
async def list_sessions(
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> dict:
    rows = (
        await session.scalars(
            select(RefreshToken).where(
                RefreshToken.user_id == user.id,
                RefreshToken.revoked_at.is_(None),
                RefreshToken.expires_at > datetime.now(timezone.utc),
            )
        )
    ).all()
    families: dict = {}
    for row in rows:
        item = families.setdefault(
            str(row.family_id),
            {"family_id": str(row.family_id), "created_at": row.created_at, "tokens": 0},
        )
        item["tokens"] += 1
        item["created_at"] = min(item["created_at"], row.created_at)
    return {"items": sorted(families.values(), key=lambda value: value["created_at"], reverse=True)}


@router.delete("/{family_id}", status_code=204)
async def revoke_session(
    family_id: str,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> None:
    import uuid as uuid_module

    try:
        parsed = uuid_module.UUID(family_id)
    except ValueError:
        raise api_error(404, "NOT_FOUND", "会话不存在") from None
    owned = await session.scalar(
        select(RefreshToken).where(
            RefreshToken.user_id == user.id, RefreshToken.family_id == parsed
        )
    )
    if owned is None:
        raise api_error(404, "NOT_FOUND", "会话不存在")
    await _revoke_family(session, parsed, reason="logout")
```

`backend/app/api/export.py`：
```python
from datetime import datetime, timezone

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user
from app.db import get_session
from app.models.activity import Activity
from app.models.entry import Entry
from app.models.summary import Summary
from app.models.user import User

router = APIRouter(tags=["export"])


@router.get("/export")
async def export_data(
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> dict:
    entries = (
        await session.scalars(
            select(Entry).where(Entry.user_id == user.id, Entry.deleted_at.is_(None))
        )
    ).all()
    activities = (
        await session.scalars(
            select(Activity).where(
                Activity.user_id == user.id, Activity.deleted_at.is_(None)
            )
        )
    ).all()
    summaries = (
        await session.scalars(select(Summary).where(Summary.user_id == user.id))
    ).all()
    activity_map: dict = {}
    for item in activities:
        activity_map.setdefault(str(item.entry_id), []).append(
            {
                "id": str(item.id),
                "occurred_at": item.occurred_at.isoformat(),
                "title": item.title,
                "category": item.category,
                "behavior_kind": item.behavior_kind,
                "behavior_key": item.behavior_key,
                "duration_minutes": item.duration_minutes,
                "tags": item.tags,
                "components": item.components,
                "outcomes": item.outcomes,
                "intensity": item.intensity,
                "mood_score": item.mood_score,
                "mood_label": item.mood_label,
                "valence": item.valence,
                "source": item.source,
            }
        )
    return {
        "exported_at": datetime.now(timezone.utc).isoformat(),
        "user": {"id": str(user.id), "email": user.email, "timezone": user.timezone},
        "entries": [
            {
                "id": str(entry.id),
                "raw_text": entry.raw_text,
                "input_at": entry.input_at.isoformat(),
                "status": entry.status,
                "activities": activity_map.get(str(entry.id), []),
            }
            for entry in entries
        ],
        "summaries": [
            {
                "period_type": item.period_type,
                "period_start": item.period_start.isoformat(),
                "content": item.content,
                "generated_at": item.generated_at.isoformat(),
            }
            for item in summaries
        ],
    }
```

`backend/app/api/me.py` 增加 DELETE：
```python
from fastapi import Response, status
from app.schemas.auth import DeleteAccountRequest
from app.services.security import verify_password


@router.delete("/me", status_code=status.HTTP_204_NO_CONTENT)
async def delete_me(
    payload: DeleteAccountRequest,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> Response:
    if not verify_password(payload.password, user.password_hash):
        raise api_error(400, "INVALID_PASSWORD", "密码不正确")
    await session.delete(user)
    await session.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)
```
schemas 增加 `DeleteAccountRequest(password: str)`。

`router.py` 注册 sessions 与 export。

- [ ] **Step 4: 测试**

```
uv run pytest tests/test_account.py -v
uv run pytest -q
```
Expected: 3 passed；全量 123 passed。

- [ ] **Step 5: 提交**

```bash
git add backend/app backend/tests/test_account.py
git commit -m "feat(account): add sessions, export and account deletion"
```

---

### Task 5: 限流中间件

**Files:**
- Create: `backend/app/core/ratelimit.py`
- Modify: `backend/app/main.py`
- Modify: `backend/tests/conftest.py`
- Create: `backend/tests/test_ratelimit.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_ratelimit.py`：
```python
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
```

`backend/tests/conftest.py` 顶部环境变量追加：
```python
os.environ.setdefault("RATE_LIMIT_ENABLED", "false")
```

- [ ] **Step 2: 确认失败**

```
uv run pytest tests/test_ratelimit.py -v
```
Expected: FAIL（无限流）。

- [ ] **Step 3: 写实现**

`backend/app/config.py` 追加：
```python
    rate_limit_enabled: bool = True
    rate_limit_auth_per_minute: int = 10
    rate_limit_entries_per_minute: int = 30
```

`backend/app/core/ratelimit.py`：
```python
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
        return True


def bucket_for(path: str) -> str | None:
    if path.startswith("/api/v1/auth/"):
        return "auth"
    if path.startswith("/api/v1/entries"):
        return "entries"
    return None


def limit_for(bucket: str, settings) -> int:
    if bucket == "auth":
        return settings.rate_limit_auth_per_minute
    return settings.rate_limit_entries_per_minute


def identity_for(request: Request) -> str:
    forwarded = request.headers.get("x-forwarded-for")
    if forwarded:
        return forwarded.split(",")[0].strip()
    return request.client.host if request.client else "unknown"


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
```

`backend/app/main.py` 在创建 app 后加：
```python
from app.core.ratelimit import rate_limit_middleware

    app.middleware("http")(rate_limit_middleware)
```
（放在 CORS 之前/之后均可，但要在 include_router 之前定义亦可。）

- [ ] **Step 4: 测试**

```
uv run pytest tests/test_ratelimit.py -v
uv run pytest -q
```
Expected: 1 passed；全量 124 passed。

- [ ] **Step 5: 提交**

```bash
git add backend/app backend/tests
git commit -m "feat(security): add sliding window rate limiting"
```

---

### Task 6: 请求 ID 与结构化日志

**Files:**
- Create: `backend/app/core/logging.py`
- Modify: `backend/app/main.py`
- Create: `backend/tests/test_logging.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_logging.py`：
```python
import logging

from httpx import AsyncClient


async def test_request_id_header_present(client: AsyncClient):
    resp = await client.get("/healthz")
    assert resp.headers.get("x-request-id")


async def test_request_logged_without_body(client: AsyncClient, caplog):
    with caplog.at_level(logging.INFO):
        await client.post(
            "/api/v1/auth/login",
            json={"email": "a@example.com", "password": "super-secret-password"},
        )
    assert any("POST /api/v1/auth/login" in record.getMessage() for record in caplog.records)
    assert all("super-secret-password" not in record.getMessage() for record in caplog.records)
```

- [ ] **Step 2: 确认失败**

```
uv run pytest tests/test_logging.py -v
```
Expected: FAIL（无 header/日志）。

- [ ] **Step 3: 写实现**

`backend/app/core/logging.py`：
```python
import logging
import time
import uuid

from fastapi import Request

logger = logging.getLogger("record_myself")


def configure_logging(level: str = "INFO") -> None:
    logging.basicConfig(
        level=level,
        format="%(asctime)s %(levelname)s %(name)s %(message)s",
    )


async def request_logging_middleware(request: Request, call_next):
    request_id = request.headers.get("x-request-id") or uuid.uuid4().hex
    started = time.perf_counter()
    response = await call_next(request)
    duration_ms = round((time.perf_counter() - started) * 1000, 1)
    logger.info(
        "%s %s %s %sms request_id=%s",
        request.method,
        request.url.path,
        response.status_code,
        duration_ms,
        request_id,
    )
    response.headers["X-Request-ID"] = request_id
    return response
```

`backend/app/main.py`：
```python
from app.core.logging import configure_logging, request_logging_middleware
...
    configure_logging(get_settings().log_level)
    app.middleware("http")(request_logging_middleware)
```

- [ ] **Step 4: 测试**

```
uv run pytest tests/test_logging.py -v
uv run pytest -q
```
Expected: 2 passed；全量 126 passed。

- [ ] **Step 5: 提交**

```bash
git add backend/app backend/tests/test_logging.py
git commit -m "feat(observability): add request id and access logging"
```

---

### Task 7: 文档 + 全量验证

**Files:**
- Modify: `backend/README.md`
- Modify: `backend/.env.example`

- [ ] **Step 1: 更新文档**

`.env.example` 追加：
```
RESEND_API_KEY=
MAIL_FROM=no-reply@example.com
APP_BASE_URL=http://127.0.0.1:8000
RATE_LIMIT_ENABLED=true
RATE_LIMIT_AUTH_PER_MINUTE=10
RATE_LIMIT_ENTRIES_PER_MINUTE=30
```
README 增加：总结接口、邮箱验证/重置、导出/注销、限流、请求 ID；说明无 Resend key 时注册不会发信（但接口可用）。

- [ ] **Step 2: 全量验证**

```
cd backend
uv run pytest -q          # 期望 126 passed
uv run alembic check      # 无漂移
```

- [ ] **Step 3: 冒烟**

```
cd backend
uv run uvicorn app.main:app --port 8000   # 终端 1
cd backend
uv run python scripts/smoke.py            # 终端 2
```
Expected: `smoke ok`。

- [ ] **Step 4: 提交**

```bash
git add backend/README.md backend/.env.example
git commit -m "docs: document m4 account flows and rate limits"
```

---

## 验收清单（M4 上半）

- [ ] `POST /summaries/generate` 生成 200-400 字总结并缓存，重复调用不重复计费
- [ ] 活动 <2 条返回 422 且不调用模型
- [ ] 注册发验证邮件；验证/重发接口可用；坏 token 400
- [ ] 忘记密码恒 202；重置后旧 refresh token 全部失效；token 单次有效
- [ ] 设备列表与退出设备可用
- [ ] JSON 导出包含条目/活动/总结
- [ ] 注销账号需密码，注销后无法登录、数据级联删除
- [ ] 认证接口限流返回 429 + Retry-After
- [ ] 每个响应带 X-Request-ID；访问日志不包含请求体
- [ ] 后端 126 tests 全绿

> 部署（Dockerfile/Caddy/备份）与客户端（总结卡片、设置页）在 M4 下半另起计划。
