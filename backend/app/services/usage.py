import logging
from datetime import date, datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.activity import Activity
from app.models.usage import AppUsageDaily, DeviceDaily
from app.models.user import User
from app.schemas.usage import (
    UsageAppOut,
    UsageDayOut,
    UsageRangeDay,
    UsageRangeOut,
    UsageSyncIn,
)
from app.services.daytime import day_bounds_utc

logger = logging.getLogger(__name__)

PACKAGE_CATEGORY = {
    "com.ss.android.ugc.aweme": "short_video",
    "com.ss.android.ugc.aweme.lite": "short_video",
    "com.ss.android.ugc.live": "short_video",
    "com.smile.gifmaker": "short_video",
    "com.kuaishou.nebula": "short_video",
    "com.google.android.youtube": "short_video",
    "tv.danmaku.bili": "short_video",
    "com.xingin.xhs": "short_video",
    "com.zhiliaoapp.musically": "short_video",
    "com.tencent.mm": "social",
    "com.tencent.mobileqq": "social",
    "com.sina.weibo": "social",
    "com.duolingo": "learning",
    "com.youdao.dict": "learning",
    "com.android.chrome": "tool",
    "com.microsoft.emmx": "tool",
}


def category_of(package: str) -> str:
    return PACKAGE_CATEGORY.get(package, "other")


async def upsert_daily(
    session: AsyncSession, user: User, payload: UsageSyncIn
) -> tuple[int, int, datetime]:
    now = datetime.now(timezone.utc)
    if payload.tz != user.timezone:
        logger.warning(
            "usage tz mismatch user=%s user_tz=%s payload_tz=%s",
            user.id,
            user.timezone,
            payload.tz,
        )
    device = await session.scalar(
        select(DeviceDaily).where(
            DeviceDaily.user_id == user.id,
            DeviceDaily.usage_date == payload.date,
        )
    )
    if device is None:
        device = DeviceDaily(user_id=user.id, usage_date=payload.date, synced_at=now)
        session.add(device)
    device.unlock_count = payload.unlock_count
    device.screen_on_minutes = payload.screen_on_minutes
    device.first_unlock_at = payload.first_unlock_at
    device.source = "android"
    device.synced_at = now

    # 同一 app 重复时取最后一条
    incoming: dict[str, object] = {}
    for app in payload.apps:
        incoming[app.package] = app
    packages = list(incoming)
    delete_stmt = select(AppUsageDaily).where(
        AppUsageDaily.user_id == user.id,
        AppUsageDaily.usage_date == payload.date,
    )
    if packages:
        delete_stmt = delete_stmt.where(AppUsageDaily.package_name.notin_(packages))
    for stale in list(await session.scalars(delete_stmt)):
        await session.delete(stale)

    short_video = 0
    for package, app in incoming.items():
        row = await session.scalar(
            select(AppUsageDaily).where(
                AppUsageDaily.user_id == user.id,
                AppUsageDaily.usage_date == payload.date,
                AppUsageDaily.package_name == package,
            )
        )
        if row is None:
            row = AppUsageDaily(
                user_id=user.id,
                usage_date=payload.date,
                package_name=package,
                app_label=app.label,
                app_category=category_of(package),
                foreground_minutes=app.foreground_minutes,
                launch_count=app.launch_count,
                first_used_at=app.first_used_at,
                last_used_at=app.last_used_at,
            )
            session.add(row)
        else:
            row.app_label = app.label
            row.app_category = category_of(package)
            row.foreground_minutes = app.foreground_minutes
            row.launch_count = app.launch_count
            row.first_used_at = app.first_used_at
            row.last_used_at = app.last_used_at
        if row.app_category == "short_video":
            short_video += row.foreground_minutes

    await session.commit()
    return len(incoming), short_video, now


async def _recorded_video_minutes(
    session: AsyncSession, user: User, day: date
) -> int:
    start, end = day_bounds_utc(day, user.timezone)
    activities = await session.scalars(
        select(Activity).where(
            Activity.user_id == user.id,
            Activity.deleted_at.is_(None),
            Activity.behavior_kind == "did",
            Activity.behavior_key == "刷视频",
            Activity.occurred_at >= start,
            Activity.occurred_at < end,
        )
    )
    return sum(item.duration_minutes or 0 for item in activities)


async def day_summary(
    session: AsyncSession, user: User, day: date
) -> UsageDayOut:
    device = await session.scalar(
        select(DeviceDaily).where(
            DeviceDaily.user_id == user.id, DeviceDaily.usage_date == day
        )
    )
    rows = list(
        await session.scalars(
            select(AppUsageDaily)
            .where(
                AppUsageDaily.user_id == user.id,
                AppUsageDaily.usage_date == day,
            )
            .order_by(AppUsageDaily.foreground_minutes.desc())
            .limit(30)
        )
    )
    short_video = sum(
        row.foreground_minutes for row in rows if row.app_category == "short_video"
    )
    total = sum(row.foreground_minutes for row in rows)
    return UsageDayOut(
        date=day,
        synced=device is not None,
        short_video_minutes=short_video,
        total_foreground_minutes=total,
        unlock_count=device.unlock_count if device else 0,
        screen_on_minutes=device.screen_on_minutes if device else None,
        first_unlock_at=device.first_unlock_at if device else None,
        recorded_video_minutes=await _recorded_video_minutes(session, user, day),
        apps=[
            UsageAppOut(
                package=row.package_name,
                label=row.app_label,
                category=row.app_category,
                foreground_minutes=row.foreground_minutes,
                launch_count=row.launch_count,
                last_used_at=row.last_used_at,
            )
            for row in rows
        ],
    )


async def range_summary(
    session: AsyncSession, user: User, start: date, end: date
) -> UsageRangeOut:
    devices = list(
        await session.scalars(
            select(DeviceDaily).where(
                DeviceDaily.user_id == user.id,
                DeviceDaily.usage_date >= start,
                DeviceDaily.usage_date <= end,
            )
        )
    )
    apps = list(
        await session.scalars(
            select(AppUsageDaily).where(
                AppUsageDaily.user_id == user.id,
                AppUsageDaily.usage_date >= start,
                AppUsageDaily.usage_date <= end,
            )
        )
    )
    by_day: dict[date, int] = {}
    for row in apps:
        if row.app_category == "short_video":
            by_day[row.usage_date] = by_day.get(row.usage_date, 0) + row.foreground_minutes
    device_by_day = {row.usage_date: row for row in devices}
    days: list[UsageRangeDay] = []
    cursor = start
    total_short = 0
    total_unlock = 0
    while cursor <= end:
        device = device_by_day.get(cursor)
        minutes = by_day.get(cursor, 0)
        total_short += minutes
        total_unlock += device.unlock_count if device else 0
        days.append(
            UsageRangeDay(
                date=cursor,
                short_video_minutes=minutes,
                unlock_count=device.unlock_count if device else 0,
                synced=device is not None,
            )
        )
        cursor += timedelta(days=1)
    return UsageRangeOut(
        start=start,
        end=end,
        days=days,
        total_short_video_minutes=total_short,
        average_short_video_minutes=round(total_short / max(1, len(days)), 1),
        total_unlock_count=total_unlock,
    )
