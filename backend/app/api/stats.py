from datetime import date, timedelta
from typing import Literal

from fastapi import APIRouter, Depends, Query
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user
from app.db import get_session
from app.models.activity import Activity
from app.models.user import User
from app.schemas.stats import (
    ActivityBrief,
    BehaviorStat,
    DayStats,
    MonthStats,
    PendingEntry,
    PeriodStats,
    PeriodSummary,
    TrendPoint,
    WeekStats,
)
from app.services import entries as entry_service
from app.services import habits as habit_service
from app.services import plans as plan_service
from app.services import stats
from app.services import usage as usage_service

router = APIRouter(prefix="/stats", tags=["stats"])


@router.get("/day", response_model=DayStats)
async def day_stats(
    day: date = Query(alias="date"),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> DayStats:
    start, end = stats.day_bounds_for(day, user.timezone)
    activities = await stats.fetch_activities(session, user, start, end, with_entry=True)
    summary = stats.day_summary(activities)
    summary["date"] = day
    summary["timeline"] = [
        ActivityBrief(
            id=item.id,
            entry_id=item.entry_id,
            occurred_at=item.occurred_at,
            time_precision=item.time_precision,
            time_of_day=item.time_of_day,
            title=item.title,
            category=item.category,
            behavior_kind=item.behavior_kind,
            duration_minutes=item.duration_minutes,
            outcomes=item.outcomes,
            valence=item.valence,
            mood_score=item.mood_score,
            raw_text=item.entry.raw_text,
            input_at=item.entry.input_at,
        )
        for item in activities
    ]
    pending = await entry_service.list_pending_entries_for_day(session, user, day)
    summary["pending_entries"] = [
        PendingEntry(
            id=item.id,
            raw_text=item.raw_text,
            input_at=item.input_at,
            status=item.status,
        )
        for item in pending
    ]
    plan = await plan_service.get_plan(session, user, day)
    summary["plan"] = plan_service.to_out(plan) if plan else None
    summary["window"] = stats.day_window_stats(activities, user, day)
    summary["usage"] = await usage_service.day_summary(session, user, day)
    return DayStats(**summary)


def _period_payload(
    activities: list[Activity], start_date: date, end_date: date, timezone_name: str
):
    summary = stats.aggregate(activities)
    counts = stats.period_summary(activities)
    return {
        **summary,
        **counts,
        "categories": stats.category_totals(activities),
        "missing_duration_count": stats.missing_duration_count(activities),
        "days": stats.daily_buckets(activities, start_date, end_date, timezone_name),
    }


@router.get("/week", response_model=WeekStats)
async def week_stats(
    week_start: date = Query(),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> WeekStats:
    monday = week_start - timedelta(days=week_start.weekday())
    start, end = stats.week_bounds(monday, user.timezone)
    activities = await stats.fetch_activities(session, user, start, end)
    previous_start, previous_end = stats.week_bounds(
        monday - timedelta(days=7), user.timezone
    )
    previous = stats.period_summary(
        await stats.fetch_activities(session, user, previous_start, previous_end)
    )
    return WeekStats(
        week_start=monday,
        previous=previous,
        **_period_payload(
            activities, monday, monday + timedelta(days=7), user.timezone
        ),
    )


@router.get("/month", response_model=MonthStats)
async def month_stats(
    month: str = Query(pattern=r"^\d{4}-\d{2}$"),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> MonthStats:
    try:
        _, month_text = month.split("-")
        month_number = int(month_text)
        if not 1 <= month_number <= 12:
            raise ValueError("月份超出范围")
        start, end, start_date, end_date = stats.month_bounds(month, user.timezone)
    except ValueError:
        raise api_error(422, "VALIDATION_ERROR", "月份格式应为 YYYY-MM") from None
    activities = await stats.fetch_activities(session, user, start, end)
    previous_start, previous_end, _, _ = stats.month_bounds(
        _previous_month(month), user.timezone
    )
    previous = stats.period_summary(
        await stats.fetch_activities(session, user, previous_start, previous_end)
    )
    return MonthStats(
        month=month,
        previous=previous,
        week_start=start_date,
        **_period_payload(activities, start_date, end_date, user.timezone),
    )


def _previous_month(month: str) -> str:
    year, number = (int(part) for part in month.split("-"))
    if number == 1:
        return f"{year - 1}-12"
    return f"{year}-{number - 1:02d}"


def _summary(activities: list[Activity]) -> PeriodSummary:
    return PeriodSummary(**stats.period_summary(activities))


def _empty_trend() -> dict[str, int]:
    return {"did_count": 0, "did_not_count": 0, "duration_minutes": 0}


@router.get("/period", response_model=PeriodStats)
async def period_stats(
    period_type: Literal["week", "month", "year"] = Query(alias="type"),
    anchor: date = Query(),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> PeriodStats:
    try:
        start_date, end_date, previous_start_date, previous_end_date = stats.period_bounds(
            period_type, anchor
        )
        trend_starts = stats.trend_period_starts(period_type, start_date)
        current_start, current_end = stats.date_range_utc(start_date, end_date, user.timezone)
        previous_start, previous_end = stats.date_range_utc(
            previous_start_date, previous_end_date, user.timezone
        )
        trend_start = stats.day_bounds_for(trend_starts[0], user.timezone)[0]
    except (OverflowError, ValueError):
        raise api_error(422, "VALIDATION_ERROR", "日期超出支持范围") from None
    trend_start_set = set(trend_starts)

    activities = await stats.fetch_activities(session, user, trend_start, current_end)
    current = [item for item in activities if current_start <= item.occurred_at < current_end]
    previous = [item for item in activities if previous_start <= item.occurred_at < previous_end]

    current_groups = stats.group_by_behavior(current, user.timezone)
    previous_groups = stats.group_by_behavior(previous, user.timezone)

    trend_counts: dict[tuple[str, date], dict[str, int]] = {}
    for activity in activities:
        local = stats.local_date(activity.occurred_at, user.timezone)
        period_start = stats.period_start_of(period_type, local)
        if period_start not in trend_start_set:
            continue
        key = stats.behavior_group_key(activity)
        bucket = trend_counts.setdefault((key, period_start), _empty_trend())
        if activity.behavior_kind == "did":
            bucket["did_count"] += 1
            bucket["duration_minutes"] += activity.duration_minutes or 0
        else:
            bucket["did_not_count"] += 1

    behaviors: list[BehaviorStat] = []
    for key, group in current_groups.items():
        previous_group = previous_groups.get(key)
        behaviors.append(
            BehaviorStat(
                behavior_key=key,
                category=group["category"],
                did_count=group["did_count"],
                did_not_count=group["did_not_count"],
                duration_minutes=group["duration_minutes"],
                previous_did_count=previous_group["did_count"] if previous_group else 0,
                previous_did_not_count=previous_group["did_not_count"] if previous_group else 0,
                previous_duration_minutes=previous_group["duration_minutes"] if previous_group else 0,
                last_occurred_at=group["last_occurred_at"],
                by_time_of_day=group["by_time_of_day"],
                trend=[
                    TrendPoint(
                        period_start=period_start,
                        **trend_counts.get((key, period_start), _empty_trend()),
                    )
                    for period_start in trend_starts
                ],
            )
        )

    behaviors.sort(
        key=lambda item: (
            -(item.did_count + item.did_not_count),
            -item.duration_minutes,
            item.behavior_key,
        )
    )

    plan_summary = await plan_service.summarize_plans(
        session, user, start_date, end_date
    )
    habit_summary = await habit_service.summary(
        session, user, start_date, end_date
    )

    return PeriodStats(
        type=period_type,
        anchor=anchor,
        start=start_date,
        end=end_date,
        previous_start=previous_start_date,
        previous_end=previous_end_date,
        summary=_summary(current),
        previous=_summary(previous),
        behaviors=behaviors[: stats.MAX_PERIOD_BEHAVIORS],
        categories=stats.category_totals(current),
        missing_duration_count=stats.missing_duration_count(current),
        plan_summary=plan_summary,
        habit_summary=habit_summary,
    )
