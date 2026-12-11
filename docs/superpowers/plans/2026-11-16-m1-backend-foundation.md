# M1 后端骨架 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task with a fresh subagent per task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 搭出可运行、可测试的后端地基：PostgreSQL + FastAPI + 邮箱密码鉴权（JWT + refresh 轮换）+ entries/activities 表与 CRUD + Docker Compose，为 M2 的 AI 解析提供稳定接口。

**Architecture:** FastAPI 路由 → 依赖（鉴权/DB）→ 服务层 → SQLAlchemy 模型；路由薄、业务在 `app/services/`；所有按用户查询强制 `user_id` 过滤，跨用户返回 404；解析器先做占位实现（返回空活动），M2 替换为真实 LLM，接口契约不变。

**Tech Stack:** Python 3.13 / uv / FastAPI / SQLAlchemy 2.0 async / asyncpg（运行时）+ psycopg（Alembic、测试建表）/ Alembic / Pydantic v2 / PyJWT / pwdlib（Argon2id）/ pytest + pytest-asyncio + httpx / PostgreSQL 16（Docker）

**前置条件：** 已安装 uv 与 Docker；仓库根目录为当前工作目录；所有后端命令在 `backend/` 下执行。

**目录约定：**
```
backend/
  pyproject.toml
  alembic.ini
  alembic/
  app/
    config.py  db.py  main.py
    models/    schemas/    api/    services/
  tests/
    conftest.py
deploy/
  docker-compose.yml
  initdb/01-test-db.sql
```

---

### Task 1: 项目骨架 + 配置 + /healthz

**Files:**
- Create: `backend/pyproject.toml`
- Create: `backend/app/__init__.py`
- Create: `backend/app/config.py`
- Create: `backend/app/main.py`
- Create: `backend/tests/test_health.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_health.py`：
```python
from httpx import ASGITransport, AsyncClient

from app.main import app


async def test_healthz_returns_ok():
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        resp = await client.get("/healthz")
    assert resp.status_code == 200
    assert resp.json() == {"status": "ok"}
```

- [ ] **Step 2: 运行测试确认失败**

```
cd backend
uv run pytest tests/test_health.py -v
```
Expected: FAIL，`ModuleNotFoundError: No module named 'app'` 或 `httpx` 未安装。

- [ ] **Step 3: 写实现**

`backend/pyproject.toml`：
```toml
[project]
name = "record-myself-api"
version = "0.1.0"
requires-python = ">=3.13"
dependencies = [
    "fastapi>=0.115.0",
    "uvicorn[standard]>=0.32.0",
    "sqlalchemy[asyncio]>=2.0.36",
    "asyncpg>=0.30.0",
    "psycopg[binary]>=3.2.0",
    "alembic>=1.14.0",
    "pydantic>=2.9.0",
    "pydantic-settings>=2.6.0",
    "email-validator>=2.2.0",
    "pwdlib[argon2]>=0.2.1",
    "PyJWT>=2.9.0",
]

[dependency-groups]
dev = [
    "pytest>=8.3.0",
    "pytest-asyncio>=0.24.0",
    "httpx>=0.27.0",
]

[tool.pytest.ini_options]
asyncio_mode = "auto"
asyncio_default_fixture_loop_scope = "session"
asyncio_default_test_loop_scope = "session"
pythonpath = ["."]
testpaths = ["tests"]
```

`backend/app/__init__.py`：空文件。

`backend/app/config.py`：
```python
from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql+asyncpg://postgres:postgres@localhost:5434/record"
    jwt_secret: str = "dev-only-change-me"
    access_ttl_minutes: int = 15
    refresh_ttl_days: int = 30
    allow_registration: bool = True
    log_level: str = "INFO"


@lru_cache
def get_settings() -> Settings:
    return Settings()
```

`backend/app/main.py`：
```python
from fastapi import FastAPI


def create_app() -> FastAPI:
    app = FastAPI(title="Record Myself API", version="0.1.0")

    @app.get("/healthz")
    async def healthz() -> dict[str, str]:
        return {"status": "ok"}

    return app


app = create_app()
```

- [ ] **Step 4: 运行测试确认通过**

```
uv run pytest tests/test_health.py -v
```
Expected: `1 passed`。

- [ ] **Step 5: 提交**

```bash
git add backend/pyproject.toml backend/uv.lock backend/app/__init__.py backend/app/config.py backend/app/main.py backend/tests/test_health.py
git commit -m "feat(api): bootstrap FastAPI app with health check"
```

---

### Task 2: PostgreSQL（Docker）+ 数据库会话 + /readyz

**Files:**
- Create: `deploy/docker-compose.yml`
- Create: `deploy/initdb/01-test-db.sql`
- Create: `backend/app/db.py`
- Modify: `backend/app/main.py`
- Create: `backend/tests/conftest.py`
- Create: `backend/tests/test_readyz.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/conftest.py`：
```python
import os

import pytest
from httpx import ASGITransport, AsyncClient

_db_url = os.environ.get(
    "TEST_DATABASE_URL", "postgresql+asyncpg://postgres:postgres@localhost:5434/record_test"
)
_db_name = _db_url.rsplit("/", 1)[-1].split("?", 1)[0]
if not _db_name.endswith("_test"):
    raise RuntimeError(f"拒绝在非测试库上运行测试：{_db_name}")
os.environ["DATABASE_URL"] = _db_url
os.environ["JWT_SECRET"] = "test-secret"


@pytest.fixture
async def client():
    from app.main import app

    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as c:
        yield c


@pytest.fixture(scope="session", autouse=True)
async def dispose_engine():
    yield
    from app.db import engine

    await engine.dispose()
```

`backend/tests/test_readyz.py`：
```python
async def test_readyz_returns_ready_when_db_up(client):
    resp = await client.get("/readyz")
    assert resp.status_code == 200
    assert resp.json() == {"status": "ready"}
```

- [ ] **Step 2: 运行测试确认失败**

```
cd backend
uv run pytest tests/test_readyz.py -v
```
Expected: FAIL，`404 Not Found`（`/readyz` 不存在）。

- [ ] **Step 3: 写实现**

`deploy/docker-compose.yml`：
```yaml
services:
  db:
    image: postgres:16
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      POSTGRES_DB: record
    ports:
      - "5434:5432"
    volumes:
      - pgdata:/var/lib/postgresql/data
      - ./initdb:/docker-entrypoint-initdb.d:ro
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres -d record"]
      interval: 5s
      timeout: 3s
      retries: 10
      start_period: 10s

volumes:
  pgdata:
```

> 本机 5432 已被其他 Postgres 占用，因此宿主端口固定用 `5434`（容器内仍是 5432）；所有连接串统一写 `localhost:5434`。

`deploy/initdb/01-test-db.sql`：
```sql
CREATE DATABASE record_test;
```

`backend/app/db.py`：
```python
from collections.abc import AsyncIterator

from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine

from app.config import get_settings

engine = create_async_engine(
    get_settings().database_url,
    pool_pre_ping=True,
    connect_args={"timeout": 3},
)
SessionLocal = async_sessionmaker(engine, expire_on_commit=False, class_=AsyncSession)


async def get_session() -> AsyncIterator[AsyncSession]:
    async with SessionLocal() as session:
        yield session
```

`backend/app/main.py`：
```python
import asyncio
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.responses import JSONResponse
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

from app.db import engine


@asynccontextmanager
async def lifespan(app: FastAPI):
    yield
    await engine.dispose()


def create_app() -> FastAPI:
    app = FastAPI(title="Record Myself API", version="0.1.0", lifespan=lifespan)

    @app.get("/healthz")
    async def healthz() -> dict[str, str]:
        return {"status": "ok"}

    @app.get("/readyz")
    async def readyz():
        try:
            async with asyncio.timeout(3):
                async with engine.connect() as conn:
                    await conn.execute(text("SELECT 1"))
        except (SQLAlchemyError, OSError, TimeoutError):
            return JSONResponse(status_code=503, content={"status": "unready"})
        return {"status": "ready"}

    return app


app = create_app()
```

- [ ] **Step 4: 启动数据库并跑测试**

```
cd deploy
docker compose up -d db
docker compose exec db pg_isready -U postgres -d record
cd ../backend
uv run pytest tests/test_readyz.py -v
```
Expected: `accepting connections`；`1 passed`。

- [ ] **Step 5: 提交**

```bash
git add deploy backend/app/db.py backend/app/main.py backend/tests/conftest.py backend/tests/test_readyz.py
git commit -m "feat(db): add postgres compose and async session with ready check"
```

---

### Task 3: 用户模型 + Alembic 迁移 + 测试库夹具

**Files:**
- Create: `backend/app/models/__init__.py`
- Create: `backend/app/models/base.py`
- Create: `backend/app/models/user.py`
- Create: `backend/alembic.ini` + `backend/alembic/`（`alembic init` 生成后修改 `env.py`）
- Modify: `backend/tests/conftest.py`
- Create: `backend/tests/test_users.py`
- Create: `backend/tests/test_migrations.py`

