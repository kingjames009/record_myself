import uuid
from datetime import date, datetime, time, timedelta, timezone
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.habit import (
    EnvironmentCheck,
    EnvironmentItem,
    Habit,
    HabitLog,
    UrgeLog,
)
from app.models.user import User
from app.schemas.habit import (
    EnvironmentItemOut,
    HabitCreate,
    HabitLogIn,
    HabitOut,
    HabitOverviewOut,
    HabitSummary,
    HabitUpdate,
    UrgeLogIn,
)

DEFAULT_HABITS = [
    ("2 分钟壶铃", "good", "下班回家坐到沙发", "做 2 分钟壶铃"),
    ("读一页书", "good", "睡前", "读一页"),
    ("手机放客厅", "good", "到家", "把手机放到客厅"),
    ("刷短视频", "bad", "无聊/躺床", "先等 10 秒"),
]
DEFAULT_ENVIRONMENT = [
    "手机放客厅/另一个房间",
    "关闭短视频通知",
    "短视频 App 移出首屏",
    "书/壶铃放在眼前",
    "开灰度模式",
]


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
        today_status=log.status if log else None,
        today_minutes=log.minutes if log else None,
    )


async def ensure_defaults(session: AsyncSession, user: User) -> None:
    habits = list(
        await session.scalars(
            select(Habit).where(Habit.user_id == user.id).limit(1)
        )
    )
    if not habits:
        for name, kind, cue, two_minute in DEFAULT_HABITS:
            session.add(
                Habit(
                    user_id=user.id,
                    name=name,
                    kind=kind,
                    cue=cue,
                    two_minute_version=two_minute,
                )
            )
    items = list(
        await session.scalars(
            select(EnvironmentItem)
            .where(EnvironmentItem.user_id == user.id)
            .limit(1)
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

    habits = list(
        await session.scalars(
            select(Habit)
            .where(Habit.user_id == user.id, Habit.active.is_(True))
            .order_by(Habit.kind.desc(), Habit.created_at)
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
    checks = list(
        await session.scalars(
            select(EnvironmentCheck).where(
                EnvironmentCheck.user_id == user.id,
                EnvironmentCheck.check_date == target,
            )
        )
    )
    done = {check.item_id for check in checks if check.done}

    week_start = _week_start(target)
    week_logs = list(
        await session.scalars(
            select(HabitLog).where(
                HabitLog.user_id == user.id,
                HabitLog.log_date >= week_start,
                HabitLog.log_date <= target,
            )
        )
    )
    week_urges = list(
        await session.scalars(
            select(UrgeLog).where(
                UrgeLog.user_id == user.id,
                UrgeLog.occurred_at >= datetime.combine(
                    week_start, time.min, tzinfo=ZoneInfo(user.timezone)
                ),
                UrgeLog.occurred_at
                <= datetime.combine(target, time.max, tzinfo=ZoneInfo(user.timezone)),
            )
        )
    )
    week_checks = list(
        await session.scalars(
            select(EnvironmentCheck).where(
                EnvironmentCheck.user_id == user.id,
                EnvironmentCheck.check_date >= week_start,
                EnvironmentCheck.check_date <= target,
                EnvironmentCheck.done.is_(True),
            )
        )
    )
    today_urges = [u for u in week_urges if u.occurred_at.astimezone(ZoneInfo(user.timezone)).date() == target]
    today_two_minute = [
        log for log in logs if log.status in ("two_minute", "continued")
    ]
    votes = (
        len([log for log in week_logs if log.status in ("two_minute", "continued")])
        + len([u for u in week_urges if u.resisted])
        + len(week_checks)
    )

    return HabitOverviewOut(
        date=target,
        identity_statement=user.identity_statement,
        votes=votes,
        two_minute_count=len(today_two_minute),
        urge_count=len(today_urges),
        resisted_count=len([u for u in today_urges if u.resisted]),
        habits=[_to_habit_out(habit, latest.get(habit.id)) for habit in habits],
        environment=[
            EnvironmentItemOut(id=item.id, label=item.label, done=item.id in done)
            for item in items
        ],
    )


async def create_habit(
    session: AsyncSession, user: User, payload: HabitCreate
) -> Habit:
    habit = Habit(user_id=user.id, **payload.model_dump())
    session.add(habit)
    await session.commit()
    await session.refresh(habit)
    return habit


async def get_habit(
    session: AsyncSession, user: User, habit_id: uuid.UUID
) -> Habit | None:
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


async def log_habit(
    session: AsyncSession,
    user: User,
    habit_id: uuid.UUID,
    payload: HabitLogIn,
    day: date | None = None,
) -> HabitLog | None:
    habit = await get_habit(session, user, habit_id)
    if habit is None:
        return None
    log = HabitLog(
        user_id=user.id,
        habit_id=habit.id,
        log_date=day or _local_today(user),
        status=payload.status,
        minutes=payload.minutes,
    )
    session.add(log)
    await session.commit()
    await session.refresh(log)
    return log


async def log_urge(
    session: AsyncSession, user: User, payload: UrgeLogIn
) -> UrgeLog:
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
            EnvironmentItem.id == item_id,
            EnvironmentItem.user_id == user.id,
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
        check = EnvironmentCheck(
            user_id=user.id,
            item_id=item.id,
            check_date=target,
            done=done,
        )
        session.add(check)
    else:
        check.done = done
    await session.commit()
    return item


async def summary(
    session: AsyncSession, user: User, start: date, end: date
) -> HabitSummary:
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
                UrgeLog.occurred_at >= datetime.combine(
                    start, time.min, tzinfo=ZoneInfo(user.timezone)
                ),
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
    checks = list(
        await session.scalars(
            select(EnvironmentCheck).where(
                EnvironmentCheck.user_id == user.id,
                EnvironmentCheck.check_date >= start,
                EnvironmentCheck.check_date <= end,
                EnvironmentCheck.done.is_(True),
            )
        )
    )
    two_minute = [
        log for log in logs if log.status in ("two_minute", "continued")
    ]
    resisted = [urge for urge in urges if urge.resisted]
    return HabitSummary(
        identity_statement=user.identity_statement,
        votes=len(two_minute) + len(resisted) + len(checks),
        two_minute_count=len(two_minute),
        urge_count=len(urges),
        resisted_count=len(resisted),
        environment_completed=len(checks),
        environment_total=len(items) * max(1, (end - start).days + 1),
    )
