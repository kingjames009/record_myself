# M2 AI 解析 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 M1 的占位解析器替换成真实 LLM 解析：一句话 → 结构化活动（含否定、主次形式、事后状态、强度、时间锚点），失败不丢数据、可重试，并提供评估脚本与客户端展示。

**Architecture:** `HttpJsonLlm` 负责 OpenAI 兼容调用；`prompt.py` 固定提示词与版本；`llm_schema.py` 用 Pydantic 校验模型输出；`parser.py` 负责"调用 → 校验 → 带错误重试一次"；`entries.py` 把解析移出事务（先落 `parsing`，再解析，成功 `parsed` / 失败 `failed`），保留旧活动直到新解析成功。测试用 `FakeLlm` 注入，不依赖网络。

**Tech Stack:** Python 3.13 / FastAPI / SQLAlchemy 2.0 async / httpx / Pydantic v2 / pytest；客户端 Flutter。

**前置条件：** M1 后端与 M1 客户端已合并到 master（62 backend tests / 31 flutter tests 全绿）。本机没有 `LLM_API_KEY`，因此自动化测试必须用 FakeLlm；真实评估脚本需要自备 key。

**目录约定：**
```
backend/app/services/{llm.py,prompt.py,parser.py,entries.py}
backend/app/schemas/llm.py
backend/tests/{test_llm.py,test_prompt.py,test_parser.py,test_entries_parse.py,test_reparse.py,fixtures/parse_cases.jsonl}
backend/scripts/eval_parser.py
client/lib/data/models.dart
client/lib/features/today/entry_card.dart
```

---

### Task 1: LLM 配置 + HTTP 客户端 + 依赖注入

**Files:**
- Modify: `backend/app/config.py`
- Modify: `backend/pyproject.toml`（httpx 移到运行时依赖）
- Create: `backend/app/services/llm.py`
- Modify: `backend/app/api/deps.py`
- Modify: `backend/tests/conftest.py`
- Create: `backend/tests/test_llm.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_llm.py`：
```python
import pytest

from app.services.llm import HttpJsonLlm, LlmError


async def test_missing_api_key_raises():
    llm = HttpJsonLlm(base_url="http://x", api_key="", model="m")
    with pytest.raises(LlmError):
        await llm.complete_json([{"role": "user", "content": "hi"}])
```

- [ ] **Step 2: 确认失败**

```
cd backend
uv run pytest tests/test_llm.py -v
```
Expected: FAIL（`app.services.llm` 不存在）。

- [ ] **Step 3: 写实现**

`backend/app/config.py` 的 `Settings` 追加：
```python
    llm_base_url: str = "https://api.deepseek.com"
    llm_api_key: str = ""
    llm_model: str = "deepseek-chat"
    llm_timeout_seconds: int = 20
```

`backend/pyproject.toml`：把 `httpx>=0.27.0` 从 `[dependency-groups] dev` 移到 `[project] dependencies`（运行时要用），dev 组保留 pytest 等。

`backend/app/services/llm.py`：
```python
import json
from typing import Protocol

import httpx


class LlmError(Exception):
    pass


class JsonLlm(Protocol):
    async def complete_json(self, messages: list[dict[str, str]]) -> dict:
        ...


class HttpJsonLlm:
    def __init__(self, *, base_url: str, api_key: str, model: str, timeout_seconds: float = 20.0):
        self.base_url = base_url.rstrip("/")
        self.api_key = api_key
        self.model = model
        self.timeout_seconds = timeout_seconds

    async def complete_json(self, messages: list[dict[str, str]]) -> dict:
        if not self.api_key:
            raise LlmError("LLM_API_KEY 未配置")
        try:
            async with httpx.AsyncClient(timeout=self.timeout_seconds) as client:
                response = await client.post(
                    f"{self.base_url}/chat/completions",
                    headers={"Authorization": f"Bearer {self.api_key}"},
                    json={
                        "model": self.model,
                        "messages": messages,
                        "temperature": 0,
                        "response_format": {"type": "json_object"},
                    },
                )
                response.raise_for_status()
                data = response.json()
        except httpx.HTTPError as error:
            raise LlmError(f"模型服务请求失败：{error}") from error
        except ValueError as error:
            raise LlmError(f"模型服务返回非 JSON：{error}") from error

        try:
            content = data["choices"][0]["message"]["content"]
            return json.loads(content)
        except (KeyError, IndexError, TypeError) as error:
            raise LlmError("模型响应结构不符合预期") from error
        except json.JSONDecodeError as error:
            raise LlmError(f"模型内容不是合法 JSON：{error}") from error
```

`backend/app/api/deps.py` 追加：
```python
from app.services.llm import HttpJsonLlm, JsonLlm


def get_llm() -> JsonLlm:
    settings = get_settings()
    return HttpJsonLlm(
        base_url=settings.llm_base_url,
        api_key=settings.llm_api_key,
        model=settings.llm_model,
        timeout_seconds=settings.llm_timeout_seconds,
    )
```

`backend/tests/conftest.py` 追加（在 `client` 夹具之前或之后均可）：
```python
class FakeLlm:
    """按顺序返回预设响应；元素为异常时抛出。"""

    def __init__(self, responses=None):
        self.responses = list(responses or [{"activities": []}])
        self.calls: list[list[dict[str, str]]] = []

    async def complete_json(self, messages):
        self.calls.append(messages)
        item = self.responses.pop(0) if self.responses else {"activities": []}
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
```
（`FakeLlm` 放在 conftest 顶层；`override_llm` 与 `fake_llm` 同文件。）

- [ ] **Step 4: 确认通过**

```
cd backend
uv run pytest tests/test_llm.py -v
uv run pytest -q
```
Expected: 1 passed；全量 63 passed（现有测试因默认 fake 返回空活动不受影响）。

- [ ] **Step 5: 提交**

```bash
git add backend/app/services/llm.py backend/app/api/deps.py backend/app/config.py backend/pyproject.toml backend/uv.lock backend/tests/conftest.py backend/tests/test_llm.py
git commit -m "feat(parse): add llm client and dependency injection"
```

---

### Task 2: 提示词（固定规则 + 版本）