- [ ] **Step 1: 写失败测试**

在 `backend/tests/conftest.py` 追加（保留已有内容；`prepare_db` 用 `alembic upgrade head` 建表而不是 `create_all`，避免"模型改了但迁移忘写"的漂移在测试里静默通过）：
```python
from pathlib import Path

from alembic import command
from alembic.config import Config as AlembicConfig
from sqlalchemy import create_engine, text

BACKEND_DIR = Path(__file__).resolve().parents[1]


def _alembic_config() -> AlembicConfig:
    cfg = AlembicConfig(str(BACKEND_DIR / "alembic.ini"))
    cfg.set_main_option("script_location", str(BACKEND_DIR / "alembic"))
    return cfg


def _drop_schema() -> None:
    from app.models import Base  # 导入 app.models 才会注册全部表

    eng = create_engine(SYNC_URL)
    Base.metadata.drop_all(eng)
    # drop_all 不会清理 alembic_version；残留会让下一次 upgrade 变成 no-op
    with eng.begin() as conn:
        conn.execute(text("DROP TABLE IF EXISTS alembic_version"))
    eng.dispose()


SYNC_URL = os.environ["DATABASE_URL"].replace("+asyncpg", "+psycopg")


@pytest.fixture(scope="session", autouse=True)
def prepare_db():
    _drop_schema()
    command.upgrade(_alembic_config(), "head")
    yield
    _drop_schema()


@pytest.fixture(scope="session", autouse=True)
async def dispose_engine(prepare_db):
    yield
    from app.db import engine

    await engine.dispose()


@pytest.fixture(autouse=True)
def clean_db(prepare_db):
    from app.models import Base

    eng = create_engine(SYNC_URL)
    with eng.begin() as conn:
        for table in reversed(Base.metadata.sorted_tables):
            conn.execute(table.delete())
    eng.dispose()
```

`backend/tests/test_migrations.py`：
```python
from pathlib import Path

from alembic import command
from alembic.config import Config

BACKEND_DIR = Path(__file__).resolve().parents[1]


def test_models_match_migrations():
    cfg = Config(str(BACKEND_DIR / "alembic.ini"))
    cfg.set_main_option("script_location", str(BACKEND_DIR / "alembic"))
    command.check(cfg)
```

`backend/tests/test_users.py`：
```python
from app.db import SessionLocal
from app.models.user import User


async def test_user_roundtrip():
    async with SessionLocal() as session:
        user = User(email="a@example.com", password_hash="x")
        session.add(user)
        await session.commit()
        await session.refresh(user)
        assert user.id is not None
        assert user.timezone == "Asia/Shanghai"
        assert user.created_at is not None
```

- [ ] **Step 2: 运行测试确认失败**

```
cd backend
uv run pytest tests/test_users.py -v
```
Expected: FAIL，`ModuleNotFoundError: No module named 'app.models'`。

- [ ] **Step 3: 写模型**

`backend/app/models/base.py`：
```python
import uuid
from datetime import datetime

from sqlalchemy import DateTime, func, text
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column


class Base(DeclarativeBase):
    pass


class IdMixin:
    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, server_default=text("gen_random_uuid()")
    )


class TimestampMixin:
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=False
    )
```

`backend/app/models/user.py`：
```python
from datetime import datetime

from sqlalchemy import DateTime, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, IdMixin, TimestampMixin


class User(IdMixin, TimestampMixin, Base):
    __tablename__ = "users"

    email: Mapped[str] = mapped_column(String(320), unique=True, nullable=False)
    password_hash: Mapped[str] = mapped_column(Text, nullable=False)
    timezone: Mapped[str] = mapped_column(String(64), nullable=False, server_default="Asia/Shanghai")
    email_verified_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    last_login_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
```

`backend/app/models/__init__.py`：
```python
from app.models.base import Base
from app.models.user import User

__all__ = ["Base", "User"]
```

- [ ] **Step 4: 初始化 Alembic 并生成首个迁移**

```
cd backend
uv run alembic init alembic
```
然后修改 `backend/alembic/env.py`：把 `target_metadata = None` 换成
```python
from app.config import get_settings
from app.models import Base

config.set_main_option(
    "sqlalchemy.url",
    get_settings().database_url.replace("+asyncpg", "+psycopg").replace("%", "%%"),
)
target_metadata = Base.metadata
```
（`config` 在该文件里已存在；`set_main_option` 放在 `context.configure(...)` 之前。）

生成并执行迁移：
```
uv run alembic revision --autogenerate -m "users"
uv run alembic upgrade head
```
Expected: `Generating .../versions/*_users.py ... done`；`Running upgrade -> ..., users`。

> 若 `record_test` 库不存在（例如数据卷已初始化过，`initdb` 脚本不会重跑），先手动建库：
> `docker compose -f ../deploy/docker-compose.yml exec db createdb -U postgres record_test`

验证：
```
docker compose -f ../deploy/docker-compose.yml exec db psql -U postgres -d record -c "\d users"
```
Expected: 输出包含 `email`、`password_hash`、`timezone` 等列。

- [ ] **Step 5: 运行测试确认通过**

```
uv run pytest tests/test_users.py -v
```
Expected: `1 passed`；再跑 `uv run pytest -q` 期望 `4 passed`（含迁移一致性用例）。

- [ ] **Step 6: 提交**

```bash
git add backend/app/models backend/alembic backend/alembic.ini backend/tests/conftest.py backend/tests/test_users.py backend/tests/test_migrations.py
git commit -m "feat(models): add users table with initial alembic migration"
```

---

### Task 4: 安全工具（Argon2id + JWT + refresh token 哈希）

**Files:**
- Create: `backend/app/services/__init__.py`（空文件）
- Create: `backend/app/services/security.py`
- Create: `backend/tests/test_security.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_security.py`：
```python
from app.services.security import (
    create_access_token,
    decode_access_token,
    hash_password,
    hash_refresh_token,
    new_refresh_token,
    verify_password,
)


def test_password_hash_roundtrip():
    hashed = hash_password("secret123")
    assert hashed != "secret123"
    assert verify_password("secret123", hashed)
    assert not verify_password("wrong", hashed)


def test_access_token_roundtrip():
    token = create_access_token("u1", "test-secret-key-0123456789abcdef", 15)
    assert decode_access_token(token, "test-secret-key-0123456789abcdef")["sub"] == "u1"


def test_refresh_token_is_hashed():
    raw, hashed = new_refresh_token()
    assert raw != hashed
    assert hashed == hash_refresh_token(raw)
    assert len(hashed) == 64
```

- [ ] **Step 2: 运行测试确认失败**

```
cd backend
uv run pytest tests/test_security.py -v
```
Expected: FAIL，`ModuleNotFoundError: No module named 'app.services'`。

- [ ] **Step 3: 写实现**

`backend/app/services/security.py`：
```python
import hashlib
import secrets
from datetime import datetime, timedelta, timezone

import jwt
from pwdlib import PasswordHash
from pwdlib.exceptions import HashVerificationError, UnknownHashError

_password_hash = PasswordHash.recommended()


def hash_password(password: str) -> str:
    return _password_hash.hash(password)


def verify_password(password: str, password_hash: str) -> bool:
    try:
        return _password_hash.verify(password, password_hash)
    except (UnknownHashError, HashVerificationError):
        return False


def create_access_token(user_id: str, secret: str, ttl_minutes: int) -> str:
    now = datetime.now(timezone.utc)
    payload = {
        "sub": user_id,
        "type": "access",
        "iat": now,
        "exp": now + timedelta(minutes=ttl_minutes),
    }
    return jwt.encode(payload, secret, algorithm="HS256")


def decode_access_token(token: str, secret: str) -> dict:
    payload = jwt.decode(
        token,
        secret,
        algorithms=["HS256"],
        options={"require": ["exp", "iat", "sub", "type"]},
    )
    if payload.get("type") != "access":
        raise jwt.InvalidTokenError("wrong token type")
    return payload


def new_refresh_token() -> tuple[str, str]:
    raw = secrets.token_urlsafe(48)
    return raw, hash_refresh_token(raw)


def hash_refresh_token(raw: str) -> str:
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()
```

- [ ] **Step 4: 运行测试确认通过**

```
uv run pytest tests/test_security.py -v
```
Expected: `6 passed`（含 3 条负向用例：非法哈希返回 False、过期令牌拒绝、refresh 类型令牌被 access 解码器拒绝）。

- [ ] **Step 5: 提交**

```bash
git add backend/app/services backend/tests/test_security.py
git commit -m "feat(auth): add argon2 hashing, jwt access tokens, refresh token hashing"
```

---

### Task 5: refresh_tokens 模型 + 令牌服务（签发 / 轮换 / 重放检测 / 撤销）

