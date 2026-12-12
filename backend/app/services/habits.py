import uuid
from datetime import date, datetime, time, timedelta, timezone
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.activity import Activity
from app.models.entry import Entry
from app.models.habit import (
    EnvironmentCheck,
    EnvironmentItem,
    EnvironmentReview,
    Habit,
    HabitLog,
    UrgeLog,
)
from app.models.plan import DailyPlan
from app.models.user import User
from app.schemas.habit import (
    EnvironmentItemOut,
    HabitCreate,
    HabitLogIn,
    HabitOut,
    HabitOverviewOut,
    HabitSummary,
    HabitUpdate,
    TodayUsage,
    UrgeLogIn,
    VotesBreakdown,
    WeekReview,
)
from app.services import usage as usage_service

DEFAULT_HABITS = [
    ("2 分钟壶铃", "good", "下班回家坐到沙发", "做 2 分钟壶铃", "commute_home", 0),
    ("读一页书", "good", "睡前", "读一页", "before_sleep", 1),
    ("手机放客厅", "good", "到家", "把手机放到客厅", "commute_home", 2),
    ("卡住时把手机放抽屉", "good", "工作卡住", "手机放抽屉，写下下一句", "work_block", 3),
    ("午休站起来", "good", "午休", "站起来接水或走一圈", "lunch", 4),
    ("刷短视频", "bad", "无聊/躺床", "先等 10 秒", "anytime", 5),
]
DEFAULT_ENVIRONMENT = [
    "手机放客厅/另一个房间",
    "关闭短视频通知",
    "短视频 App 移出首屏",
    "书/壶铃放在眼前",
    "开灰度模式",
]
STATUS_PRIORITY = {"skipped": 1, "two_minute": 2, "continued": 3}


def _local_today(user: User) -> date:
    return datetime.now(ZoneInfo(user.timezone)).date()


def _week_start(day: date) -> date:
    return day - timedelta(days=day.weekday())


def _to_habit_out(habit: Habit, log: HabitLog | None) -> HabitOut:
    return HabitOut(
        id=habit.id,
        name=habit.name,
        kind=habit.kind,
        cue=habit.cue,
        two_minute_version=habit.two_minute_version,
        stack_after=habit.stack_after,
        mantra=habit.mantra,
        active=habit.active,
        scene=habit.scene,
        sort_order=habit.sort_order,
        today_status=log.status if log else None,
        today_minutes=log.minutes if log else None,
    )


async def ensure_defaults(session: AsyncSession, user: User) -> None:
    habits = list(
        await session.scalars(select(Habit).where(Habit.user_id == user.id).limit(1))
    )
    if not habits:
        for name, kind, cue, two_minute, scene, sort_order in DEFAULT_HABITS:
            session.add(
                Habit(
                    user_id=user.id,
                    name=name,
                    kind=kind,
                    cue=cue,
                    two_minute_version=two_minute,
                    scene=scene,
                    sort_order=sort_order,
                )
            )
    items = list(
        await session.scalars(
            select(EnvironmentItem).where(EnvironmentItem.user_id == user.id).limit(1)
        )
    )
    if not items:
        for index, label in enumerate(DEFAULT_ENVIRONMENT):
            session.add(
                EnvironmentItem(user_id=user.id, label=label, sort_order=index)
            )
    await session.commit()