**Files:**
- Create: `backend/app/services/prompt.py`
- Create: `backend/tests/test_prompt.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_prompt.py`：
```python
from datetime import datetime, timezone

from app.services import prompt


def test_prompt_version_is_stable():
    assert prompt.PROMPT_VERSION == "m2-v1"


def test_messages_include_core_rules_and_context():
    messages = prompt.build_messages(
        "今天早上起床没有玩手机",
        now=datetime(2026, 11, 16, 1, 30, tzinfo=timezone.utc),
        timezone_name="Asia/Shanghai",
    )
    assert messages[0]["role"] == "system"
    system = messages[0]["content"]
    for rule in ["did_not", "components", "outcomes", "明天", "不得编造"]:
        assert rule in system
    user = messages[1]["content"]
    assert "Asia/Shanghai" in user
    assert "今天早上起床没有玩手机" in user
    assert "2026-11-16T09:30:00+08:00" in user
```

- [ ] **Step 2: 确认失败**

```
cd backend
uv run pytest tests/test_prompt.py -v
```
Expected: FAIL（`app.services.prompt` 不存在）。

- [ ] **Step 3: 写实现**

`backend/app/services/prompt.py`：
```python
from datetime import datetime
from zoneinfo import ZoneInfo

PROMPT_VERSION = "m2-v1"

SYSTEM_PROMPT = """你是中文日常行为记录解析器。把用户的一句话解析成结构化活动 JSON，只输出 JSON，不要解释。

输出格式：
{"activities":[{"occurred_at":"ISO8601 带时区","time_precision":"minute|hour|period|day","time_of_day":"exact|morning|afternoon|evening|night|unknown","title":"≤40字","behavior_kind":"did|did_not","behavior_key":"≤20字的归一化行为对象","category":"运动|工作|学习|生活|社交|休息娱乐|健康|其他","tags":["≤12字"],"detail":"≤200字，只能来自原文","duration_minutes":30,"components":[{"label":"≤10字","role":"main|secondary|occasional"}],"outcomes":["≤10字"],"intensity":"low|medium|high|unknown","mood_score":-2到2,"mood_label":"≤20字","valence":"positive|neutral|negative"}]}

规则：
1. 默认只输出 1 条活动。"以…为主 / 偶尔 / 顺便 / 中间"是同一活动内部的主次形式，写进 components，禁止拆条（拆条会重复计时长）。
2. 只有满足以下条件才拆多条：不同分类的独立行为；did 与 did_not 混在一句；明确分段且各有自己的时长。
3. 否定词（没/没有/忍住/戒了/忘了）要先定位作用的行为，输出 behavior_kind="did_not"。"没玩手机"的 title 必须是"没玩手机"、behavior_key 是"玩手机"，禁止输出成"玩手机"的 did。
4. 时间：明确时间→minute；只有时段（早上/下午/晚上/夜里）→period 且 occurred_at 取时段中点（08:00/14:00/19:00/23:00）；只有日期→day 且取当天 12:00；完全没有时间词→取当前时间。occurred_at 必须带时区偏移。
5. "回来之后/感觉/整个人"是活动后的状态，写进 outcomes，不是新活动。
6. 计划语句（明天/打算/准备/周末要）不生成活动，返回空数组。
7. 不得编造：detail、duration_minutes、components、outcomes 只能来自原文；原文没给时长就填 null，不能把"5 公里"换算成时长。
8. 强度按主形式判断：散步/拉伸=low，慢跑/球类=medium，力量训练/高强度间歇=high，判断不了=unknown。
9. 情绪与倾向：忍住且满意=positive；该做没做/遗憾/自责=negative；只是陈述事实=neutral。
10. 同一行为的 did 与 did_not 必须使用同一个 behavior_key。
"""


def build_messages(text: str, *, now: datetime, timezone_name: str) -> list[dict[str, str]]:
    local_now = now.astimezone(ZoneInfo(timezone_name))
    context = f"用户时区：{timezone_name}\n当前时间：{local_now.isoformat()}\n用户输入：{text}"
    return [
        {"role": "system", "content": SYSTEM_PROMPT},
        {"role": "user", "content": context},
    ]
```

- [ ] **Step 4: 确认通过**

```
cd backend
uv run pytest tests/test_prompt.py -v
```
Expected: 2 passed。

- [ ] **Step 5: 提交**

```bash
git add backend/app/services/prompt.py backend/tests/test_prompt.py
git commit -m "feat(parse): add versioned parsing prompt with rules"
```

---

### Task 3: LLM 输出 schema（严格校验）

**Files:**
- Create: `backend/app/schemas/llm.py`
- Create: `backend/tests/test_llm_schema.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_llm_schema.py`：
```python
from datetime import datetime

import pytest
from pydantic import ValidationError

from app.schemas.llm import LlmResult


def _activity(**overrides):
    base = {
        "occurred_at": "2026-11-16T11:40:00+08:00",
        "title": "散步 30 分钟",
        "category": "运动",
        "behavior_kind": "did",
    }
    base.update(overrides)
    return base


def test_parses_minimal_activity():
    result = LlmResult.model_validate({"activities": [_activity()]})
    activity = result.activities[0]
    assert activity.title == "散步 30 分钟"
    assert activity.time_of_day == "unknown"
    assert activity.intensity == "unknown"
    assert activity.components == []


def test_did_not_cannot_have_duration():
    with pytest.raises(ValidationError):
        LlmResult.model_validate(
            {"activities": [_activity(behavior_kind="did_not", duration_minutes=30)]}
        )


def test_occurred_at_must_have_timezone():
    with pytest.raises(ValidationError):
        LlmResult.model_validate(
            {"activities": [_activity(occurred_at="2026-11-16T11:40:00")]}
        )


def test_tag_and_component_limits_enforced():
    with pytest.raises(ValidationError):
        LlmResult.model_validate(
            {"activities": [_activity(tags=["这" * 13])]}
        )
    with pytest.raises(ValidationError):
        LlmResult.model_validate(
            {"activities": [_activity(components=[{"label": "散步", "role": "bogus"}])]}
        )


def test_empty_activities_allowed():
    assert LlmResult.model_validate({"activities": []}).activities == []
    assert LlmResult.model_validate({}).activities == []
```

- [ ] **Step 2: 确认失败**

