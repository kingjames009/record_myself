import uuid
from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, Field

Scene = Literal["work_block", "lunch", "commute_home", "before_sleep", "anytime"]


class HabitOut(BaseModel):
    id: uuid.UUID
    name: str
    kind: Literal["good", "bad"]
    cue: str | None = None
    two_minute_version: str | None = None
    stack_after: str | None = None
    mantra: str | None = None
    active: bool
    scene: Scene = "anytime"
    sort_order: int = 0
    today_status: str | None = None
    today_minutes: int | None = None


class EnvironmentItemOut(BaseModel):
    id: uuid.UUID
    label: str
    done: bool
    configured: bool = False
    configured_at: datetime | None = None


class TodayUsage(BaseModel):
    synced: bool = False
    short_video_minutes: int = 0
    unlock_count: int = 0


class VotesBreakdown(BaseModel):
    habits: int = 0
    urges: int = 0
    environment: int = 0
    plans: int = 0


class WeekReview(BaseModel):
    done: bool = False
    item_id: uuid.UUID | None = None
    note: str | None = None


class HabitOverviewOut(BaseModel):
    date: date
    identity_statement: str | None
    votes: int
    votes_breakdown: VotesBreakdown
    today_usage: TodayUsage
    two_minute_count: int
    urge_count: int
    resisted_count: int
    habits: list[HabitOut]
    environment: list[EnvironmentItemOut]
    week_review: WeekReview


class HabitCreate(BaseModel):
    name: str = Field(min_length=1, max_length=60)
    kind: Literal["good", "bad"] = "good"
    cue: str | None = Field(default=None, max_length=120)
    two_minute_version: str | None = Field(default=None, max_length=120)
    stack_after: str | None = Field(default=None, max_length=120)
    mantra: str | None = Field(default=None, max_length=120)
    scene: Scene = "anytime"
    sort_order: int = 0


class HabitUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=60)
    cue: str | None = Field(default=None, max_length=120)
    two_minute_version: str | None = Field(default=None, max_length=120)
    stack_after: str | None = Field(default=None, max_length=120)
    mantra: str | None = Field(default=None, max_length=120)
    active: bool | None = None
    scene: Scene | None = None
    sort_order: int | None = None


class HabitLogIn(BaseModel):
    status: Literal["two_minute", "continued", "skipped"]
    minutes: int | None = Field(default=None, ge=1, le=600)
    source: Literal["manual", "timer", "widget", "plan"] = "timer"


class UrgeLogIn(BaseModel):
    trigger: Literal["bored", "tired", "anxious", "habit", "lonely", "other"]
    action: Literal["substitute", "scroll"]
    resisted: bool = True


class EnvironmentCheckIn(BaseModel):
    done: bool


class EnvironmentConfigureIn(BaseModel):
    configured: bool


class EnvironmentReviewIn(BaseModel):
    item_id: uuid.UUID | None = None
    note: str | None = Field(default=None, max_length=120)


class HabitSummary(BaseModel):
    identity_statement: str | None = None
    votes: int = 0
    two_minute_count: int = 0
    urge_count: int = 0
    resisted_count: int = 0
    environment_completed: int = 0
    environment_total: int = 0
    short_video_minutes: int = 0
    unlock_count: int = 0
    plan_done_count: int = 0
    recorded_video_minutes: int = 0
