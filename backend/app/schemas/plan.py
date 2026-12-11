import uuid
from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, Field


class DailyPlanOut(BaseModel):
    id: uuid.UUID
    plan_date: date
    title: str
    expected_minutes: int | None
    status: Literal["pending", "done", "partial", "missed"]
    blocker: str | None
    checked_at: datetime | None


class PlanUpsert(BaseModel):
    title: str = Field(min_length=1, max_length=120)
    expected_minutes: int | None = Field(default=None, ge=1, le=1440)


class PlanCheck(BaseModel):
    status: Literal["done", "partial", "missed"]
    blocker: str | None = Field(default=None, max_length=200)


class PlanSummary(BaseModel):
    planned: int = 0
    done: int = 0
    partial: int = 0
    missed: int = 0
    pending: int = 0
    completion_rate: float | None = None
    top_blocker: str | None = None