```
cd backend
uv run pytest tests/test_llm_schema.py -v
```
Expected: FAIL（模块不存在）。

- [ ] **Step 3: 写实现**

`backend/app/schemas/llm.py`：
```python
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field, field_validator, model_validator

Category = Literal["运动", "工作", "学习", "生活", "社交", "休息娱乐", "健康", "其他"]


class LlmComponent(BaseModel):
    label: str = Field(min_length=1, max_length=10)
    role: Literal["main", "secondary", "occasional"] = "main"


class LlmActivity(BaseModel):
    occurred_at: datetime
    time_precision: Literal["minute", "hour", "period", "day"] = "period"
    time_of_day: Literal["exact", "morning", "afternoon", "evening", "night", "unknown"] = "unknown"
    title: str = Field(min_length=1, max_length=40)
    behavior_kind: Literal["did", "did_not"] = "did"
    behavior_key: str | None = Field(default=None, max_length=20)
    category: Category
    tags: list[str] = Field(default_factory=list, max_length=5)
    detail: str | None = Field(default=None, max_length=200)
    duration_minutes: int | None = Field(default=None, ge=1, le=1440)
    components: list[LlmComponent] = Field(default_factory=list, max_length=5)
    outcomes: list[str] = Field(default_factory=list, max_length=3)
    intensity: Literal["low", "medium", "high", "unknown"] = "unknown"
    mood_score: int | None = Field(default=None, ge=-2, le=2)
    mood_label: str | None = Field(default=None, max_length=20)
    valence: Literal["positive", "neutral", "negative"] | None = None

    @field_validator("occurred_at")
    @classmethod
    def _require_tz(cls, value: datetime) -> datetime:
        if value.tzinfo is None:
            raise ValueError("occurred_at 必须带时区偏移")
        return value

    @field_validator("tags")
    @classmethod
    def _tag_length(cls, values: list[str]) -> list[str]:
        for value in values:
            if len(value) > 12:
                raise ValueError("单个标签不能超过 12 字")
        return values

    @field_validator("outcomes")
    @classmethod
    def _outcome_length(cls, values: list[str]) -> list[str]:
        for value in values:
            if len(value) > 10:
                raise ValueError("单个状态词不能超过 10 字")
        return values

    @model_validator(mode="after")
    def _not_done_has_no_duration(self) -> "LlmActivity":
        if self.behavior_kind == "did_not" and self.duration_minutes is not None:
            raise ValueError("did_not 活动不能有时长")
        return self


class LlmResult(BaseModel):
    activities: list[LlmActivity] = Field(default_factory=list, max_length=5)
```

- [ ] **Step 4: 确认通过**

```
cd backend
uv run pytest tests/test_llm_schema.py -v
```
Expected: 5 passed。

- [ ] **Step 5: 提交**

```bash
git add backend/app/schemas/llm.py backend/tests/test_llm_schema.py
git commit -m "feat(parse): add strict schema for llm output"
```

---

### Task 4: 解析器（调用 → 校验 → 带错误重试一次）

**Files:**
- Modify: `backend/app/services/parser.py`
- Create: `backend/tests/test_parser.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_parser.py`：
```python
import json

import pytest

from app.services import parser
from app.services.llm import LlmError


class FakeLlm:
    def __init__(self, responses):
        self.responses = list(responses)
        self.calls = 0

    async def complete_json(self, messages):
        self.calls += 1
        item = self.responses.pop(0)
        if isinstance(item, Exception):
            raise item
        return item


def _activity(title="散步", kind="did", **extra):
    payload = {
        "occurred_at": "2026-11-16T11:40:00+08:00",
        "title": title,
        "category": "运动",
        "behavior_kind": kind,
        **extra,
    }
    return payload


async def test_parses_valid_response():
    llm = FakeLlm([{"activities": [_activity()]}])
    result = await parser.parse_text(llm, "刚散步了", user=type("U", (), {"timezone": "Asia/Shanghai"})(), now=__import__("datetime").datetime.now(__import__("datetime").timezone.utc))
    assert result[0]["title"] == "散步"
    assert result[0]["behavior_kind"] == "did"
    assert llm.calls == 1


async def test_retries_once_with_validation_errors():
    bad = {"activities": [{"title": "缺时间", "category": "运动"}]}
    llm = FakeLlm([bad, {"activities": [_activity()]}])
    result = await parser.parse_text(
        llm, "刚散步了", user=type("U", (), {"timezone": "Asia/Shanghai"})(),
        now=__import__("datetime").datetime.now(__import__("datetime").timezone.utc),
    )
    assert result[0]["title"] == "散步"
    assert llm.calls == 2


async def test_raises_parse_error_after_second_failure():
    llm = FakeLlm([{"activities": [{"title": "x", "category": "运动"}]}] * 2)
    with pytest.raises(parser.ParseError):
        await parser.parse_text(
            llm, "x", user=type("U", (), {"timezone": "Asia/Shanghai"})(),
            now=__import__("datetime").datetime.now(__import__("datetime").timezone.utc),
        )


async def test_llm_error_becomes_parse_error():
    llm = FakeLlm([LlmError("boom"), LlmError("boom")])
    with pytest.raises(parser.ParseError):
        await parser.parse_text(
            llm, "x", user=type("U", (), {"timezone": "Asia/Shanghai"})(),
            now=__import__("datetime").datetime.now(__import__("datetime").timezone.utc),
        )
```

- [ ] **Step 2: 确认失败**

```
cd backend
uv run pytest tests/test_parser.py -v
```
Expected: FAIL（ParseError 不存在）。

- [ ] **Step 3: 写实现**