**Files:**
- Create: `backend/app/models/token.py`
- Modify: `backend/app/models/__init__.py`
- Create: `backend/app/services/tokens.py`
- Create: `backend/tests/test_tokens.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_tokens.py`：
```python
import uuid
from datetime import datetime, timedelta, timezone

from app.db import SessionLocal
from app.models.token import RefreshToken
from app.models.user import User
from app.services import tokens


async def _make_user() -> User:
    async with SessionLocal() as session:
        user = User(email=f"{uuid.uuid4().hex}@example.com", password_hash="x")
        session.add(user)
        await session.commit()
        await session.refresh(user)
        return user


async def test_issue_and_rotate():
    user = await _make_user()
    async with SessionLocal() as session:
        pair = await tokens.issue_tokens(session, user)
        assert pair["access_token"]
        assert pair["refresh_token"]

        rotated_user, rotated = await tokens.rotate_refresh_token(session, pair["refresh_token"])
        assert rotated_user.id == user.id
        assert rotated["refresh_token"] != pair["refresh_token"]


async def test_reusing_revoked_token_revokes_family():
    user = await _make_user()
    async with SessionLocal() as session:
        pair = await tokens.issue_tokens(session, user)
        _, rotated = await tokens.rotate_refresh_token(session, pair["refresh_token"])

        try:
            await tokens.rotate_refresh_token(session, pair["refresh_token"])
        except tokens.InvalidRefreshTokenError:
            pass
        else:
            raise AssertionError("expected InvalidRefreshTokenError")

        try:
            await tokens.rotate_refresh_token(session, rotated["refresh_token"])
        except tokens.InvalidRefreshTokenError:
            pass
        else:
            raise AssertionError("family should be revoked")


async def test_expired_token_rejected():
    user = await _make_user()
    async with SessionLocal() as session:
        raw, hashed = tokens.new_refresh_token()
        session.add(
            RefreshToken(
                user_id=user.id,
                family_id=uuid.uuid4(),
                token_hash=hashed,
                expires_at=datetime.now(timezone.utc) - timedelta(seconds=1),
            )
        )
        await session.commit()
        try:
            await tokens.rotate_refresh_token(session, raw)
        except tokens.RefreshTokenExpiredError:
            pass
        else:
            raise AssertionError("expected RefreshTokenExpiredError")
```

- [ ] **Step 2: 运行测试确认失败**

```
cd backend
uv run pytest tests/test_tokens.py -v
```
Expected: FAIL，`No module named 'app.models.token'`。

- [ ] **Step 3: 写实现**

`backend/app/models/token.py`：
```python
import uuid
from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, String, text
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, IdMixin


class RefreshToken(IdMixin, Base):
    __tablename__ = "refresh_tokens"

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    family_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), nullable=False)
    token_hash: Mapped[str] = mapped_column(String(64), unique=True, nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    revoked_reason: Mapped[str | None] = mapped_column(String(32))
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=text("now()"), nullable=False
    )
```

`backend/app/services/tokens.py`：
```python
import uuid
from datetime import datetime, timedelta, timezone

from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.models.token import RefreshToken
from app.models.user import User
from app.services.security import create_access_token, hash_refresh_token, new_refresh_token


class InvalidRefreshTokenError(Exception):
    pass


class RefreshTokenExpiredError(Exception):
    pass


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _access_pair(user: User, refresh_raw: str) -> dict[str, str]:
    settings = get_settings()
    return {
        "access_token": create_access_token(str(user.id), settings.jwt_secret, settings.access_ttl_minutes),
        "refresh_token": refresh_raw,
    }


async def issue_tokens(session: AsyncSession, user: User) -> dict[str, str]:
    settings = get_settings()
    raw, hashed = new_refresh_token()
    session.add(
        RefreshToken(
            user_id=user.id,
            family_id=uuid.uuid4(),
            token_hash=hashed,
            expires_at=_now() + timedelta(days=settings.refresh_ttl_days),
        )
    )
    await session.commit()
    return _access_pair(user, raw)


async def rotate_refresh_token(session: AsyncSession, raw: str) -> tuple[User, dict[str, str]]:
    settings = get_settings()
    record = await session.scalar(
        select(RefreshToken).where(RefreshToken.token_hash == hash_refresh_token(raw))
    )
    if record is None:
        raise InvalidRefreshTokenError

    if record.revoked_at is not None:
        await session.execute(
            update(RefreshToken)
            .where(RefreshToken.family_id == record.family_id)
            .values(revoked_at=_now(), revoked_reason="replay")
        )
        await session.commit()
        raise InvalidRefreshTokenError

    if record.expires_at <= _now():
        raise RefreshTokenExpiredError

    user = await session.get(User, record.user_id)
    if user is None:
        raise InvalidRefreshTokenError

    record.revoked_at = _now()
    record.revoked_reason = "rotated"
    new_raw, new_hash = new_refresh_token()
    session.add(
        RefreshToken(
            user_id=user.id,
            family_id=record.family_id,
            token_hash=new_hash,
            expires_at=_now() + timedelta(days=settings.refresh_ttl_days),
        )
    )
    await session.commit()
    return user, _access_pair(user, new_raw)


async def revoke_refresh_token(session: AsyncSession, raw: str) -> None:
    record = await session.scalar(
        select(RefreshToken).where(RefreshToken.token_hash == hash_refresh_token(raw))
    )
    if record is None:
        return
    record.revoked_at = _now()
    record.revoked_reason = "logout"
    await session.commit()
```

`backend/app/models/__init__.py` 追加：
```python
from app.models.token import RefreshToken

__all__ = ["Base", "RefreshToken", "User"]
```

生成迁移：
```
uv run alembic revision --autogenerate -m "refresh_tokens"
uv run alembic upgrade head
```

- [ ] **Step 4: 运行测试确认通过**

```
uv run pytest tests/test_tokens.py -v
```
Expected: `3 passed`。

- [ ] **Step 5: 提交**

```bash
git add backend/app/models backend/app/services/tokens.py backend/alembic backend/tests/test_tokens.py
git commit -m "feat(auth): add refresh token model, rotation and replay detection"
```

---

### Task 6: 注册接口（含统一错误格式）

**Files:**
- Create: `backend/app/api/__init__.py`（空文件）
- Create: `backend/app/api/deps.py`（错误助手 + 后续鉴权依赖的骨架）
- Create: `backend/app/api/router.py`
- Create: `backend/app/api/auth.py`
- Create: `backend/app/schemas/__init__.py`（空文件）
- Create: `backend/app/schemas/auth.py`
- Create: `backend/app/services/auth.py`
- Modify: `backend/app/main.py`
- Create: `backend/tests/test_auth_register.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_auth_register.py`：
```python
from httpx import AsyncClient


async def test_register_returns_tokens(client: AsyncClient):
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": "a@example.com", "password": "secret123", "timezone": "Asia/Shanghai"},
    )
    assert resp.status_code == 201
    body = resp.json()
    assert body["user"]["email"] == "a@example.com"
    assert body["access_token"]
    assert body["refresh_token"]
    assert body["token_type"] == "bearer"


async def test_register_duplicate_email_returns_409(client: AsyncClient):
    payload = {"email": "dup@example.com", "password": "secret123"}
    assert (await client.post("/api/v1/auth/register", json=payload)).status_code == 201
    resp = await client.post("/api/v1/auth/register", json=payload)
    assert resp.status_code == 409
    assert resp.json()["code"] == "EMAIL_TAKEN"


async def test_register_rejects_short_password(client: AsyncClient):
    resp = await client.post(
        "/api/v1/auth/register", json={"email": "short@example.com", "password": "123"}
    )
    assert resp.status_code == 422
```

- [ ] **Step 2: 运行测试确认失败**

```
cd backend
uv run pytest tests/test_auth_register.py -v
```
Expected: FAIL，`404 Not Found`。

- [ ] **Step 3: 写实现**

`backend/app/api/deps.py`：
```python
from fastapi import HTTPException


def api_error(status_code: int, code: str, message: str) -> HTTPException:
    return HTTPException(status_code=status_code, detail={"code": code, "message": message})
```

`backend/app/schemas/auth.py`：
```python
import uuid

from pydantic import BaseModel, ConfigDict, EmailStr, Field


class RegisterRequest(BaseModel):
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    timezone: str = "Asia/Shanghai"


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    email: str
    timezone: str


class TokenPair(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"


class AuthResponse(TokenPair):
    user: UserOut
```

`backend/app/services/auth.py`：
```python
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.user import User
from app.services.security import hash_password


class EmailTakenError(Exception):
    pass


async def create_user(session: AsyncSession, email: str, password: str, timezone: str) -> User:
    normalized = email.strip().lower()
    existing = await session.scalar(select(User).where(User.email == normalized))
    if existing is not None:
        raise EmailTakenError
    user = User(email=normalized, password_hash=hash_password(password), timezone=timezone)
    session.add(user)
    await session.commit()
    await session.refresh(user)
    return user
```

