from collections import Counter, defaultdict
from datetime import date, datetime, timedelta
from statistics import mean
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.models.activity import Activity
from app.models.entry import Entry
from app.models.user import User
from app.services.daytime import day_bounds_utc


from app.services import normalization


def local_date(occurred_at: datetime, timezone_name: str) -> date:
    return occurred_at.astimezone(ZoneInfo(timezone_name)).date()


TIME_SLOTS = ("morning", "afternoon", "evening", "night", "unknown")
EXPLICIT_TIME_SLOTS = frozenset(TIME_SLOTS[:-1])
SLOT_LABELS = {
    "morning": "上午",
    "afternoon": "下午",
    "evening": "晚上",
    "night": "夜里",
    "unknown": "未注明",
}


def canonical_fields(activity: Activity) -> tuple[str, str]:
    """返回 (规范 behavior_key, 规范 category)，历史数据也走同一套规则。"""
    return normalization.canonicalize(
        getattr(activity, "behavior_key", None),
        getattr(activity, "category", "其他"),
        getattr(activity, "title", None),
        getattr(activity, "tags", None),
        getattr(activity, "detail", None),
    )


def behavior_group_key(activity: Activity) -> str:
    """归一化行为键：先规范同义行为，再按空值/大小写合并。"""
    key, _ = canonical_fields(activity)
    name = key.strip() or activity.title.strip()
    return name.casefold() or "未命名"


def time_slot(activity: Activity, timezone_name: str) -> str:
    if activity.time_of_day in EXPLICIT_TIME_SLOTS:
        return activity.time_of_day
    if activity.time_of_day == "unknown" or activity.time_precision == "day":
        return "unknown"
    hour = activity.occurred_at.astimezone(ZoneInfo(timezone_name)).hour
    if 5 <= hour < 12:
        return "morning"
    if 12 <= hour < 18:
        return "afternoon"
    if 18 <= hour < 23:
        return "evening"
    return "night"


def _empty_slot() -> dict[str, int]:
    return {"did_count": 0, "did_not_count": 0, "duration_minutes": 0}


def group_by_behavior(activities: list[Activity], timezone_name: str) -> dict[str, dict]:
    """按归一化行为键聚合，返回 {key: 统计}。"""
    groups: dict[str, dict] = {}
    categories: dict[str, Counter] = {}

    for activity in activities:
        key = behavior_group_key(activity)
        group = groups.get(key)
        if group is None:
            group = groups[key] = {
                "behavior_key": key,
                "did_count": 0,
                "did_not_count": 0,
                "duration_minutes": 0,
                "by_time_of_day": {slot: _empty_slot() for slot in TIME_SLOTS},
                "last_occurred_at": None,
            }
        slot = time_slot(activity, timezone_name)
        bucket = group["by_time_of_day"][slot]
        duration = activity.duration_minutes or 0

        if activity.behavior_kind == "did":
            group["did_count"] += 1
            group["duration_minutes"] += duration
            bucket["did_count"] += 1
            bucket["duration_minutes"] += duration
        else:
            group["did_not_count"] += 1
            bucket["did_not_count"] += 1

        if group["last_occurred_at"] is None or activity.occurred_at > group["last_occurred_at"]:
            group["last_occurred_at"] = activity.occurred_at

        counts = categories.get(key)
        if counts is None:
            counts = categories[key] = Counter()
        _, category = canonical_fields(activity)
        counts[category] += 1

    for key, group in groups.items():
        group["category"] = min(
            categories[key].items(), key=lambda item: (-item[1], item[0])
        )[0]

    return groups


TREND_PERIODS = {"week": 8, "month": 8, "year": 5}
MAX_PERIOD_BEHAVIORS = 100


def period_start_of(period_type: str, day: date) -> date:
    if period_type == "week":
        return day - timedelta(days=day.weekday())
    if period_type == "month":
        return day.replace(day=1)
    return date(day.year, 1, 1)