`backend/app/services/parser.py` 整体替换：
```python
import json
from datetime import datetime

from pydantic import ValidationError

from app.models.user import User
from app.schemas.llm import LlmResult
from app.services import prompt
from app.services.llm import JsonLlm, LlmError

PROMPT_VERSION = prompt.PROMPT_VERSION


class ParseError(Exception):
    pass


async def parse_text(llm: JsonLlm, text: str, user: User, now: datetime) -> list[dict]:
    messages = prompt.build_messages(text, now=now, timezone_name=user.timezone)
    last_errors = ""

    for attempt in range(2):
        try:
            raw = await llm.complete_json(messages)
        except LlmError as error:
            raise ParseError(str(error)) from error

        try:
            result = LlmResult.model_validate(raw)
            return [activity.model_dump() for activity in result.activities]
        except ValidationError as error:
            last_errors = json.dumps(error.errors(include_url=False, include_input=False), ensure_ascii=False)
            if attempt == 0:
                messages = messages + [
                    {"role": "assistant", "content": json.dumps(raw, ensure_ascii=False)},
                    {"role": "user", "content": f"输出不符合约定 schema：{last_errors}。请修正后只输出 JSON。"},
                ]

    raise ParseError(f"模型输出两次都不符合约定：{last_errors}")
```

- [ ] **Step 4: 确认通过**

```
cd backend
uv run pytest tests/test_parser.py -v
```
Expected: 4 passed。

- [ ] **Step 5: 提交**

```bash
git add backend/app/services/parser.py backend/tests/test_parser.py
git commit -m "feat(parse): parse and validate llm output with one retry"
```

---

### Task 5: 条目流程重构（解析移出事务、失败落库）

**Files:**
- Modify: `backend/app/services/entries.py`
- Modify: `backend/app/api/entries.py`
- Modify: `backend/tests/conftest.py`（`FakeLlm` 已存在）
- Create: `backend/tests/test_entries_parse.py`
- Modify: `backend/tests/test_entries_create.py`（断言 status 仍为 parsed 的用例保持）

- [ ] **Step 1: 写失败测试**

`backend/tests/test_entries_parse.py`：
```python
import uuid

from httpx import AsyncClient


async def _headers(client: AsyncClient) -> dict[str, str]:
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    return {"Authorization": f"Bearer {resp.json()['access_token']}"}


async def test_creates_activity_from_llm(client: AsyncClient, fake_llm):
    fake_llm.responses = [
        {
            "activities": [
                {
                    "occurred_at": "2026-11-16T11:40:00+08:00",
                    "time_precision": "minute",
                    "time_of_day": "exact",
                    "title": "散步 30 分钟",
                    "behavior_kind": "did",
                    "behavior_key": "散步",
                    "category": "运动",
                    "duration_minutes": 30,
                    "components": [{"label": "散步", "role": "main"}],
                    "outcomes": ["神清气爽"],
                    "intensity": "low",
                    "mood_score": 2,
                    "valence": "positive",
                }
            ]
        }
    ]
    headers = await _headers(client)
    resp = await client.post(
        "/api/v1/entries",
        json={"text": "刚锻炼了30分钟，散步为主", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    assert resp.status_code == 201
    body = resp.json()
    assert body["status"] == "parsed"
    assert len(body["activities"]) == 1
    assert body["activities"][0]["components"][0]["label"] == "散步"
    assert body["activities"][0]["outcomes"] == ["神清气爽"]


async def test_llm_failure_keeps_entry_as_failed(client: AsyncClient, fake_llm):
    from app.services.llm import LlmError

    fake_llm.responses = [LlmError("timeout")]
    headers = await _headers(client)
    resp = await client.post(
        "/api/v1/entries",
        json={"text": "刚跑步了", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    assert resp.status_code == 201
    body = resp.json()
    assert body["status"] == "failed"
    assert body["activities"] == []
    assert body["raw_text"] == "刚跑步了"


async def test_prompt_version_recorded(client: AsyncClient, fake_llm):
    from sqlalchemy import select

    from app.db import SessionLocal
    from app.models.entry import Entry
    from app.services import prompt

    headers = await _headers(client)
    resp = await client.post(
        "/api/v1/entries",
        json={"text": "刚跑步了", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    entry_id = uuid.UUID(resp.json()["id"])

    async with SessionLocal() as session:
        entry = await session.scalar(select(Entry).where(Entry.id == entry_id))
        assert entry.prompt_version == prompt.PROMPT_VERSION
```

- [ ] **Step 2: 确认失败**

```
cd backend
uv run pytest tests/test_entries_parse.py -v
```
Expected: FAIL（当前解析返回空、状态 parsed；失败用例 body 无 `status=failed`）。

- [ ] **Step 3: 改实现**

`backend/app/services/entries.py` 顶部 import 增加：
```python
from app.services.llm import JsonLlm
from app.services.parser import ParseError
```
`create_entry` 改为：
```python
async def create_entry(
    session: AsyncSession,
    user: User,
    text: str,
    request_id: str,
    client_tz: str | None,
    llm: JsonLlm,
) -> tuple[Entry, bool]:
    now = datetime.now(timezone.utc)
    user_id = user.id
    entry = Entry(
        user_id=user_id,
        raw_text=text,
        request_id=request_id,
        input_at=now,
        client_tz=client_tz,
        status="parsing",
        llm_model=None,
        prompt_version=None,
    )
    session.add(entry)
    try:
        await session.commit()
    except IntegrityError:
        await session.rollback()
        existing = await session.scalar(
            select(Entry).where(
                Entry.user_id == user_id,
                Entry.request_id == request_id,
                Entry.deleted_at.is_(None),
            )
        )
        if existing is None:
            raise
        return existing, True

    await session.refresh(entry)

    status = "parsed"
    error_message: str | None = None
    parsed: list[dict] = []
    try:
        parsed = await parser.parse_text(llm, text, user, now)
    except ParseError as error:
        status = "failed"
        error_message = str(error)[:200]

    activities = [
        Activity(...同 M1 的字段映射..., prompt_version=parser.PROMPT_VERSION)
        for item in parsed
    ]
    session.add_all(activities)
    entry.status = status
    entry.error_message = error_message
    entry.prompt_version = parser.PROMPT_VERSION
    entry.parsed_at = now if status == "parsed" else None
    await session.commit()
    await session.refresh(entry, ["activities"])
    return entry, False
```
（Activity 构造沿用文件里现有映射，保留 `source="ai"`。）

`backend/app/api/entries.py` 的 create 路由：
```python
from app.api.deps import get_llm
from app.services.llm import JsonLlm
...
async def create_entry(
    payload: EntryCreate,
    response: Response,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
    llm: JsonLlm = Depends(get_llm),
) -> EntryOut:
    entry, existed = await entry_service.create_entry(
        session, user, payload.text, payload.request_id, client_tz=None, llm=llm
    )
```