`backend/app/api/auth.py`：
```python
from fastapi import APIRouter, Depends, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error
from app.config import get_settings
from app.db import get_session
from app.schemas.auth import AuthResponse, RegisterRequest, UserOut
from app.services import auth as auth_service
from app.services import tokens

router = APIRouter(prefix="/auth", tags=["auth"])


@router.post("/register", response_model=AuthResponse, status_code=status.HTTP_201_CREATED)
async def register(
    payload: RegisterRequest, session: AsyncSession = Depends(get_session)
) -> AuthResponse:
    if not get_settings().allow_registration:
        raise api_error(403, "REGISTRATION_CLOSED", "注册已关闭")
    try:
        user = await auth_service.create_user(
            session, payload.email, payload.password, payload.timezone
        )
    except auth_service.EmailTakenError:
        raise api_error(409, "EMAIL_TAKEN", "该邮箱已注册") from None
    pair = await tokens.issue_tokens(session, user)
    return AuthResponse(user=UserOut.model_validate(user), **pair)
```

`backend/app/api/router.py`：
```python
from fastapi import APIRouter

from app.api import auth

api_router = APIRouter()
api_router.include_router(auth.router)
```

`backend/app/main.py`：
```python
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse
from sqlalchemy import text
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.api.router import api_router
from app.db import engine


def create_app() -> FastAPI:
    app = FastAPI(title="Record Myself API", version="0.1.0")
    app.include_router(api_router, prefix="/api/v1")

    @app.exception_handler(StarletteHTTPException)
    async def http_error(request: Request, exc: StarletteHTTPException) -> JSONResponse:
        detail = exc.detail
        if isinstance(detail, dict) and "code" in detail:
            return JSONResponse(status_code=exc.status_code, content=detail)
        return JSONResponse(
            status_code=exc.status_code,
            content={"code": "HTTP_ERROR", "message": str(detail)},
        )

    @app.get("/healthz")
    async def healthz() -> dict[str, str]:
        return {"status": "ok"}

    @app.get("/readyz")
    async def readyz() -> dict[str, str]:
        async with engine.connect() as conn:
            await conn.execute(text("SELECT 1"))
        return {"status": "ready"}

    return app


app = create_app()
```

- [ ] **Step 4: 运行测试确认通过**

```
uv run pytest tests/test_auth_register.py -v
```
Expected: `3 passed`。

- [ ] **Step 5: 提交**

```bash
git add backend/app/api backend/app/schemas backend/app/services/auth.py backend/app/main.py backend/tests/test_auth_register.py
git commit -m "feat(auth): add registration endpoint with unified error format"
```

---

### Task 7: 登录接口 + /auth/refresh + /auth/logout

**Files:**
- Modify: `backend/app/schemas/auth.py`
- Modify: `backend/app/services/auth.py`
- Modify: `backend/app/api/auth.py`
- Create: `backend/tests/test_auth_login.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_auth_login.py`：
```python
import uuid

from httpx import AsyncClient


async def _register(client: AsyncClient) -> dict:
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    resp = await client.post(
        "/api/v1/auth/register", json={"email": email, "password": "secret123"}
    )
    return resp.json()


async def test_login_returns_tokens(client: AsyncClient):
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    await client.post("/api/v1/auth/register", json={"email": email, "password": "secret123"})
    resp = await client.post(
        "/api/v1/auth/login", json={"email": email, "password": "secret123"}
    )
    assert resp.status_code == 200
    assert resp.json()["access_token"]


async def test_login_wrong_password_returns_generic_401(client: AsyncClient):
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    await client.post("/api/v1/auth/register", json={"email": email, "password": "secret123"})
    resp = await client.post(
        "/api/v1/auth/login", json={"email": email, "password": "wrong-pass"}
    )
    assert resp.status_code == 401
    assert resp.json()["code"] == "INVALID_CREDENTIALS"
    assert "邮箱或密码错误" == resp.json()["message"]


async def test_refresh_rotates_and_invalidates_old_token(client: AsyncClient):
    pair = await _register(client)
    resp = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": pair["refresh_token"]}
    )
    assert resp.status_code == 200
    new_pair = resp.json()
    assert new_pair["refresh_token"] != pair["refresh_token"]

    replay = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": pair["refresh_token"]}
    )
    assert replay.status_code == 401


async def test_logout_revokes_refresh_token(client: AsyncClient):
    pair = await _register(client)
    resp = await client.post(
        "/api/v1/auth/logout", json={"refresh_token": pair["refresh_token"]}
    )
    assert resp.status_code == 204
    replay = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": pair["refresh_token"]}
    )
    assert replay.status_code == 401
```

- [ ] **Step 2: 运行测试确认失败**

```
cd backend
uv run pytest tests/test_auth_login.py -v
```
Expected: FAIL，`404 Not Found`。

- [ ] **Step 3: 写实现**

`backend/app/schemas/auth.py` 追加：
```python
class LoginRequest(BaseModel):
    email: EmailStr
    password: str


class RefreshRequest(BaseModel):
    refresh_token: str
```

`backend/app/services/auth.py` 追加：
```python
from app.services.security import verify_password


class InvalidCredentialsError(Exception):
    pass


async def authenticate(session: AsyncSession, email: str, password: str) -> User:
    normalized = email.strip().lower()
    user = await session.scalar(select(User).where(User.email == normalized))
    if user is None or not verify_password(password, user.password_hash):
        raise InvalidCredentialsError
    return user
```

`backend/app/api/auth.py` 追加（import 处补 `LoginRequest`、`RefreshRequest`、`Response`、`InvalidCredentialsError`）：
```python
@router.post("/login", response_model=AuthResponse)
async def login(payload: LoginRequest, session: AsyncSession = Depends(get_session)) -> AuthResponse:
    try:
        user = await auth_service.authenticate(session, payload.email, payload.password)
    except auth_service.InvalidCredentialsError:
        raise api_error(401, "INVALID_CREDENTIALS", "邮箱或密码错误") from None
    user.last_login_at = datetime.now(timezone.utc)
    await session.commit()
    pair = await tokens.issue_tokens(session, user)
    return AuthResponse(user=UserOut.model_validate(user), **pair)


@router.post("/refresh", response_model=AuthResponse)
async def refresh(payload: RefreshRequest, session: AsyncSession = Depends(get_session)) -> AuthResponse:
    try:
        user, pair = await tokens.rotate_refresh_token(session, payload.refresh_token)
    except tokens.InvalidRefreshTokenError:
        raise api_error(401, "INVALID_REFRESH_TOKEN", "登录已失效，请重新登录") from None
    except tokens.RefreshTokenExpiredError:
        raise api_error(401, "REFRESH_TOKEN_EXPIRED", "登录已过期，请重新登录") from None
    return AuthResponse(user=UserOut.model_validate(user), **pair)


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
async def logout(payload: RefreshRequest, session: AsyncSession = Depends(get_session)) -> Response:
    await tokens.revoke_refresh_token(session, payload.refresh_token)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
```
文件头部补：
```python
from datetime import datetime, timezone

from fastapi import Response
```

- [ ] **Step 4: 运行测试确认通过**

```
uv run pytest tests/test_auth_login.py -v
```
Expected: `4 passed`。

- [ ] **Step 5: 提交**

```bash
git add backend/app/schemas/auth.py backend/app/services/auth.py backend/app/api/auth.py backend/tests/test_auth_login.py
git commit -m "feat(auth): add login, refresh rotation and logout endpoints"
```

---

### Task 8: 当前用户依赖 + GET /me

**Files:**
- Modify: `backend/app/api/deps.py`
- Create: `backend/app/api/me.py`
- Modify: `backend/app/api/router.py`
- Create: `backend/tests/test_me.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_me.py`：
```python
import uuid

import pytest
from httpx import AsyncClient


async def _register(client: AsyncClient) -> dict:
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    resp = await client.post(
        "/api/v1/auth/register", json={"email": email, "password": "secret123"}
    )
    return resp.json()


async def test_me_returns_current_user(client: AsyncClient):
    pair = await _register(client)
    resp = await client.get(
        "/api/v1/me", headers={"Authorization": f"Bearer {pair['access_token']}"}
    )
    assert resp.status_code == 200
    assert resp.json()["email"] == pair["user"]["email"]


async def test_me_without_token_returns_401(client: AsyncClient):
    resp = await client.get("/api/v1/me")
    assert resp.status_code == 401
    assert resp.json()["code"] == "UNAUTHORIZED"


async def test_me_with_garbage_token_returns_401(client: AsyncClient):
    resp = await client.get(
        "/api/v1/me", headers={"Authorization": "Bearer not-a-jwt"}
    )
    assert resp.status_code == 401


async def test_update_timezone(client: AsyncClient):
    pair = await _register(client)
    resp = await client.patch(
        "/api/v1/me",
        json={"timezone": "Europe/Berlin"},
        headers={"Authorization": f"Bearer {pair['access_token']}"},
    )
    assert resp.status_code == 200
    assert resp.json()["timezone"] == "Europe/Berlin"
```

- [ ] **Step 2: 运行测试确认失败**

```
cd backend
uv run pytest tests/test_me.py -v
```
Expected: FAIL，`404 Not Found`。

