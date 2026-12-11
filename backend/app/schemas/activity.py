import uuid
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field, field_validator, model_validator

Category = Literal["运动", "工作", "学习", "生活", "社交", "休息娱乐", "健康", "其他"]


class ActivityCreate(BaseModel):
    entry_id: uuid.UUID
    occurred_at: datetime
    title: str = Field(min_length=1, max_length=40)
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

    @field_validator("occurred_at")
    @classmethod
    def _require_tz(cls, value):
        if value is not None and value.tzinfo is None:
            raise ValueError("occurred_at 必须带时区偏移")
        return value

    @model_validator(mode="after")
    def _validate(self) -> "ActivityCreate":
        if self.behavior_kind == "did_not" and self.duration_minutes is not None:
            raise ValueError("did_not 活动不能有 duration_minutes")
        return self


class ActivityUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=1, max_length=40)
    category: Category | None = None
    occurred_at: datetime | None = None
    time_precision: Literal["minute", "hour", "period", "day"] | None = None
    time_of_day: Literal["exact", "morning", "afternoon", "evening", "night", "unknown"] | None = (
        None
    )
    duration_minutes: int | None = Field(default=None, ge=1, le=1440)
    tags: list[str] | None = Field(default=None, max_length=5)
    detail: str | None = None
    components: list[dict] | None = None
    outcomes: list[str] | None = Field(default=None, max_length=3)
    intensity: Literal["low", "medium", "high", "unknown"] | None = None
    mood_score: int | None = Field(default=None, ge=-2, le=2)
    mood_label: str | None = None
    valence: Literal["positive", "neutral", "negative"] | None = None

    @field_validator("occurred_at")
    @classmethod
    def _require_tz(cls, value):
        if value is not None and value.tzinfo is None:
            raise ValueError("occurred_at 必须带时区偏移")
        return value
