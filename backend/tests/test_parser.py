from datetime import datetime, timezone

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
    result = await parser.parse_text(
        llm,
        "刚散步了",
        user=type("U", (), {"timezone": "Asia/Shanghai"})(),
        now=datetime.now(timezone.utc),
    )
    assert result[0]["title"] == "散步"
    assert result[0]["behavior_kind"] == "did"
    assert llm.calls == 1


async def test_retries_once_with_validation_errors():
    bad = {"activities": [{"title": "缺时间", "category": "运动"}]}
    llm = FakeLlm([bad, {"activities": [_activity()]}])
    result = await parser.parse_text(
        llm,
        "刚散步了",
        user=type("U", (), {"timezone": "Asia/Shanghai"})(),
        now=datetime.now(timezone.utc),
    )
    assert result[0]["title"] == "散步"
    assert llm.calls == 2


async def test_raises_parse_error_after_second_failure():
    llm = FakeLlm([{"activities": [{"title": "x", "category": "运动"}]}] * 2)
    with pytest.raises(parser.ParseError):
        await parser.parse_text(
            llm,
            "x",
            user=type("U", (), {"timezone": "Asia/Shanghai"})(),
            now=datetime.now(timezone.utc),
        )


async def test_llm_error_becomes_parse_error():
    llm = FakeLlm([LlmError("boom"), LlmError("boom")])
    with pytest.raises(parser.ParseError):
        await parser.parse_text(
            llm,
            "x",
            user=type("U", (), {"timezone": "Asia/Shanghai"})(),
            now=datetime.now(timezone.utc),
        )