同一次提交里也要更新 PATCH 路由，避免编译失败：
```python
@router.patch("/{entry_id}", response_model=EntryOut)
async def update_entry(
    entry_id: uuid.UUID,
    payload: EntryUpdate,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
    llm: JsonLlm = Depends(get_llm),
) -> EntryOut:
    entry = await entry_service.get_entry(session, user, entry_id)
    if entry is None:
        raise api_error(404, "NOT_FOUND", "记录不存在")
    entry = await entry_service.update_entry_text(session, user, entry, payload.raw_text, llm)
    return EntryOut.from_entry(entry)
```

`update_entry_text` 也改为接收 `llm` 并复用"先解析成功再替换"的模式：解析失败时保留旧 AI 活动、把 entry 置 failed 并记录错误，返回 entry。

- [ ] **Step 4: 确认通过**

```
cd backend
uv run pytest tests/test_entries_parse.py -v
uv run pytest -q
```
Expected: 3 passed；全量 66 passed。

- [ ] **Step 5: 提交**

```bash
git add backend/app/services/entries.py backend/app/api/entries.py backend/tests/test_entries_parse.py
git commit -m "feat(parse): parse outside transaction and persist failures"
```

---

### Task 6: 重新解析端点 + PATCH 重解析（保留手动活动）

**Files:**
- Modify: `backend/app/services/entries.py`
- Modify: `backend/app/api/entries.py`
- Modify: `backend/tests/test_activities.py`（PATCH 入口需要 fake llm，原有行为不变）
- Create: `backend/tests/test_reparse.py`

- [ ] **Step 1: 写失败测试**

`backend/tests/test_reparse.py`：
```python
import uuid

from httpx import AsyncClient


async def _setup(client: AsyncClient, fake_llm):
    resp = await client.post(
        "/api/v1/auth/register",
        json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "secret123"},
    )
    headers = {"Authorization": f"Bearer {resp.json()['access_token']}"}
    return headers


async def test_reparse_replaces_ai_activities_keeps_manual(client: AsyncClient, fake_llm):
    headers = await _setup(client, fake_llm)
    fake_llm.responses = [{"activities": [
        {
            "occurred_at": "2026-11-16T11:40:00+08:00",
            "title": "第一次解析",
            "category": "其他",
        }
    ]}]
    created = await client.post(
        "/api/v1/entries",
        json={"text": "原始输入", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    entry_id = created.json()["id"]

    manual = await client.post(
        "/api/v1/activities",
        json={
            "entry_id": entry_id,
            "occurred_at": "2026-11-16T12:00:00+08:00",
            "title": "手动补充",
            "category": "其他",
        },
        headers=headers,
    )
    assert manual.status_code == 201

    fake_llm.responses = [{"activities": [
        {
            "occurred_at": "2026-11-16T11:40:00+08:00",
            "title": "第二次解析",
            "category": "其他",
        }
    ]}]
    resp = await client.post(f"/api/v1/entries/{entry_id}/reparse", headers=headers)
    assert resp.status_code == 200
    titles = [item["title"] for item in resp.json()["activities"]]
    assert "第二次解析" in titles
    assert "手动补充" in titles
    assert "第一次解析" not in titles


async def test_reparse_failure_keeps_entry_and_old_activities(client: AsyncClient, fake_llm):
    from app.services.llm import LlmError

    headers = await _setup(client, fake_llm)
    fake_llm.responses = [{"activities": [
        {
            "occurred_at": "2026-11-16T11:40:00+08:00",
            "title": "原活动",
            "category": "其他",
        }
    ]}]
    created = await client.post(
        "/api/v1/entries",
        json={"text": "原始输入", "request_id": uuid.uuid4().hex},
        headers=headers,
    )
    entry_id = created.json()["id"]

    fake_llm.responses = [LlmError("boom")]
    resp = await client.post(f"/api/v1/entries/{entry_id}/reparse", headers=headers)
    assert resp.status_code == 200
    assert resp.json()["status"] == "failed"
    assert [item["title"] for item in resp.json()["activities"]] == ["原活动"]
```

- [ ] **Step 2: 确认失败**

```
cd backend
uv run pytest tests/test_reparse.py -v
```
Expected: FAIL（路由 404）。

- [ ] **Step 3: 写实现**

`backend/app/services/entries.py` 追加：
```python
async def reparse_entry(
    session: AsyncSession, user: User, entry: Entry, llm: JsonLlm
) -> Entry:
    now = datetime.now(timezone.utc)
    try:
        parsed = await parser.parse_text(llm, entry.raw_text, user, now)
        status = "parsed"
        error_message = None
    except ParseError as error:
        parsed = []
        status = "failed"
        error_message = str(error)[:200]

    if status == "parsed":
        await session.execute(
            Activity.__table__.delete().where(
                Activity.entry_id == entry.id, Activity.source == "ai"
            )
        )
        session.add_all([
            Activity(...同 create 的映射..., prompt_version=parser.PROMPT_VERSION)
            for item in parsed
        ])

    entry.status = status
    entry.error_message = error_message
    entry.prompt_version = parser.PROMPT_VERSION
    entry.parsed_at = now if status == "parsed" else None
    await session.commit()
    await session.refresh(entry, ["activities"])
    return entry
```
（`Activity` 字段映射抽成文件内的 `_to_activity(entry, user, item)` 私有函数，create/update/reparse 共用，避免三处重复。）

`backend/app/api/entries.py` 追加：
```python
@router.post("/{entry_id}/reparse", response_model=EntryOut)
async def reparse_entry(
    entry_id: uuid.UUID,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
    llm: JsonLlm = Depends(get_llm),
) -> EntryOut:
    entry = await entry_service.get_entry(session, user, entry_id)
    if entry is None:
        raise api_error(404, "NOT_FOUND", "记录不存在")
    entry = await entry_service.reparse_entry(session, user, entry, llm)
    return EntryOut.from_entry(entry)
```

`update_entry`（PATCH）改为接收 `llm` 并调用 `reparse_entry`（先更新 raw_text 再解析）。`update_entry_text` 改为内部调用 `reparse_entry`，保留旧逻辑兼容。

- [ ] **Step 4: 确认通过**