- [ ] **Step 3: 写实现**

`backend/app/api/deps.py`：
```python
import uuid

import jwt
from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.db import get_session
from app.models.user import User
from app.services.security import decode_access_token

_bearer = HTTPBearer(auto_error=False)


def api_error(status_code: int, code: str, message: str) -> HTTPException:
    return HTTPException(status_code=status_code, detail={"code": code, "message": message})


async def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer),
    session: AsyncSession = Depends(get_session),
) -> User:
    if credentials is None:
        raise api_error(401, "UNAUTHORIZED", "未登录")
    try:
        payload = decode_access_token(credentials.credentials, get_settings().jwt_secret)
    except jwt.ExpiredSignatureError:
        raise api_error(401, "TOKEN_EXPIRED", "登录已过期，请重新登录") from None
    except jwt.InvalidTokenError:
        raise api_error(401, "UNAUTHORIZED", "登录状态无效") from None
    user = await session.get(User, uuid.UUID(payload["sub"]))
    if user is None:
        raise api_error(401, "UNAUTHORIZED", "用户不存在")
    return user
```

`backend/app/schemas/auth.py` 追加：
```python
class MeUpdateRequest(BaseModel):
    timezone: str | None = None
```

`backend/app/api/me.py`：
```python
from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user
from app.db import get_session
from app.models.user import User
from app.schemas.auth import MeUpdateRequest, UserOut

router = APIRouter(tags=["me"])


@router.get("/me", response_model=UserOut)
async def read_me(user: User = Depends(get_current_user)) -> User:
    return user


@router.patch("/me", response_model=UserOut)
async def update_me(
    payload: MeUpdateRequest,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> User:
    if payload.timezone is not None:
        user.timezone = payload.timezone
    await session.commit()
    await session.refresh(user)
    return user
```

`backend/app/api/router.py`：
```python
from fastapi import APIRouter

from app.api import auth, me

api_router = APIRouter()
api_router.include_router(auth.router)
api_router.include_router(me.router)
```

- [ ] **Step 4: 运行测试确认通过**

```
uv run pytest tests/test_me.py -v
```
Expected: `4 passed`。

- [ ] **Step 5: 提交**

```bash
git add backend/app/api backend/app/schemas/auth.py backend/tests/test_me.py
git commit -m "feat(auth): add current-user dependency and /me endpoints"
```

---

### Task 9: entries / activities 模型 + 迁移

**Files:**
- Create: `backend/app/models/entry.py`
- Create: `backend/app/models/activity.py`
- Modify: `backend/app/models/__init__.py`
- Create: `backend/tests/test_models_entries.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_models_entries.py`：
```python
import uuid
from datetime import datetime, timezone

from app.db import SessionLocal
from app.models.activity import Activity
from app.models.entry import Entry
from app.models.user import User


async def test_entry_with_activities():
    async with SessionLocal() as session:
        user = User(email=f"{uuid.uuid4().hex}@example.com", password_hash="x")
        session.add(user)
        await session.commit()
        await session.refresh(user)

        entry = Entry(
            user_id=user.id,
            raw_text="刚锻炼了30分钟，散步为主",
            request_id="req-1",
            input_at=datetime.now(timezone.utc),
            status="parsed",
        )
        session.add(entry)
        await session.commit()
        await session.refresh(entry)

        activity = Activity(
            entry_id=entry.id,
            user_id=user.id,
            occurred_at=datetime.now(timezone.utc),
            time_precision="minute",
            time_of_day="exact",
            title="散步",
            behavior_kind="did",
            behavior_key="散步",
            category="运动",
            duration_minutes=30,
            source="ai",
        )
        session.add(activity)
        await session.commit()
        await session.refresh(activity)
        assert activity.version == 1
        assert activity.is_trivial is False
        assert activity.components == []
```

- [ ] **Step 2: 运行测试确认失败**

```
cd backend
uv run pytest tests/test_models_entries.py -v
```
Expected: FAIL，`No module named 'app.models.entry'`。

- [ ] **Step 3: 写实现**

`backend/app/models/entry.py`：
```python
import uuid
from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, Index, String, Text, text
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.models.base import Base, IdMixin, TimestampMixin


class Entry(IdMixin, TimestampMixin, Base):
    __tablename__ = "entries"
    __table_args__ = (
        Index(
            "uq_entries_user_request",
            "user_id",
            "request_id",
            unique=True,
            postgresql_where=text("deleted_at IS NULL"),
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    raw_text: Mapped[str] = mapped_column(Text, nullable=False)
    request_id: Mapped[str] = mapped_column(String(64), nullable=False)
    input_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, index=True)
    client_tz: Mapped[str | None] = mapped_column(String(64))
    status: Mapped[str] = mapped_column(String(16), nullable=False, default="parsing")
    error_message: Mapped[str | None] = mapped_column(String(200))
    llm_model: Mapped[str | None] = mapped_column(String(64))
    prompt_version: Mapped[str | None] = mapped_column(String(32))
    parsed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    deleted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    activities: Mapped[list["Activity"]] = relationship(  # noqa: F821
        back_populates="entry", cascade="all, delete-orphan", lazy="selectin"
    )
```

`backend/app/models/activity.py`：
```python
import uuid
from datetime import datetime

from sqlalchemy import (
    ARRAY,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Integer,
    SmallInteger,
    String,
    Text,
    text,
)
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.models.base import Base, IdMixin, TimestampMixin

CATEGORIES = ("运动", "工作", "学习", "生活", "社交", "休息娱乐", "健康", "其他")


class Activity(IdMixin, TimestampMixin, Base):
    __tablename__ = "activities"
    __table_args__ = (
        CheckConstraint(
            "category IN ('运动','工作','学习','生活','社交','休息娱乐','健康','其他')",
            name="ck_activities_category",
        ),
        CheckConstraint("behavior_kind IN ('did','did_not')", name="ck_activities_behavior_kind"),
        CheckConstraint(
            "valence IS NULL OR valence IN ('positive','neutral','negative')",
            name="ck_activities_valence",
        ),
        CheckConstraint(
            "mood_score IS NULL OR (mood_score BETWEEN -2 AND 2)", name="ck_activities_mood"
        ),
        CheckConstraint(
            "time_precision IN ('minute','hour','period','day')", name="ck_activities_precision"
        ),
        CheckConstraint(
            "time_of_day IN ('exact','morning','afternoon','evening','night','unknown')",
            name="ck_activities_tod",
        ),
        CheckConstraint(
            "intensity IN ('low','medium','high','unknown')", name="ck_activities_intensity"
        ),
        CheckConstraint("source IN ('ai','manual')", name="ck_activities_source"),
        CheckConstraint(
            "behavior_kind <> 'did_not' OR duration_minutes IS NULL",
            name="ck_activities_not_done_has_no_duration",
        ),
        CheckConstraint(
            "duration_minutes IS NULL OR (duration_minutes BETWEEN 1 AND 1440)",
            name="ck_activities_duration_range",
        ),
    )

    entry_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("entries.id", ondelete="CASCADE"), nullable=False, index=True
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    occurred_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    time_precision: Mapped[str] = mapped_column(String(8), nullable=False, default="period")
    time_of_day: Mapped[str] = mapped_column(String(16), nullable=False, default="unknown")
    title: Mapped[str] = mapped_column(String(80), nullable=False)
    behavior_kind: Mapped[str] = mapped_column(String(8), nullable=False, default="did")
    behavior_key: Mapped[str | None] = mapped_column(String(20))
    category: Mapped[str] = mapped_column(String(16), nullable=False)
    tags: Mapped[list[str]] = mapped_column(ARRAY(Text), nullable=False, server_default=text("'{}'"))
    detail: Mapped[str | None] = mapped_column(Text)
    duration_minutes: Mapped[int | None] = mapped_column(Integer)
    is_concurrent: Mapped[bool] = mapped_column(nullable=False, server_default=text("false"))
    is_trivial: Mapped[bool] = mapped_column(nullable=False, server_default=text("false"))
    components: Mapped[list] = mapped_column(JSONB, nullable=False, server_default=text("'[]'"))
    outcomes: Mapped[list[str]] = mapped_column(
        ARRAY(Text), nullable=False, server_default=text("'{}'")
    )
    intensity: Mapped[str] = mapped_column(String(8), nullable=False, default="unknown")
    mood_score: Mapped[int | None] = mapped_column(SmallInteger)
    mood_label: Mapped[str | None] = mapped_column(String(20))
    valence: Mapped[str | None] = mapped_column(String(8))
    source: Mapped[str] = mapped_column(String(8), nullable=False, default="ai")
    prompt_version: Mapped[str | None] = mapped_column(String(32))
    version: Mapped[int] = mapped_column(Integer, nullable=False, server_default=text("1"))
    deleted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    entry: Mapped["Entry"] = relationship(back_populates="activities")  # noqa: F821
```

