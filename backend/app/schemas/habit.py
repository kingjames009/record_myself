import uuid
from datetime import date
from typing import Literal

from pydantic import BaseModel, Field


class HabitOut(BaseModel):
    id: uuid.UUID
    name: str
    kind: Literal["good", "bad"]
    cue: str | None = None
    two_minute_version: str | None = None
    stack_after: str | None = None
    mantra: str | None = None
    active: bool
    today_status: str | None = None
    today_minutes: int | None = None


class EnvironmentItemOut(BaseModel):
    id: uuid.UUID
    label: str
    done: bool


class HabitOverviewOut(BaseModel):
    date: date
    identity_statement: str | None
    votes: int
    two_minute_count: int
    urge_count: int
    resisted_count: int
    habits: list[HabitOut]
    environment: list[EnvironmentItemOut]


class HabitCreate(BaseModel):
    name: str = Field(min_length=1, max_length=60)
    kind: Literal["good", "bad"] = "good"
    cue: str | None = Field(default=None, max_length=120)
    two_minute_version: str | None = Field(default=None, max_length=120)
    stack_after: str | None = Field(default=None, max_length=120)
    mantra: str | None = Field(default=None, max_length=120)


class HabitUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=60)
    cue: str | None = Field(default=None, max_length=120)
    two_minute_version: str | None = Field(default=None, max_length=120)
    stack_after: str | None = Field(default=None, max_length=120)
    mantra: str | None = Field(default=None, max_length=120)
    active: bool | None = None


class HabitLogIn(BaseModel):
    status: Literal["two_minute", "continued", "skipped"]
    minutes: int | None = Field(default=None, ge=1, le=600)


class UrgeLogIn(BaseModel):
    trigger: Literal["bored", "tired", "anxious", "habit", "lonely", "other"]
    action: Literal["substitute", "scroll"]
    resisted: bool = True


class EnvironmentCheckIn(BaseModel):
    done: bool


class HabitSummary(BaseModel):
    identity_statement: str | None = None
    votes: int = 0
    two_minute_count: int = 0
    urge_count: int = 0
    resisted_count: int = 0
    environment_completed: int = 0
    environment_total: int = 0