async def overview(
    session: AsyncSession, user: User, day: date | None = None
) -> HabitOverviewOut:
    await ensure_defaults(session, user)
    target = day or _local_today(user)
    week_start = _week_start(target)
    tz = ZoneInfo(user.timezone)

    habits = list(
        await session.scalars(
            select(Habit)
            .where(Habit.user_id == user.id, Habit.active.is_(True))
            .order_by(Habit.scene, Habit.sort_order, Habit.created_at)
        )
    )
    logs = list(
        await session.scalars(
            select(HabitLog)
            .where(HabitLog.user_id == user.id, HabitLog.log_date == target)
            .order_by(HabitLog.created_at.desc())
        )
    )
    latest: dict[uuid.UUID, HabitLog] = {}
    for log in logs:
        latest.setdefault(log.habit_id, log)

    items = list(
        await session.scalars(
            select(EnvironmentItem)
            .where(
                EnvironmentItem.user_id == user.id,
                EnvironmentItem.active.is_(True),
            )
            .order_by(EnvironmentItem.sort_order, EnvironmentItem.created_at)
        )
    )
    week_configured = [
        item
        for item in items
        if item.configured_at is not None
        and item.configured_at.astimezone(tz).date() >= week_start
    ]
    week_review = await session.scalar(
        select(EnvironmentReview).where(
            EnvironmentReview.user_id == user.id,
            EnvironmentReview.week_start == week_start,
        )
    )

    week_logs = list(
        await session.scalars(
            select(HabitLog).where(
                HabitLog.user_id == user.id,
                HabitLog.log_date >= week_start,
                HabitLog.log_date <= target,
            )
        )
    )
    habits_by_id = {habit.id: habit for habit in habits}
    habit_votes = len(
        {
            log.habit_id
            for log in week_logs
            if log.status in ("two_minute", "continued")
            and habits_by_id.get(log.habit_id) is not None
            and habits_by_id[log.habit_id].kind == "good"
        }
    )
    week_urges = list(
        await session.scalars(
            select(UrgeLog).where(
                UrgeLog.user_id == user.id,
                UrgeLog.occurred_at
                >= datetime.combine(week_start, time.min, tzinfo=tz),
                UrgeLog.occurred_at
                <= datetime.combine(target, time.max, tzinfo=tz),
            )
        )
    )
    urge_votes = len(
        {
            urge.occurred_at.astimezone(tz).date()
            for urge in week_urges
            if urge.resisted
        }
    )
    environment_votes = len(week_configured) + (1 if week_review else 0)
    plan_votes = len(
        list(
            await session.scalars(
                select(DailyPlan).where(
                    DailyPlan.user_id == user.id,
                    DailyPlan.plan_date >= week_start,
                    DailyPlan.plan_date <= target,
                    DailyPlan.status == "done",
                )
            )
        )
    )
    breakdown = VotesBreakdown(
        habits=habit_votes,
        urges=urge_votes,
        environment=environment_votes,
        plans=plan_votes,
    )
    votes = habit_votes + urge_votes + environment_votes + plan_votes

    today_urges = [
        urge
        for urge in week_urges
        if urge.occurred_at.astimezone(tz).date() == target
    ]
    today_logs = [
        log for log in logs if log.status in ("two_minute", "continued")
    ]
    usage = await usage_service.day_summary(session, user, target)

    return HabitOverviewOut(
        date=target,
        identity_statement=user.identity_statement,
        votes=votes,
        votes_breakdown=breakdown,
        today_usage=TodayUsage(
            synced=usage.synced,
            short_video_minutes=usage.short_video_minutes,
            unlock_count=usage.unlock_count,
        ),
        two_minute_count=len(today_logs),
        urge_count=len(today_urges),
        resisted_count=len([urge for urge in today_urges if urge.resisted]),
        habits=[_to_habit_out(habit, latest.get(habit.id)) for habit in habits],
        environment=[
            EnvironmentItemOut(
                id=item.id,
                label=item.label,
                done=item.configured_at is not None,
                configured=item.configured_at is not None,
                configured_at=item.configured_at,
            )
            for item in items
        ],
        week_review=WeekReview(
            done=week_review is not None,
            item_id=week_review.item_id if week_review else None,
            note=week_review.note if week_review else None,
        ),
    )


async def create_habit(session: AsyncSession, user: User, payload: HabitCreate) -> Habit:
    habit = Habit(user_id=user.id, **payload.model_dump())
    session.add(habit)
    await session.commit()
    await session.refresh(habit)
    return habit


async def get_habit(session: AsyncSession, user: User, habit_id: uuid.UUID) -> Habit | None:
    return await session.scalar(
        select(Habit).where(Habit.id == habit_id, Habit.user_id == user.id)
    )


async def update_habit(
    session: AsyncSession, user: User, habit_id: uuid.UUID, payload: HabitUpdate
) -> Habit | None:
    habit = await get_habit(session, user, habit_id)
    if habit is None:
        return None
    for key, value in payload.model_dump(exclude_unset=True).items():
        setattr(habit, key, value)
    await session.commit()
    await session.refresh(habit)
    return habit


def _category_for_habit(name: str) -> str:
    if any(token in name for token in ("壶铃", "运动", "跑步", "健身", "走")):
        return "运动"
    if any(token in name for token in ("读", "书", "学习")):
        return "学习"
    if any(token in name for token in ("手机", "客厅", "抽屉")):
        return "生活"
    return "其他"