`backend/app/models/__init__.py`：
```python
from app.models.activity import Activity
from app.models.base import Base
from app.models.entry import Entry
from app.models.token import RefreshToken
from app.models.user import User

__all__ = ["Activity", "Base", "Entry", "RefreshToken", "User"]
```

生成迁移：
```
uv run alembic revision --autogenerate -m "entries_and_activities"
uv run alembic upgrade head
```

- [ ] **Step 4: 运行测试确认通过**

```
uv run pytest tests/test_models_entries.py -v
```
Expected: `1 passed`。

- [ ] **Step 5: 提交**

```bash
git add backend/app/models backend/alembic backend/tests/test_models_entries.py
git commit -m "feat(models): add entries and activities tables with constraints"
```

---

### Task 10: POST /entries（占位解析 + 幂等）

**Files:**
- Create: `backend/app/schemas/entry.py`
- Create: `backend/app/services/parser.py`
- Create: `backend/app/services/entries.py`
- Create: `backend/app/api/entries.py`
- Modify: `backend/app/api/router.py`
- Create: `backend/tests/test_entries_create.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_entries_create.py`：
```python
import uuid

from httpx import AsyncClient


async def _auth_headers(client: AsyncClient) -> dict[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    return {"Authorization": f"Bearer {resp.json()['access_token']}"}


async def test_create_entry_returns_parsed_entry(client: AsyncClient):
    headers = await _auth_headers(client)
    resp = await client.post(
        "/api/v1/entries",
        json={"text": "刚锻炼了30分钟，散步为主", "request_id": "r1"},
        headers=headers,
    )
    assert resp.status_code == 201
    body = resp.json()
    assert body["raw_text"] == "刚锻炼了30分钟，散步为主"
    assert body["status"] == "parsed"
    assert body["activities"] == []


async def test_create_entry_is_idempotent(client: AsyncClient):
    headers = await _auth_headers(client)
    payload = {"text": "跑步", "request_id": "same-id"}
    first = await client.post("/api/v1/entries", json=payload, headers=headers)
    second = await client.post("/api/v1/entries", json=payload, headers=headers)
    assert first.status_code == 201
    assert second.status_code == 200
    assert first.json()["id"] == second.json()["id"]


async def test_create_entry_rejects_empty_text(client: AsyncClient):
    headers = await _auth_headers(client)
    resp = await client.post(
        "/api/v1/entries", json={"text": "", "request_id": "r2"}, headers=headers
    )
    assert resp.status_code == 422


async def test_create_entry_requires_auth(client: AsyncClient):
    resp = await client.post("/api/v1/entries", json={"text": "x", "request_id": "r3"})
    assert resp.status_code == 401
```

- [ ] **Step 2: 运行测试确认失败**

```
cd backend
uv run pytest tests/test_entries_create.py -v
```
Expected: FAIL，`404 Not Found`。

- [ ] **Step 3: 写实现**

`backend/app/schemas/entry.py`：
```python
import uuid
from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field


class EntryCreate(BaseModel):
    text: str = Field(min_length=1, max_length=500)
    request_id: str = Field(min_length=1, max_length=64)


class ActivityOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    occurred_at: datetime
    time_precision: str
    time_of_day: str
    title: str
    behavior_kind: str
    behavior_key: str | None
    category: str
    tags: list[str]
    detail: str | None
    duration_minutes: int | None
    is_trivial: bool
    components: list
    outcomes: list[str]
    intensity: str
    mood_score: int | None
    mood_label: str | None
    valence: str | None
    source: str
    version: int


class EntryOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    raw_text: str
    input_at: datetime
    status: str
    activities: list[ActivityOut]
```

`backend/app/services/parser.py`：
```python
from datetime import datetime

from app.models.user import User

PROMPT_VERSION = "placeholder-v0"


async def parse_text(text: str, user: User, now: datetime) -> list[dict]:
    """M1 占位解析：不调用 LLM，返回空活动。M2 替换为真实解析，签名保持不变。"""
    return []
```

`backend/app/services/entries.py`：
```python
import uuid
from datetime import datetime, timezone

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.entry import Entry
from app.models.user import User
from app.services import parser


async def create_entry(
    session: AsyncSession, user: User, text: str, request_id: str, client_tz: str | None
) -> tuple[Entry, bool]:
    existing = await session.scalar(
        select(Entry).where(
            Entry.user_id == user.id,
            Entry.request_id == request_id,
            Entry.deleted_at.is_(None),
        )
    )
    if existing is not None:
        return existing, True

    now = datetime.now(timezone.utc)
    entry = Entry(
        user_id=user.id,
        raw_text=text,
        request_id=request_id,
        input_at=now,
        client_tz=client_tz,
        status="parsing",
        llm_model=None,
        prompt_version=parser.PROMPT_VERSION,
    )
    session.add(entry)
    await session.flush()

    parsed = await parser.parse_text(text, user, now)
    from app.models.activity import Activity

    activities = [
        Activity(
            entry_id=entry.id,
            user_id=user.id,
            occurred_at=item.get("occurred_at", now),
            time_precision=item.get("time_precision", "period"),
            time_of_day=item.get("time_of_day", "unknown"),
            title=item["title"],
            behavior_kind=item.get("behavior_kind", "did"),
            behavior_key=item.get("behavior_key"),
            category=item.get("category", "其他"),
            tags=item.get("tags", []),
            detail=item.get("detail"),
            duration_minutes=item.get("duration_minutes"),
            components=item.get("components", []),
            outcomes=item.get("outcomes", []),
            intensity=item.get("intensity", "unknown"),
            mood_score=item.get("mood_score"),
            mood_label=item.get("mood_label"),
            valence=item.get("valence"),
            source="ai",
            prompt_version=parser.PROMPT_VERSION,
        )
        for item in parsed
    ]
    session.add_all(activities)
    entry.status = "parsed"
    entry.parsed_at = now
    await session.commit()
    await session.refresh(entry, ["activities"])
    return entry, False


async def get_entry(session: AsyncSession, user: User, entry_id: uuid.UUID) -> Entry | None:
    return await session.scalar(
        select(Entry).where(
            Entry.id == entry_id, Entry.user_id == user.id, Entry.deleted_at.is_(None)
        )
    )
```

`backend/app/api/entries.py`：
```python
from fastapi import APIRouter, Depends, Response, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user
from app.db import get_session
from app.models.user import User
from app.schemas.entry import EntryCreate, EntryOut
from app.services import entries as entry_service

router = APIRouter(prefix="/entries", tags=["entries"])


@router.post("", response_model=EntryOut, status_code=status.HTTP_201_CREATED)
async def create_entry(
    payload: EntryCreate,
    response: Response,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> EntryOut:
    entry, existed = await entry_service.create_entry(
        session, user, payload.text, payload.request_id, client_tz=None
    )
    if existed:
        response.status_code = status.HTTP_200_OK
    return EntryOut.model_validate(entry)
```

`backend/app/api/router.py`：
```python
from fastapi import APIRouter

from app.api import auth, entries, me

api_router = APIRouter()
api_router.include_router(auth.router)
api_router.include_router(me.router)
api_router.include_router(entries.router)
```

- [ ] **Step 4: 运行测试确认通过**

```
uv run pytest tests/test_entries_create.py -v
```
Expected: `4 passed`。

- [ ] **Step 5: 提交**

```bash
git add backend/app/schemas/entry.py backend/app/services/parser.py backend/app/services/entries.py backend/app/api backend/tests/test_entries_create.py
git commit -m "feat(entries): add create endpoint with placeholder parser and idempotency"
```

---

### Task 11: 查询条目（按日期 / 详情 / 跨用户隔离）

**Files:**
- Create: `backend/app/services/daytime.py`
- Modify: `backend/app/services/entries.py`
- Modify: `backend/app/api/entries.py`
- Create: `backend/tests/test_entries_query.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_entries_query.py`：
```python
import uuid
from datetime import datetime, timezone
from zoneinfo import ZoneInfo

from httpx import AsyncClient
from sqlalchemy import select

from app.db import SessionLocal
from app.models.entry import Entry
from app.models.user import User


async def _register(client: AsyncClient) -> tuple[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    body = resp.json()
    return body["access_token"], body["user"]["email"]


async def _seed_entry(email: str, when: datetime) -> str:
    async with SessionLocal() as session:
        user = await session.scalar(select(User).where(User.email == email))
        entry = Entry(
            user_id=user.id,
            raw_text="测试记录",
            request_id=uuid.uuid4().hex,
            input_at=when,
            status="parsed",
        )
        session.add(entry)
        await session.commit()
        await session.refresh(entry)
        return str(entry.id)


async def test_list_entries_by_date(client: AsyncClient):
    token, email = await _register(client)
    headers = {"Authorization": f"Bearer {token}"}
    await client.post("/api/v1/entries", json={"text": "今天的记录", "request_id": "a"}, headers=headers)

    shanghai_today = datetime.now(ZoneInfo("Asia/Shanghai")).date().isoformat()
    resp = await client.get(f"/api/v1/entries?date={shanghai_today}", headers=headers)
    assert resp.status_code == 200
    assert len(resp.json()["items"]) >= 1


async def test_cannot_read_other_users_entry(client: AsyncClient):
    token_a, email_a = await _register(client)
    token_b, _ = await _register(client)
    entry_id = await _seed_entry(email_a, datetime.now(timezone.utc))

    resp = await client.get(
        f"/api/v1/entries/{entry_id}", headers={"Authorization": f"Bearer {token_b}"}
    )
    assert resp.status_code == 404


async def test_missing_entry_returns_404(client: AsyncClient):
    token, _ = await _register(client)
    resp = await client.get(
        f"/api/v1/entries/{uuid.uuid4()}", headers={"Authorization": f"Bearer {token}"}
    )
    assert resp.status_code == 404
```

