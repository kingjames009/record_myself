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