def _time_of_day(hour: int) -> str:
    if 5 <= hour < 12:
        return "morning"
    if 12 <= hour < 18:
        return "afternoon"
    if 18 <= hour < 23:
        return "evening"
    return "night"


async def _write_habit_activity(
    session: AsyncSession, user: User, habit: Habit, log: HabitLog, minutes: int
) -> None:
    request_id = f"habit:{log.id}"
    existing = await session.scalar(
        select(Entry).where(
            Entry.user_id == user.id,
            Entry.request_id == request_id,
            Entry.deleted_at.is_(None),
        )
    )
    if existing is not None:
        return
    now = datetime.now(timezone.utc)
    label = (habit.two_minute_version or habit.name)[:40]
    entry = Entry(
        user_id=user.id,
        raw_text=f"两分钟启动：{label}",
        request_id=request_id,
        input_at=now,
        client_tz=user.timezone,
        status="parsed",
        llm_model=None,
        prompt_version="habit",
        parsed_at=now,
    )
    session.add(entry)
    await session.flush()
    local = now.astimezone(ZoneInfo(user.timezone))
    session.add(
        Activity(
            entry_id=entry.id,
            user_id=user.id,
            habit_id=habit.id,
            occurred_at=now,
            time_precision="minute",
            time_of_day=_time_of_day(local.hour),
            title=label,
            behavior_kind="did",
            behavior_key=habit.name[:20],
            category=_category_for_habit(habit.name),
            tags=[],
            detail=None,
            duration_minutes=minutes,
            components=[],
            outcomes=[],
            intensity="low",
            mood_score=0,
            mood_label="neutral",
            valence="positive",
            source="habit",
            prompt_version="habit",
        )
    )
    await session.commit()


async def log_habit(
    session: AsyncSession,
    user: User,
    habit_id: uuid.UUID,
    payload: HabitLogIn,
    day: date | None = None,
) -> tuple[HabitLog, str, int | None] | None:
    habit = await get_habit(session, user, habit_id)
    if habit is None:
        return None
    target = day or _local_today(user)
    requested_minutes = payload.minutes or (2 if payload.status != "skipped" else None)
    log = await session.scalar(
        select(HabitLog).where(
            HabitLog.habit_id == habit.id, HabitLog.log_date == target
        )
    )
    changed = False
    if log is None:
        log = HabitLog(
            user_id=user.id,
            habit_id=habit.id,
            log_date=target,
            status=payload.status,
            minutes=requested_minutes,
            source=payload.source,
        )
        session.add(log)
        changed = True
    else:
        old_priority = STATUS_PRIORITY.get(log.status, 0)
        new_priority = STATUS_PRIORITY.get(payload.status, 0)
        if new_priority > old_priority:
            log.status = payload.status
            changed = True
        old_minutes = log.minutes or 0
        new_minutes = max(old_minutes, requested_minutes or 0)
        if new_minutes != old_minutes:
            log.minutes = new_minutes
        log.source = payload.source
    await session.commit()
    await session.refresh(log)
    if log.status in ("two_minute", "continued") and changed:
        await _write_habit_activity(session, user, habit, log, log.minutes or 2)
    return log, log.status, log.minutes


async def log_urge(session: AsyncSession, user: User, payload: UrgeLogIn) -> UrgeLog:
    resisted = payload.resisted and payload.action == "substitute"
    urge = UrgeLog(
        user_id=user.id,
        occurred_at=datetime.now(timezone.utc),
        trigger=payload.trigger,
        action=payload.action,
        resisted=resisted,
    )
    session.add(urge)
    await session.commit()
    await session.refresh(urge)
    return urge


async def check_environment(
    session: AsyncSession,
    user: User,
    item_id: uuid.UUID,
    done: bool,
    day: date | None = None,
) -> EnvironmentItem | None:
    item = await session.scalar(
        select(EnvironmentItem).where(
            EnvironmentItem.id == item_id, EnvironmentItem.user_id == user.id
        )
    )
    if item is None:
        return None
    target = day or _local_today(user)
    check = await session.scalar(
        select(EnvironmentCheck).where(
            EnvironmentCheck.user_id == user.id,
            EnvironmentCheck.item_id == item.id,
            EnvironmentCheck.check_date == target,
        )
    )
    if check is None:
        session.add(
            EnvironmentCheck(
                user_id=user.id, item_id=item.id, check_date=target, done=done
            )
        )
    else:
        check.done = done
    await session.commit()
    return item


