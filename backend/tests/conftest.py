import os
from pathlib import Path

import pytest
from alembic import command
from alembic.config import Config as AlembicConfig
from httpx import ASGITransport, AsyncClient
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


_db_url = os.environ.get(
    "TEST_DATABASE_URL", "postgresql+asyncpg://postgres:postgres@127.0.0.1:5434/record_test"
)
_db_name = _db_url.rsplit("/", 1)[-1].split("?", 1)[0]
if not _db_name.endswith("_test"):
    raise RuntimeError(f"拒绝在非测试库上运行测试：{_db_name}")
os.environ["DATABASE_URL"] = _db_url
os.environ["JWT_SECRET"] = "test-secret-key-0123456789abcdef"
os.environ.setdefault("RATE_LIMIT_ENABLED", "false")

SYNC_URL = os.environ["DATABASE_URL"].replace("+asyncpg", "+psycopg")


@pytest.fixture
async def client():
    from app.main import app

    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as c:
        yield c


class FakeLlm:
    """按顺序返回预设响应；元素为异常时抛出。

    strict=True 时，响应耗尽会抛 LlmError，避免"忘记配置"被误当成合法空解析。
    """

    def __init__(self, responses=None, *, strict: bool = False):
        self.responses = list(responses or [{"activities": []}])
        self.strict = strict
        self.calls: list[list[dict[str, str]]] = []

    async def complete_json(self, messages):
        self.calls.append(messages)
        if not self.responses:
            if self.strict:
                from app.services.llm import LlmError

                raise LlmError("FakeLlm 响应已耗尽")
            return {"activities": []}
        item = self.responses.pop(0)
        if isinstance(item, Exception):
            raise item
        return item


@pytest.fixture
def fake_llm():
    return FakeLlm()


@pytest.fixture(autouse=True)
def override_llm(fake_llm):
    from app.api.deps import get_llm
    from app.main import app as fastapi_app

    fastapi_app.dependency_overrides[get_llm] = lambda: fake_llm
    yield
    fastapi_app.dependency_overrides.pop(get_llm, None)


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