```
cd backend
uv run pytest tests/test_reparse.py -v
uv run pytest -q
```
Expected: 2 passed；全量 68 passed。

- [ ] **Step 5: 提交**

```bash
git add backend/app/services/entries.py backend/app/api/entries.py backend/tests/test_reparse.py backend/tests/test_activities.py
git commit -m "feat(parse): add reparse endpoint preserving manual activities"
```

---

### Task 7: 评估脚本 + 否定/主次测试集

**Files:**
- Create: `backend/tests/fixtures/parse_cases.jsonl`
- Create: `backend/scripts/eval_parser.py`
- Create: `backend/tests/test_fixtures.py`

- [ ] **Step 1: 写测试集**

`backend/tests/fixtures/parse_cases.jsonl`（每行一个 JSON，覆盖否定/主次/计划/时间/琐事；共 50 行，下面给出完整 50 条）：
```
{"text":"今天早上起床没有玩手机","expect_kind":"did_not","expect_keyword":"没玩手机"}
{"text":"没去健身","expect_kind":"did_not","expect_keyword":"健身"}
{"text":"忍住没点外卖","expect_kind":"did_not","expect_keyword":"外卖"}
{"text":"没熬夜，十一点就睡了","expect_kind":"did_not","expect_keyword":"熬夜"}
{"text":"戒了烟第三天","expect_kind":"did_not","expect_keyword":"抽烟"}
{"text":"今天没出门，在家待了一天","expect_kind":"did_not","expect_keyword":"出门"}
{"text":"今天没下雨","expect_kind":null,"expect_keyword":null}
{"text":"刚锻炼了30分钟，散步为主，偶尔跑了几步","expect_kind":"did","expect_keyword":"散步"}
{"text":"练了腿和背","expect_kind":"did","expect_keyword":"健身"}
{"text":"上午开会两小时，下午跑步5公里","expect_kind":"did","expect_keyword":"开会"}
{"text":"先散步30分钟，又慢跑10分钟","expect_kind":"did","expect_keyword":"散步"}
{"text":"中午跟同事吃饭，聊了会儿项目","expect_kind":"did","expect_keyword":"吃饭"}
{"text":"看了一天剧，没干正事","expect_kind":"did","expect_keyword":"看剧"}
{"text":"晚上陪孩子写作业","expect_kind":"did","expect_keyword":"作业"}
{"text":"读了三章《原则》","expect_kind":"did","expect_keyword":"读书"}
{"text":"写了半小时代码，修了个bug","expect_kind":"did","expect_keyword":"代码"}
{"text":"开了两小时会，有点累","expect_kind":"did","expect_keyword":"开会"}
{"text":"跑了五公里，感觉不错","expect_kind":"did","expect_keyword":"跑步"}
{"text":"去健身房练腿","expect_kind":"did","expect_keyword":"健身"}
{"text":"早上六点起床","expect_kind":"did","expect_keyword":"起床"}
{"text":"没吃早饭","expect_kind":"did_not","expect_keyword":"早饭"}
{"text":"午饭吃得太撑","expect_kind":"did","expect_keyword":"午饭"}
{"text":"下午喝了杯咖啡","expect_kind":"did","expect_keyword":"咖啡"}
{"text":"晚上十点还在加班","expect_kind":"did","expect_keyword":"加班"}
{"text":"刷了一小时短视频","expect_kind":"did","expect_keyword":"刷手机"}
{"text":"今天没刷短视频","expect_kind":"did_not","expect_keyword":"刷手机"}
{"text":"打了两个小时游戏","expect_kind":"did","expect_keyword":"游戏"}
{"text":"忍住没打游戏","expect_kind":"did_not","expect_keyword":"游戏"}
{"text":"跟客户开了个电话会","expect_kind":"did","expect_keyword":"开会"}
{"text":"整理了一下房间","expect_kind":"did","expect_keyword":"整理"}
{"text":"洗了衣服","expect_kind":"did","expect_keyword":"洗衣服"}
{"text":"明天要去跑步","expect_kind":null,"expect_keyword":null}
{"text":"周末打算去爬山","expect_kind":null,"expect_keyword":null}
{"text":"准备下周开始学英语","expect_kind":null,"expect_keyword":null}
{"text":"今天天气不错","expect_kind":null,"expect_keyword":null}
{"text":"昨天下午去看了牙医","expect_kind":"did","expect_keyword":"牙医"}
{"text":"上周三跟朋友喝了酒","expect_kind":"did","expect_keyword":"喝酒"}
{"text":"前天下雨没去跑步","expect_kind":"did_not","expect_keyword":"跑步"}
{"text":"今早起床后直接洗漱，没碰手机","expect_kind":"did_not","expect_keyword":"玩手机"}
{"text":"开会时一直在走神","expect_kind":"did","expect_keyword":"开会"}
{"text":"午休睡了二十分钟","expect_kind":"did","expect_keyword":"午休"}
{"text":"晚上做了顿饭","expect_kind":"did","expect_keyword":"做饭"}
{"text":"没做饭，点了外卖","expect_kind":"did_not","expect_keyword":"做饭"}
{"text":"坚持早起第10天","expect_kind":"did","expect_keyword":"早起"}
{"text":"今天走了12000步","expect_kind":"did","expect_keyword":"走路"}
{"text":"读完了半本书","expect_kind":"did","expect_keyword":"读书"}
{"text":"没读书，刷手机到两点","expect_kind":"did_not","expect_keyword":"读书"}
{"text":"陪爸妈吃了晚饭","expect_kind":"did","expect_keyword":"晚饭"}
{"text":"没陪孩子，一直在忙工作","expect_kind":"did_not","expect_keyword":"陪孩子"}
{"text":"情绪有点低落，什么也没干","expect_kind":null,"expect_keyword":null}
```

`backend/tests/test_fixtures.py`：
```python
import json
from pathlib import Path

FIXTURE = Path(__file__).parent / "fixtures" / "parse_cases.jsonl"


def test_fixture_has_50_cases_and_valid_json():
    lines = [line for line in FIXTURE.read_text(encoding="utf-8").splitlines() if line.strip()]
    assert len(lines) == 50
    for line in lines:
        payload = json.loads(line)
        assert isinstance(payload["text"], str) and payload["text"]
        assert "expect_kind" in payload and "expect_keyword" in payload
```

