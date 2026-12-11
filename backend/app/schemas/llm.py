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