- [ ] **Step 2: 运行测试确认失败**

```
cd backend
uv run pytest tests/test_entries_query.py -v
```
Expected: FAIL，`404 Not Found`。

- [ ] **Step 3: 写实现**

`backend/app/services/daytime.py`：
```python
from datetime import date, datetime, time, timezone
from zoneinfo import ZoneInfo


def day_bounds_utc(day: date, tz_name: str) -> tuple[datetime, datetime]:
    tz = ZoneInfo(tz_name)
    start = datetime.combine(day, time.min, tzinfo=tz)
    end = datetime.combine(day, time(23, 59, 59, 999999), tzinfo=tz)
    return start.astimezone(timezone.utc), end.astimezone(timezone.utc)
```

`backend/app/services/entries.py` 追加：
```python
from datetime import date

from sqlalchemy import select

from app.services.daytime import day_bounds_utc


async def list_entries_for_day(
    session: AsyncSession, user: User, day: date, limit: int = 20, cursor: datetime | None = None
) -> list[Entry]:
    start, end = day_bounds_utc(day, user.timezone)
    stmt = (
        select(Entry)
        .where(
            Entry.user_id == user.id,
            Entry.deleted_at.is_(None),
            Entry.input_at >= start,
            Entry.input_at <= end,
        )
        .order_by(Entry.input_at.desc())
        .limit(limit)
    )
    if cursor is not None:
        stmt = stmt.where(Entry.input_at < cursor)
    result = await session.scalars(stmt)
    return list(result)
```

`backend/app/api/entries.py` 追加：
```python
from datetime import date

from app.schemas.entry import EntryListOut

@router.get("", response_model=EntryListOut)
async def list_entries(
    day: date = Query(alias="date"),
    limit: int = Query(default=20, ge=1, le=100),
    cursor: datetime | None = Query(default=None),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> EntryListOut:
    items = await entry_service.list_entries_for_day(session, user, day, limit, cursor)
    return EntryListOut(items=[EntryOut.model_validate(item) for item in items])


@router.get("/{entry_id}", response_model=EntryOut)
async def get_entry(
    entry_id: uuid.UUID,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> EntryOut:
    entry = await entry_service.get_entry(session, user, entry_id)
    if entry is None:
        raise api_error(404, "NOT_FOUND", "记录不存在")
    return EntryOut.model_validate(entry)
```
文件头补：
```python
import uuid
from datetime import date, datetime

from fastapi import Query
```

`backend/app/schemas/entry.py` 追加：
```python
class EntryListOut(BaseModel):
    items: list[EntryOut]
    next_cursor: datetime | None = None
```

- [ ] **Step 4: 运行测试确认通过**

```
uv run pytest tests/test_entries_query.py -v
```
Expected: `3 passed`。

- [ ] **Step 5: 提交**

```bash
git add backend/app/services backend/app/api/entries.py backend/app/schemas/entry.py backend/tests/test_entries_query.py
git commit -m "feat(entries): add date listing, detail lookup and cross-user isolation"
```

---

### Task 12: 编辑 / 删除条目 + 活动 CRUD + If-Match 乐观锁

**Files:**
- Modify: `backend/app/schemas/entry.py`
- Create: `backend/app/schemas/activity.py`
- Modify: `backend/app/services/entries.py`
- Create: `backend/app/services/activities.py`
- Modify: `backend/app/api/entries.py`
- Create: `backend/app/api/activities.py`
- Modify: `backend/app/api/router.py`
- Create: `backend/tests/test_activities.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_activities.py`：
```python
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
```

- [ ] **Step 2: 运行测试确认失败**

```
cd backend
uv run pytest tests/test_activities.py -v
```
Expected: FAIL，`404 Not Found`。

- [ ] **Step 3: 写实现**

`backend/app/schemas/entry.py` 追加：
```python
class EntryUpdate(BaseModel):
    raw_text: str = Field(min_length=1, max_length=500)
```

`backend/app/schemas/activity.py`：
```python
import uuid
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field, model_validator

Category = Literal["运动", "工作", "学习", "生活", "社交", "休息娱乐", "健康", "其他"]


class ActivityCreate(BaseModel):
    entry_id: uuid.UUID
    occurred_at: datetime
    title: str = Field(min_length=1, max_length=80)
    category: Category
    time_precision: Literal["minute", "hour", "period", "day"] = "period"
    time_of_day: Literal["exact", "morning", "afternoon", "evening", "night", "unknown"] = "unknown"
    behavior_kind: Literal["did", "did_not"] = "did"
    behavior_key: str | None = Field(default=None, max_length=20)
    tags: list[str] = Field(default_factory=list, max_length=5)
    detail: str | None = None
    duration_minutes: int | None = Field(default=None, ge=1, le=1440)
    components: list[dict] = Field(default_factory=list)
    outcomes: list[str] = Field(default_factory=list, max_length=3)
    intensity: Literal["low", "medium", "high", "unknown"] = "unknown"
    mood_score: int | None = Field(default=None, ge=-2, le=2)
    mood_label: str | None = None
    valence: Literal["positive", "neutral", "negative"] | None = None
    source: Literal["ai", "manual"] = "manual"

    @model_validator(mode="after")
    def _validate(self) -> "ActivityCreate":
        if self.behavior_kind == "did_not" and self.duration_minutes is not None:
            raise ValueError("did_not 活动不能有 duration_minutes")
        return self


class ActivityUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=1, max_length=80)
    category: Category | None = None
    occurred_at: datetime | None = None
    time_precision: Literal["minute", "hour", "period", "day"] | None = None
    time_of_day: Literal["exact", "morning", "afternoon", "evening", "night", "unknown"] | None = None
    duration_minutes: int | None = Field(default=None, ge=1, le=1440)
    tags: list[str] | None = Field(default=None, max_length=5)
    detail: str | None = None
    components: list[dict] | None = None
    outcomes: list[str] | None = Field(default=None, max_length=3)
    intensity: Literal["low", "medium", "high", "unknown"] | None = None
    mood_score: int | None = Field(default=None, ge=-2, le=2)
    mood_label: str | None = None
    valence: Literal["positive", "neutral", "negative"] | None = None
```

`backend/app/services/entries.py` 追加：
```python
async def update_entry_text(
    session: AsyncSession, user: User, entry: Entry, text: str
) -> Entry:
    from app.models.activity import Activity

    entry.raw_text = text
    await session.execute(
        Activity.__table__.delete().where(
            Activity.entry_id == entry.id, Activity.source == "ai"
        )
    )
    now = datetime.now(timezone.utc)
    parsed = await parser.parse_text(text, user, now)
    for item in parsed:
        session.add(
            Activity(
                entry_id=entry.id,
                user_id=user.id,
                occurred_at=item.get("occurred_at", now),
                time_precision=item.get("time_precision", "period"),
                time_of_day=item.get("time_of_day", "unknown"),
                title=item["title"],
                behavior_kind=item.get("behavior_kind", "did"),
                behavior_key=item.get("behavior_key"),
                category=item.get("category", "其他"),
                tags=item.get("tags", []),
                detail=item.get("detail"),
                duration_minutes=item.get("duration_minutes"),
                components=item.get("components", []),
                outcomes=item.get("outcomes", []),
                intensity=item.get("intensity", "unknown"),
                mood_score=item.get("mood_score"),
                mood_label=item.get("mood_label"),
                valence=item.get("valence"),
                source="ai",
            )
        )
    entry.status = "parsed"
    entry.parsed_at = now
    await session.commit()
    await session.refresh(entry, ["activities"])
    return entry


async def soft_delete_entry(session: AsyncSession, entry: Entry) -> None:
    from datetime import datetime, timezone as _tz

    entry.deleted_at = datetime.now(_tz.utc)
    await session.commit()
```

