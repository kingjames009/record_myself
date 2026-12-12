import uuid
from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, Field

from app.schemas.plan import DailyPlanOut, PlanSummary
from app.schemas.habit import HabitSummary
from app.schemas.usage import UsageDayOut


class CategoryStat(BaseModel):
    category: str
    count: int
    duration_minutes: int


class TagCount(BaseModel):
    tag: str
    count: int


class BehaviorComparison(BaseModel):
    behavior_key: str
    did_count: int
    did_not_count: int


class ValenceCounts(BaseModel):
    positive: int
    neutral: int
    negative: int


class ActivityBrief(BaseModel):
    id: uuid.UUID
    entry_id: uuid.UUID
    occurred_at: datetime
    time_precision: str
    time_of_day: str
    title: str
    category: str
    behavior_kind: str
    duration_minutes: int | None
    outcomes: list[str]
    valence: str | None
    mood_score: int | None
    raw_text: str
    input_at: datetime


class PendingEntry(BaseModel):
    id: uuid.UUID
    raw_text: str
    input_at: datetime
    status: str


class WindowCategoryStat(BaseModel):
    category: str
    count: int
    duration_minutes: int


class WindowStats(BaseModel):
    enabled: bool = True
    start: str
    end: str
    total_minutes: int
    recorded_minutes: int
    unrecorded_minutes: int
    overlapping: bool
    unknown_time_count: int
    outside_count: int
    categories: list[WindowCategoryStat]


class DayStats(BaseModel):
    date: date
    did_count: int
    did_not_count: int
    total_duration_minutes: int
    missing_duration_count: int = 0
    categories: list[CategoryStat]
    mood_average: float | None
    self_control_count: int
    missed_count: int
    self_control_rate: float | None
    behavior_comparison: list[BehaviorComparison]
    top_tags: list[TagCount]
    valence: ValenceCounts
    timeline: list[ActivityBrief]
    pending_entries: list[PendingEntry] = []
    plan: DailyPlanOut | None = None
    window: WindowStats | None = None
    usage: UsageDayOut | None = None


class DayBucket(BaseModel):
    date: date
    did_count: int
    did_not_count: int
    total_duration_minutes: int
    mood_average: float | None
    is_active: bool


class TimeOfDayCount(BaseModel):
    did_count: int
    did_not_count: int
    duration_minutes: int


class PeriodSummary(BaseModel):
    did_count: int
    did_not_count: int = 0
    total_duration_minutes: int
    mood_average: float | None
    self_control_count: int
    missed_count: int
    self_control_rate: float | None = None
    missing_duration_count: int = 0


class TrendPoint(BaseModel):
    period_start: date
    did_count: int
    did_not_count: int
    duration_minutes: int


class BehaviorStat(BaseModel):
    behavior_key: str
    category: str
    did_count: int
    did_not_count: int
    duration_minutes: int
    previous_did_count: int
    previous_did_not_count: int
    previous_duration_minutes: int
    last_occurred_at: datetime | None
    by_time_of_day: dict[str, TimeOfDayCount]
    trend: list[TrendPoint]


class PeriodStats(BaseModel):
    type: Literal["week", "month", "year"]
    anchor: date
    start: date
    end: date
    previous_start: date
    previous_end: date
    summary: PeriodSummary
    previous: PeriodSummary
    behaviors: list[BehaviorStat]
    categories: list[CategoryStat]
    missing_duration_count: int
    plan_summary: PlanSummary = Field(default_factory=PlanSummary)
    habit_summary: HabitSummary = Field(default_factory=HabitSummary)


class WeekStats(BaseModel):
    week_start: date
    days: list[DayBucket]
    previous: PeriodSummary
    did_count: int
    did_not_count: int
    total_duration_minutes: int
    categories: list[CategoryStat]
    mood_average: float | None
    self_control_count: int
    missed_count: int
    self_control_rate: float | None
    behavior_comparison: list[BehaviorComparison]
    top_tags: list[TagCount]
    valence: ValenceCounts


class MonthStats(WeekStats):
    month: str
