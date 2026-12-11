import uuid
from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field, field_validator


class EntryCreate(BaseModel):
    text: str = Field(min_length=1, max_length=500)
    request_id: str = Field(min_length=1, max_length=64)

    @field_validator("text")
    @classmethod
    def _strip_text(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("内容不能为空")
        return value


class EntryUpdate(BaseModel):
    raw_text: str = Field(min_length=1, max_length=500)

    @field_validator("raw_text")
    @classmethod
    def _strip_raw_text(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("内容不能为空")
        return value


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

    @classmethod
    def from_entry(cls, entry) -> "EntryOut":
        return cls(
            id=entry.id,
            raw_text=entry.raw_text,
            input_at=entry.input_at,
            status=entry.status,
            activities=[
                ActivityOut.model_validate(activity)
                for activity in entry.activities
                if activity.deleted_at is None
            ],
        )


class EntryListOut(BaseModel):
    items: list[EntryOut]
    next_cursor: datetime | None = None