`backend/app/services/activities.py`：
```python
import uuid

from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.activity import Activity
from app.models.entry import Entry
from app.models.user import User


class VersionConflictError(Exception):
    def __init__(self, current: Activity):
        self.current = current


class InvalidActivityError(Exception):
    pass


async def create_activity(
    session: AsyncSession, user: User, entry_id: uuid.UUID, data: dict
) -> Activity | None:
    entry = await session.scalar(
        select(Entry).where(
            Entry.id == entry_id, Entry.user_id == user.id, Entry.deleted_at.is_(None)
        )
    )
    if entry is None:
        return None
    activity = Activity(entry_id=entry.id, user_id=user.id, **data)
    session.add(activity)
    await session.commit()
    await session.refresh(activity)
    return activity


async def update_activity(
    session: AsyncSession, user: User, activity_id: uuid.UUID, expected_version: int, data: dict
) -> Activity | None:
    activity = await session.scalar(
        select(Activity).where(
            Activity.id == activity_id,
            Activity.user_id == user.id,
            Activity.deleted_at.is_(None),
        )
    )
    if activity is None:
        return None
    if activity.behavior_kind == "did_not" and data.get("duration_minutes") is not None:
        raise InvalidActivityError
    result = await session.execute(
        update(Activity)
        .where(
            Activity.id == activity_id,
            Activity.user_id == user.id,
            Activity.version == expected_version,
        )
        .values(**data, version=Activity.version + 1)
    )
    if result.rowcount == 0:
        await session.rollback()
        current = await session.scalar(
            select(Activity).where(Activity.id == activity_id, Activity.user_id == user.id)
        )
        raise VersionConflictError(current)
    await session.commit()
    await session.refresh(activity)
    return activity


async def soft_delete_activity(session: AsyncSession, user: User, activity_id: uuid.UUID) -> bool:
    from datetime import datetime, timezone

    activity = await session.scalar(
        select(Activity).where(
            Activity.id == activity_id,
            Activity.user_id == user.id,
            Activity.deleted_at.is_(None),
        )
    )
    if activity is None:
        return False
    activity.deleted_at = datetime.now(timezone.utc)
    await session.commit()
    return True
```

`backend/app/api/entries.py` 追加（先把顶部 `from app.schemas.entry import EntryCreate, EntryOut` 改成 `from app.schemas.entry import EntryCreate, EntryOut, EntryUpdate`）：
```python
@router.patch("/{entry_id}", response_model=EntryOut)
async def update_entry(
    entry_id: uuid.UUID,
    payload: EntryUpdate,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> EntryOut:
    entry = await entry_service.get_entry(session, user, entry_id)
    if entry is None:
        raise api_error(404, "NOT_FOUND", "记录不存在")
    entry = await entry_service.update_entry_text(session, user, entry, payload.raw_text)
    return EntryOut.model_validate(entry)


@router.delete("/{entry_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_entry(
    entry_id: uuid.UUID,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> Response:
    entry = await entry_service.get_entry(session, user, entry_id)
    if entry is None:
        raise api_error(404, "NOT_FOUND", "记录不存在")
    await entry_service.soft_delete_entry(session, entry)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
```

`backend/app/api/activities.py`：
```python
import uuid

from fastapi import APIRouter, Depends, Header, Response, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user
from app.db import get_session
from app.models.user import User
from app.schemas.activity import ActivityCreate, ActivityUpdate
from app.schemas.entry import ActivityOut
from app.services import activities as activity_service

router = APIRouter(prefix="/activities", tags=["activities"])


@router.post("", response_model=ActivityOut, status_code=status.HTTP_201_CREATED)
async def create_activity(
    payload: ActivityCreate,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> ActivityOut:
    data = payload.model_dump(exclude={"entry_id"})
    activity = await activity_service.create_activity(session, user, payload.entry_id, data)
    if activity is None:
        raise api_error(404, "NOT_FOUND", "记录不存在")
    return ActivityOut.model_validate(activity)


@router.patch("/{activity_id}", response_model=ActivityOut)
async def update_activity(
    activity_id: uuid.UUID,
    payload: ActivityUpdate,
    if_match: str | None = Header(default=None),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> ActivityOut:
    if if_match is None:
        raise api_error(428, "IF_MATCH_REQUIRED", "需要 If-Match 版本号")
    try:
        expected = int(if_match)
    except ValueError:
        raise api_error(400, "VALIDATION_ERROR", "If-Match 必须是整数版本号") from None
    try:
        activity = await activity_service.update_activity(
            session, user, activity_id, expected, payload.model_dump(exclude_unset=True)
        )
    except activity_service.VersionConflictError as exc:
        raise api_error(
            409, "VERSION_CONFLICT", f"版本已更新，当前版本 {exc.current.version}"
        ) from None
    except activity_service.InvalidActivityError:
        raise api_error(422, "VALIDATION_ERROR", "did_not 活动不能有时长") from None
    if activity is None:
        raise api_error(404, "NOT_FOUND", "活动不存在")
    return ActivityOut.model_validate(activity)


@router.delete("/{activity_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_activity(
    activity_id: uuid.UUID,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> Response:
    ok = await activity_service.soft_delete_activity(session, user, activity_id)
    if not ok:
        raise api_error(404, "NOT_FOUND", "活动不存在")
    return Response(status_code=status.HTTP_204_NO_CONTENT)
```

`backend/app/api/router.py`：
```python
from fastapi import APIRouter

from app.api import activities, auth, entries, me

api_router = APIRouter()
api_router.include_router(auth.router)
api_router.include_router(me.router)
api_router.include_router(entries.router)
api_router.include_router(activities.router)
```

注意 `Activity` 表需要 `user_id` 与 `entry_id` 的组合一致性由应用层保证；M1 先依赖 `entry_id` 归属校验（`create_activity` 已校验 entry 属于当前用户）。

- [ ] **Step 4: 运行测试确认通过**

```
uv run pytest tests/test_activities.py -v
```
Expected: `5 passed`。

- [ ] **Step 5: 提交**

```bash
git add backend/app/schemas backend/app/services backend/app/api backend/tests/test_activities.py
git commit -m "feat(activities): add manual CRUD, entry edit/delete and optimistic locking"
```

---

### Task 13: 冒烟脚本 + README + 一键启动说明

**Files:**
- Create: `backend/scripts/smoke.py`
- Create: `backend/README.md`
- Create: `backend/.env.example`

- [ ] **Step 1: 写冒烟脚本**

`backend/scripts/smoke.py`：
```python
"""对运行中的 API 做端到端冒烟：注册 → 登录 → 建条目 → 查条目 → 删条目。"""
import os
import uuid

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

        assert client.delete(f"/api/v1/entries/{entry_id}", headers=headers).status_code == 204
    print("smoke ok")


if __name__ == "__main__":
    main()
```

- [ ] **Step 2: 写 README 与环境样例**

`backend/.env.example`：
```
DATABASE_URL=postgresql+asyncpg://postgres:postgres@localhost:5434/record
JWT_SECRET=change-me-to-a-long-random-string
ACCESS_TTL_MINUTES=15
REFRESH_TTL_DAYS=30
ALLOW_REGISTRATION=true
LOG_LEVEL=INFO
```

`backend/README.md`：
```markdown
# record_myself API（M1 骨架）

## 本地启动

1. 启动数据库：
   ```bash
   cd deploy
   docker compose up -d db
   ```
2. 配置环境：
   ```bash
   cd backend
   cp .env.example .env
   ```
   （Windows PowerShell：`Copy-Item .env.example .env`）
3. 安装依赖并迁移：
   ```bash
   uv sync
   uv run alembic upgrade head
   ```
4. 启动 API：
   ```bash
   uv run uvicorn app.main:app --reload --port 8000
   ```

## 测试

```bash
cd backend
uv run pytest -q
```

## 冒烟

```bash
cd backend
uv run python scripts/smoke.py
```

## 当前范围（M1）

- 注册 / 登录 / 刷新 / 登出 / 当前用户
- 条目创建（占位解析，返回空活动）、按日期查询、详情、编辑、删除
- 活动手动增删改（If-Match 乐观锁）
- 不含：真实 AI 解析、统计、总结、邮箱验证、密码重置
```

- [ ] **Step 3: 运行冒烟脚本**

终端 1（保持运行）：
```
cd backend
uv run uvicorn app.main:app --port 8000
```
终端 2：
```
cd backend
uv run python scripts/smoke.py
```
Expected: 输出 `smoke ok`；然后在终端 1 按 `Ctrl+C` 停止服务。

- [ ] **Step 4: 全量测试**

```
uv run pytest -q
```
Expected: 全部通过（约 20+ 用例）。

- [ ] **Step 5: 提交**

```bash
git add backend/scripts backend/README.md backend/.env.example
git commit -m "docs(api): add smoke script, readme and env example"
```

---

## 验收清单（M1 后端）

- [ ] `uv run pytest -q` 全绿
- [ ] `/healthz` 返回 `{"status":"ok"}`，`/readyz` 在 DB 可用时返回 ready
- [ ] 注册 → 登录 → 建条目 → 按日期查询 → 详情 → 删除 全链路可用（冒烟脚本）
- [ ] 用户 A 读不到用户 B 的条目（404）
- [ ] 刷新令牌轮换后旧令牌立即失效；重放会作废整个设备族
- [ ] 活动更新必须带 `If-Match`，版本过期返回 409
- [ ] `did_not` 活动填写时长被拒绝（422）