- [ ] **Step 2: 确认通过**

```
cd backend
uv run pytest tests/test_fixtures.py -v
```
Expected: 1 passed。

- [ ] **Step 3: 写评估脚本**

`backend/scripts/eval_parser.py`：
```python
"""用真实 LLM 跑 50 条评估集，输出准确率。需要 LLM_API_KEY。

用法：cd backend && uv run python scripts/eval_parser.py
"""
import asyncio
import json
import sys
from pathlib import Path

from app.config import get_settings
from app.services import parser
from app.services.llm import HttpJsonLlm

FIXTURE = Path(__file__).resolve().parents[1] / "tests" / "fixtures" / "parse_cases.jsonl"


class _User:
    timezone = "Asia/Shanghai"


async def main() -> int:
    settings = get_settings()
    llm = HttpJsonLlm(
        base_url=settings.llm_base_url,
        api_key=settings.llm_api_key,
        model=settings.llm_model,
        timeout_seconds=settings.llm_timeout_seconds,
    )
    cases = [json.loads(line) for line in FIXTURE.read_text(encoding="utf-8").splitlines() if line.strip()]
    passed = 0
    from datetime import datetime, timezone

    for case in cases:
        try:
            activities = await parser.parse_text(
                llm, case["text"], _User(), datetime.now(timezone.utc)
            )
        except parser.ParseError as error:
            print(f"FAIL parse error: {case['text']} -> {error}")
            continue
        expected_kind = case["expect_kind"]
        if expected_kind is None:
            ok = len(activities) == 0
        else:
            ok = any(
                activity["behavior_kind"] == expected_kind
                and case["expect_keyword"] in (activity.get("title", "") + str(activity.get("behavior_key", "")))
                for activity in activities
            )
        if ok:
            passed += 1
        else:
            print(f"FAIL: {case['text']} -> {activities}")
    accuracy = passed / len(cases)
    print(f"accuracy={accuracy:.0%} ({passed}/{len(cases)})")
    return 0 if accuracy >= 0.9 else 1


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
```

- [ ] **Step 4: 验证脚本可运行（无 key 时应清晰失败）**

```
cd backend
uv run python scripts/eval_parser.py
```
Expected: 打印 `LLM_API_KEY 未配置` 相关错误（退出码 1）；有 key 时输出 `accuracy=...`。

- [ ] **Step 5: 提交**

```bash
git add backend/tests/fixtures backend/tests/test_fixtures.py backend/scripts/eval_parser.py
git commit -m "test(parse): add 50-case evaluation fixture and script"
```

---

### Task 8: 客户端模型与卡片展示

**Files:**
- Modify: `client/lib/data/models.dart`
- Modify: `client/lib/features/today/entry_card.dart`
- Create: `client/test/activity_model_test.dart`
- Modify: `client/test/today_page_test.dart`

- [ ] **Step 1: 写失败测试**

`client/test/activity_model_test.dart`：
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:record_myself/data/models.dart';

Map<String, dynamic> _json({Map<String, dynamic> overrides = const {}}) => {
      'id': 'a1',
      'occurred_at': '2026-11-16T11:40:00+08:00',
      'time_precision': 'minute',
      'time_of_day': 'exact',
      'title': '散步 30 分钟',
      'behavior_kind': 'did',
      'behavior_key': '散步',
      'category': '运动',
      'tags': ['锻炼'],
      'detail': '以散步为主',
      'duration_minutes': 30,
      'is_trivial': false,
      'components': [
        {'label': '散步', 'role': 'main'}
      ],
      'outcomes': ['神清气爽'],
      'intensity': 'low',
      'mood_score': 2,
      'mood_label': '神清气爽',
      'valence': 'positive',
      'source': 'ai',
      'version': 1,
      ...overrides,
    };

void main() {
  test('parses optional fields with defaults', () {
    final activity = Activity.fromJson(_json());
    expect(activity.behaviorKey, '散步');
    expect(activity.timePrecision, 'minute');
    expect(activity.isTrivial, isFalse);
    expect(activity.components.single.label, '散步');
  });

  test('tolerates missing optional fields', () {
    final activity = Activity.fromJson({
      'id': 'a2',
      'occurred_at': '2026-11-16T11:40:00+08:00',
      'time_of_day': 'exact',
      'title': '没玩手机',
      'behavior_kind': 'did_not',
      'category': '休息娱乐',
      'tags': <dynamic>[],
      'outcomes': <dynamic>[],
      'intensity': 'unknown',
      'source': 'ai',
      'version': 1,
    });
    expect(activity.components, isEmpty);
    expect(activity.durationMinutes, isNull);
    expect(activity.behaviorKey, isNull);
  });
}
```

`client/test/today_page_test.dart` 追加：
```dart
  testWidgets('renders activity details', (tester) async {
    final repository = _FakeEntriesRepository([
      Entry(
        id: 'e1',
        rawText: '刚锻炼了30分钟',
        inputAt: DateTime.now(),
        status: 'parsed',
        activities: [
          Activity(
            id: 'a1',
            occurredAt: DateTime.now(),
            timeOfDay: 'exact',
            title: '散步 30 分钟',
            behaviorKind: 'did',
            category: '运动',
            tags: const [],
            components: const [ActivityComponent(label: '散步', role: 'main')],
            outcomes: const ['神清气爽'],
            intensity: 'low',
            source: 'ai',
            version: 1,
            durationMinutes: 30,
          ),
        ],
      ),
    ]);
    await tester.pumpWidget(_wrap(repository));
    await tester.pumpAndSettle();

    expect(find.text('散步 30 分钟'), findsOneWidget);
    expect(find.textContaining('30 分钟'), findsWidgets);
    expect(find.textContaining('神清气爽'), findsOneWidget);
  });
