import uuid
from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, Field


class UsageAppIn(BaseModel):
    package: str = Field(min_length=3, max_length=200, pattern=r"^[a-zA-Z0-9_.]+$")
    label: str = Field(max_length=100)
    foreground_minutes: int = Field(ge=0, le=1440)
    launch_count: int = Field(default=0, ge=0, le=10000)
    first_used_at: datetime | None = None
    last_used_at: datetime | None = None


class UsageSyncIn(BaseModel):
    date: date
    tz: str = Field(max_length=64)
    unlock_count: int = Field(default=0, ge=0, le=5000)
    screen_on_minutes: int | None = Field(default=None, ge=0, le=1440)
    first_unlock_at: datetime | None = None
    apps: list[UsageAppIn] = Field(default_factory=list, max_length=100)


class UsageSyncOut(BaseModel):
    date: date
    apps: int
    short_video_minutes: int
    synced_at: datetime


class UsageAppOut(BaseModel):
    package: str
    label: str
    category: Literal["short_video", "social", "learning", "tool", "other"]
    foreground_minutes: int
    launch_count: int
    last_used_at: datetime | None


class UsageDayOut(BaseModel):
    date: date
    synced: bool
    short_video_minutes: int = 0
    total_foreground_minutes: int = 0
    unlock_count: int = 0
    screen_on_minutes: int | None = None
    first_unlock_at: datetime | None = None
    recorded_video_minutes: int = 0
    apps: list[UsageAppOut] = []


class UsageRangeDay(BaseModel):
    date: date
    short_video_minutes: int
    unlock_count: int
    synced: bool


class UsageRangeOut(BaseModel):
    start: date
    end: date
    days: list[UsageRangeDay]
    total_short_video_minutes: int
    average_short_video_minutes: float
    total_unlock_count: int