def shift_period(period_type: str, start: date, delta: int) -> date:
    if period_type == "week":
        return start + timedelta(weeks=delta)
    if period_type == "month":
        index = start.year * 12 + (start.month - 1) + delta
        return date(index // 12, index % 12 + 1, 1)
    return date(start.year + delta, 1, 1)


def period_bounds(period_type: str, anchor: date) -> tuple[date, date, date, date]:
    """返回 (start, end, previous_start, previous_end)，end 为闭区间。"""
    start = period_start_of(period_type, anchor)
    if period_type == "week":
        end = start + timedelta(days=6)
    elif period_type == "month":
        end = shift_period("month", start, 1) - timedelta(days=1)
    else:
        end = date(start.year, 12, 31)
    previous_start = shift_period(period_type, start, -1)
    previous_end = start - timedelta(days=1)
    return start, end, previous_start, previous_end


def trend_period_starts(period_type: str, start: date) -> list[date]:
    count = TREND_PERIODS[period_type]
    return [
        shift_period(period_type, start, -offset) for offset in range(count - 1, -1, -1)
    ]


def date_range_utc(
    start_date: date, end_date: date, timezone_name: str
) -> tuple[datetime, datetime]:
    """日期闭区间 → UTC 半开区间。"""
    start = day_bounds_utc(start_date, timezone_name)[0]
    end = day_bounds_utc(end_date + timedelta(days=1), timezone_name)[0]
    return start, end


def _mood_average(activities: list[Activity]) -> float | None:
    moods = [item.mood_score for item in activities if item.mood_score is not None]
    return round(mean(moods), 2) if moods else None


def _did_totals(activities: list[Activity]) -> tuple[int, int]:
    did = [item for item in activities if item.behavior_kind == "did"]
    return len(did), sum(item.duration_minutes or 0 for item in did)


def category_totals(activities: list[Activity]) -> list[dict]:
    """按规范分类聚合 did 的次数/时长，用于时间去向图。"""
    counts: Counter[str] = Counter()
    durations: dict[str, int] = defaultdict(int)
    for item in activities:
        if item.behavior_kind != "did":
            continue
        _, category = canonical_fields(item)
        counts[category] += 1
        durations[category] += item.duration_minutes or 0
    ordered = sorted(counts, key=lambda name: (-durations[name], -counts[name], name))
    return [
        {
            "category": category,
            "count": counts[category],
            "duration_minutes": durations[category],
        }
        for category in ordered
    ]


def missing_duration_count(activities: list[Activity]) -> int:
    """did 中没写时长的条数；did_not 天然没有时长，不计入。"""
    return sum(
        1
        for item in activities
        if item.behavior_kind == "did" and item.duration_minutes is None
    )


def aggregate(activities: list[Activity]) -> dict:
    did = [item for item in activities if item.behavior_kind == "did"]
    not_done = [item for item in activities if item.behavior_kind == "did_not"]

    categories = category_totals(activities)

    mood_average = _mood_average(activities)

    self_control = [item for item in not_done if item.valence == "positive"]
    missed = [item for item in not_done if item.valence == "negative"]
    denominator = len(self_control) + len(missed)
    self_control_rate = round(len(self_control) / denominator, 4) if denominator else None

    comparison: dict[str, dict] = defaultdict(lambda: {"did": 0, "did_not": 0})
    for item in activities:
        key, _ = canonical_fields(item)
        if key:
            kind = "did" if item.behavior_kind == "did" else "did_not"
            comparison[key][kind] += 1
    behavior_comparison = [
        {
            "behavior_key": key,
            "did_count": value["did"],
            "did_not_count": value["did_not"],
        }
        for key, value in sorted(comparison.items())
    ]

    tags = Counter(tag for item in did for tag in (item.tags or []))
    top_tags = [
        {"tag": tag, "count": count}
        for tag, count in sorted(tags.items(), key=lambda pair: (-pair[1], pair[0]))[:5]
    ]

    valence = Counter(item.valence for item in activities if item.valence)
    return {
        "categories": categories,
        "mood_average": mood_average,
        "self_control_count": len(self_control),
        "missed_count": len(missed),
        "self_control_rate": self_control_rate,
        "behavior_comparison": behavior_comparison,
        "top_tags": top_tags,
        "valence": {
            "positive": valence.get("positive", 0),
            "neutral": valence.get("neutral", 0),
            "negative": valence.get("negative", 0),
        },
    }


def day_window_stats(
    activities: list[Activity], user: User, day: date
) -> dict | None:
    """按用户设置的每日窗口统计；未设置窗口时返回 None。"""
    if user.day_window_start is None or user.day_window_end is None:
        return None
    tz = ZoneInfo(user.timezone)
    window_start = datetime.combine(day, user.day_window_start).replace(tzinfo=tz)
    window_end = datetime.combine(day, user.day_window_end).replace(tzinfo=tz)
    total_minutes = int((window_end - window_start).total_seconds() // 60)
    if total_minutes <= 0:
        return None

    categories: dict[str, dict] = {}
    recorded = 0
    unknown = 0
    outside = 0
    for activity in activities:
        if activity.behavior_kind != "did" or not activity.duration_minutes:
            continue
        if activity.time_precision in ("day", "unknown"):
            unknown += 1
            continue
        start = activity.occurred_at.astimezone(tz)
        end = start + timedelta(minutes=activity.duration_minutes)
        if end <= window_start or start >= window_end:
            outside += 1
            continue
        overlap_start = max(start, window_start)
        overlap_end = min(end, window_end)
        minutes = int((overlap_end - overlap_start).total_seconds() // 60)
        if minutes <= 0:
            outside += 1
            continue
        _, category = canonical_fields(activity)
        bucket = categories.get(category)
        if bucket is None:
            bucket = categories[category] = {"category": category, "count": 0, "duration_minutes": 0}
        bucket["count"] += 1
        bucket["duration_minutes"] += minutes
        recorded += minutes

    overlapping = recorded > total_minutes
    return {
        "enabled": True,
        "start": user.day_window_start.strftime("%H:%M"),
        "end": user.day_window_end.strftime("%H:%M"),
        "total_minutes": total_minutes,
        "recorded_minutes": recorded,
        "unrecorded_minutes": max(0, total_minutes - recorded),
        "overlapping": overlapping,
        "unknown_time_count": unknown,
        "outside_count": outside,
        "categories": sorted(
            categories.values(),
            key=lambda item: (-item["duration_minutes"], item["category"]),
        ),
    }


def day_summary(activities: list[Activity]) -> dict:
    did_count, total_duration = _did_totals(activities)
    return {
        "date": None,
        "did_count": did_count,
        "did_not_count": sum(1 for item in activities if item.behavior_kind == "did_not"),
        "total_duration_minutes": total_duration,
        "missing_duration_count": missing_duration_count(activities),
        **aggregate(activities),
    }


def daily_buckets(
    activities: list[Activity], start: date, end: date, timezone_name: str
) -> list[dict]:
    buckets: dict[date, list[Activity]] = defaultdict(list)
    for item in activities:
        buckets[local_date(item.occurred_at, timezone_name)].append(item)

    days: list[dict] = []
    cursor = start
    while cursor < end:
        items = buckets.get(cursor, [])
        did_count, total_duration = _did_totals(items)
        days.append(
            {
                "date": cursor,
                "did_count": did_count,
                "did_not_count": sum(
                    1 for item in items if item.behavior_kind == "did_not"
                ),
                "total_duration_minutes": total_duration,
                "mood_average": _mood_average(items),
                "is_active": did_count > 0,
            }
        )
        cursor += timedelta(days=1)
    return days


def period_summary(activities: list[Activity]) -> dict:
    did_count, total_duration = _did_totals(activities)
    self_control = [
        item
        for item in activities
        if item.behavior_kind == "did_not" and item.valence == "positive"
    ]
    missed = [
        item
        for item in activities
        if item.behavior_kind == "did_not" and item.valence == "negative"
    ]
    denominator = len(self_control) + len(missed)
    return {
        "did_count": did_count,
        "did_not_count": sum(1 for item in activities if item.behavior_kind == "did_not"),
        "total_duration_minutes": total_duration,
        "mood_average": _mood_average(activities),
        "self_control_count": len(self_control),
        "missed_count": len(missed),
        "self_control_rate": round(len(self_control) / denominator, 4) if denominator else None,
        "missing_duration_count": missing_duration_count(activities),
    }


async def fetch_activities(
    session: AsyncSession,
    user: User,
    start: datetime,
    end: datetime,
    *,
    with_entry: bool = False,
) -> list[Activity]:
    statement = (
        select(Activity)
        .join(Entry, Entry.id == Activity.entry_id)
        .where(
            Activity.user_id == user.id,
            Activity.deleted_at.is_(None),
            Entry.deleted_at.is_(None),
            Activity.occurred_at >= start,
            Activity.occurred_at < end,
        )
        .order_by(Activity.occurred_at.asc(), Activity.id.asc())
    )
    if with_entry:
        statement = statement.options(selectinload(Activity.entry))
    return list(await session.scalars(statement))


def day_bounds_for(day: date, timezone_name: str) -> tuple[datetime, datetime]:
    return day_bounds_utc(day, timezone_name)


def week_bounds(week_start: date, timezone_name: str) -> tuple[datetime, datetime]:
    return day_bounds_utc(week_start, timezone_name)[0], day_bounds_utc(
        week_start + timedelta(days=7), timezone_name
    )[0]


def month_bounds(month: str, timezone_name: str) -> tuple[datetime, datetime, date, date]:
    year_text, month_text = month.split("-")
    year, month_number = int(year_text), int(month_text)
    start_date = date(year, month_number, 1)
    if month_number == 12:
        end_date = date(year + 1, 1, 1)
    else:
        end_date = date(year, month_number + 1, 1)
    return (
        day_bounds_utc(start_date, timezone_name)[0],
        day_bounds_utc(end_date, timezone_name)[0],
        start_date,
        end_date,
    )