```
（`Activity` 的 `occurredAt` 不能用 const DateTime，所以这里是普通构造而不是 const 列表。）

- [ ] **Step 2: 确认失败**

```
cd client
flutter test test/activity_model_test.dart
```
Expected: FAIL（`behaviorKey` / `timePrecision` / `isTrivial` 字段不存在）。

- [ ] **Step 3: 写实现**

`client/lib/data/models.dart` 的 `Activity`：
- 增加字段：`timePrecision`、`behaviorKey`、`isTrivial`（默认 false）。
- `fromJson` 用容错解析：
```dart
        timePrecision: (json['time_precision'] as String?) ?? 'period',
        behaviorKey: json['behavior_key'] as String?,
        isTrivial: (json['is_trivial'] as bool?) ?? false,
        durationMinutes: (json['duration_minutes'] as num?)?.toInt(),
        moodScore: (json['mood_score'] as num?)?.toInt(),
        components: (json['components'] as List<dynamic>? ?? const [])
            .map((item) => ActivityComponent.fromJson(item as Map<String, dynamic>))
            .toList(),
        outcomes: (json['outcomes'] as List<dynamic>? ?? const []).cast<String>(),
        tags: (json['tags'] as List<dynamic>? ?? const []).cast<String>(),
```

`client/lib/features/today/entry_card.dart`：活动 Chip 改为一行摘要：
```dart
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: entry.activities.map((activity) {
                    final pieces = <String>[
                      activity.title,
                      if (activity.durationMinutes != null) '${activity.durationMinutes} 分钟',
                      ...activity.outcomes,
                    ];
                    return Chip(
                      avatar: activity.behaviorKind == 'did_not'
                          ? const Icon(Icons.block, size: 16)
                          : null,
                      label: Text(pieces.join(' · ')),
                    );
                  }).toList(),
                ),
```
（`did_not` 用 `Chip` 默认色即可，`block` 图标做区分。）

- [ ] **Step 4: 确认通过**

```
cd client
flutter test test/activity_model_test.dart
flutter test
flutter analyze
```
Expected: 2 passed；全量 33+；analyze 无 issue。

- [ ] **Step 5: 提交**

```bash
git add client/lib/data/models.dart client/lib/features/today/entry_card.dart client/test/activity_model_test.dart client/test/today_page_test.dart
git commit -m "feat(client): show parsed activity details"
```

---

### Task 9: 全量验证与文档

**Files:**
- Modify: `backend/README.md`
- Modify: `backend/.env.example`
- Modify: `client/README.md`

- [ ] **Step 1: 更新文档**

`backend/.env.example` 追加：
```
LLM_BASE_URL=https://api.deepseek.com
LLM_API_KEY=
LLM_MODEL=deepseek-chat
LLM_TIMEOUT_SECONDS=20
```
`backend/README.md` 增加「M2 解析」小节：没配 key 时条目会落 `failed` 并可重解析；配置 key 后可用 `uv run python scripts/eval_parser.py` 跑 50 条评估（目标 ≥90%）。

`client/README.md` 的 M1 范围改为 M2：卡片显示活动标题/时长/状态词，`did_not` 有区分图标。

- [ ] **Step 2: 全量验证**

```
cd backend
uv run pytest -q          # 期望 68 passed
uv run alembic check      # 期望无漂移
cd ../client
flutter analyze           # 期望 No issues
flutter test              # 期望 33+ passed
```

- [ ] **Step 3: 无 key 冒烟（验证失败路径）**

```
cd backend
uv run uvicorn app.main:app --port 8000   # 终端 1（不配 LLM_API_KEY）
cd backend
uv run python scripts/smoke.py            # 终端 2
```
Expected: `smoke ok`（冒烟只建/查/删条目，不校验解析状态）。

- [ ] **Step 4: 提交**

```bash
git add backend/README.md backend/.env.example client/README.md
git commit -m "docs: document m2 parsing configuration and evaluation"
```

---

## 验收清单（M2）

- [ ] 配置了 `LLM_API_KEY` 时，一句话能生成结构化活动（含 components/outcomes/intensity/behavior_kind）
- [ ] 未配置 key 或模型失败时，条目以 `failed` 落库、原文保留、可 `POST /entries/{id}/reparse`
- [ ] 重解析成功替换 AI 活动、保留手动活动；失败保留旧活动
- [ ] `duration_minutes` 未知时为 NULL，`did_not` 从不带时长
- [ ] 50 条评估集可运行；有 key 时准确率 ≥ 90%
- [ ] 客户端卡片展示标题/时长/状态词，`did_not` 有区分
- [ ] 后端 68 tests、客户端 33+ tests 全绿

---

## 执行偏差记录（落地时对计划的修订）

1. **LLM 客户端**：补 inish_reason=length 截断检测、AttributeError 归入 LlmError、httpx.MockTransport 注入钩子，并加了 6 条错误映射测试；单次超时默认改为 **10s**（两次调用 ≤20s，小于客户端 25s 接收超时）。
2. **FakeLlm**：增加 strict 模式（响应耗尽抛错），避免"忘记配置"被当成合法空解析。
3. **并发同 request_id**：落败请求最多轮询 2 秒等待赢家解析完成再返回，避免拿到 status=parsing 的半成品响应；回查使用 populate_existing=True 绕过 identity map 缓存。
4. **失败语义**：create / PATCH / reparse 都兜底捕获未预期异常 → ailed + error_message="内部错误"；PATCH 失败会删除旧 AI 活动（旧文本已过期），reparse 失败保留旧活动（原文未变）。
5. **评估脚本**：加 sys.path 引导（否则 python scripts/eval_parser.py 无法导入 pp），无 key 时直接提示并退出 1。
6. **未验证项**：本机无 LLM_API_KEY，"真实模型解析准确率 ≥90%"未执行；需要配 key 后跑 uv run python scripts/eval_parser.py。
7. **已知限制（进 M4/M3）**：解析在请求内同步执行（进程重启会留下 parsing 记录，尚无清扫任务）；解析超过 2 秒的并发重试仍可能拿到 parsing；PATCH/reparse 并发写入未加行锁；客户端 ailed 条目暂无「重试解析」入口；解析错误详情不回传客户端（排障需查库）。
8. 提示词迭代：m2-v2 修正混合否定拆分（"洗漱+没碰手机"→2 条）与 did_not 分类映射；m2-v3 排除非行为客观事实（"没下雨"→0 条）。2026-11-17 真实 DeepSeek 评估 **50/50（100%）**，并完成注册→解析→周统计→周报→导出→注销的端到端实测。