async def configure_environment(
    session: AsyncSession, user: User, item_id: uuid.UUID, configured: bool
) -> EnvironmentItem | None:
    item = await session.scalar(
        select(EnvironmentItem).where(
            EnvironmentItem.id == item_id, EnvironmentItem.user_id == user.id
        )
    )
    if item is None:
        return None
    item.configured_at = datetime.now(timezone.utc) if configured else None
    await session.commit()
    await session.refresh(item)
    return item


async def review_environment(
    session: AsyncSession,
    user: User,
    item_id: uuid.UUID | None,
    note: str | None,
    day: date | None = None,
) -> EnvironmentReview:
    target = day or _local_today(user)
    week_start = _week_start(target)
    review = await session.scalar(
        select(EnvironmentReview).where(
            EnvironmentReview.user_id == user.id,
            EnvironmentReview.week_start == week_start,
        )
    )
    if review is None:
        review = EnvironmentReview(
            user_id=user.id,
            week_start=week_start,
            item_id=item_id,
            note=note,
        )
        session.add(review)
    else:
        review.item_id = item_id
        review.note = note
    await session.commit()
    await session.refresh(review)
    return review


async def summary(session: AsyncSession, user: User, start: date, end: date) -> HabitSummary:
    logs = list(
        await session.scalars(
            select(HabitLog).where(
                HabitLog.user_id == user.id,
                HabitLog.log_date >= start,
                HabitLog.log_date <= end,
            )
        )
    )
    urges = list(
        await session.scalars(
            select(UrgeLog).where(
                UrgeLog.user_id == user.id,
                UrgeLog.occurred_at
                >= datetime.combine(start, time.min, tzinfo=ZoneInfo(user.timezone)),
                UrgeLog.occurred_at
                <= datetime.combine(end, time.max, tzinfo=ZoneInfo(user.timezone)),
            )
        )
    )
    items = list(
        await session.scalars(
            select(EnvironmentItem).where(
                EnvironmentItem.user_id == user.id,
                EnvironmentItem.active.is_(True),
            )
        )
    )
    configured = [item for item in items if item.configured_at is not None]
    reviews = list(
        await session.scalars(
            select(EnvironmentReview).where(
                EnvironmentReview.user_id == user.id,
                EnvironmentReview.week_start >= start,
                EnvironmentReview.week_start <= end,
            )
        )
    )
    plans_done = list(
        await session.scalars(
            select(DailyPlan).where(
                DailyPlan.user_id == user.id,
                DailyPlan.plan_date >= start,
                DailyPlan.plan_date <= end,
                DailyPlan.status == "done",
            )
        )
    )
    usage_summary = await usage_service.range_summary(session, user, start, end)
    recorded_rows = list(
        await session.scalars(
            select(Activity).where(
                Activity.user_id == user.id,
                Activity.deleted_at.is_(None),
                Activity.behavior_kind == "did",
                Activity.behavior_key == "刷视频",
                Activity.occurred_at >= datetime.combine(
                    start, time.min, tzinfo=ZoneInfo(user.timezone)
                ),
                Activity.occurred_at
                <= datetime.combine(end, time.max, tzinfo=ZoneInfo(user.timezone)),
            )
        )
    )
    recorded_video = sum(item.duration_minutes or 0 for item in recorded_rows)
    two_minute = [
        log for log in logs if log.status in ("two_minute", "continued")
    ]
    resisted = [urge for urge in urges if urge.resisted]
    return HabitSummary(
        identity_statement=user.identity_statement,
        votes=len(two_minute) + len(resisted) + len(configured) + len(reviews) + len(plans_done),
        two_minute_count=len(two_minute),
        urge_count=len(urges),
        resisted_count=len(resisted),
        environment_completed=len(configured),
        environment_total=len(items),
        short_video_minutes=usage_summary.total_short_video_minutes,
        unlock_count=usage_summary.total_unlock_count,
        plan_done_count=len(plans_done),
        recorded_video_minutes=recorded_video,
    )
