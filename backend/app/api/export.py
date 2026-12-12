from datetime import datetime, timezone

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user
from app.db import get_session
from app.models.activity import Activity
from app.models.entry import Entry
from app.models.habit import EnvironmentItem, Habit, HabitLog
from app.models.summary import Summary
from app.models.usage import AppUsageDaily, DeviceDaily
from app.models.user import User

router = APIRouter(tags=["export"])


def _activity_out(item: Activity) -> dict:
    return {
        "id": str(item.id),
        "occurred_at": item.occurred_at.isoformat(),
        "title": item.title,
        "category": item.category,
        "behavior_kind": item.behavior_kind,
        "behavior_key": item.behavior_key,
        "duration_minutes": item.duration_minutes,
        "tags": item.tags,
        "components": item.components,
        "outcomes": item.outcomes,
        "intensity": item.intensity,
        "mood_score": item.mood_score,
        "mood_label": item.mood_label,
        "valence": item.valence,
        "source": item.source,
    }


@router.get("/export")
async def export_data(
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> dict:
    """导出当前用户的全部数据；软删除的条目与活动不导出。"""
    entries = (
        await session.scalars(
            select(Entry).where(Entry.user_id == user.id, Entry.deleted_at.is_(None))
        )
    ).all()
    activities = (
        await session.scalars(
            select(Activity).where(Activity.user_id == user.id, Activity.deleted_at.is_(None))
        )
    ).all()
    summaries = (await session.scalars(select(Summary).where(Summary.user_id == user.id))).all()
    devices = (
        await session.scalars(select(DeviceDaily).where(DeviceDaily.user_id == user.id))
    ).all()
    usage_apps = (
        await session.scalars(
            select(AppUsageDaily).where(AppUsageDaily.user_id == user.id)
        )
    ).all()
    habits = (await session.scalars(select(Habit).where(Habit.user_id == user.id))).all()
    habit_logs = (
        await session.scalars(select(HabitLog).where(HabitLog.user_id == user.id))
    ).all()
    environment = (
        await session.scalars(
            select(EnvironmentItem).where(EnvironmentItem.user_id == user.id)
        )
    ).all()

    activity_map: dict[str, list[dict]] = {}
    for item in activities:
        activity_map.setdefault(str(item.entry_id), []).append(_activity_out(item))

    return {
        "exported_at": datetime.now(timezone.utc).isoformat(),
        "user": {"id": str(user.id), "email": user.email, "timezone": user.timezone},
        "entries": [
            {
                "id": str(entry.id),
                "raw_text": entry.raw_text,
                "input_at": entry.input_at.isoformat(),
                "status": entry.status,
                "activities": activity_map.get(str(entry.id), []),
            }
            for entry in entries
        ],
        "summaries": [
            {
                "period_type": item.period_type,
                "period_start": item.period_start.isoformat(),
                "content": item.content,
                "generated_at": item.generated_at.isoformat(),
            }
            for item in summaries
        ],
        "usage": {
            "devices": [
                {
                    "date": item.usage_date.isoformat(),
                    "unlock_count": item.unlock_count,
                    "screen_on_minutes": item.screen_on_minutes,
                    "first_unlock_at": item.first_unlock_at.isoformat()
                    if item.first_unlock_at
                    else None,
                }
                for item in devices
            ],
            "apps": [
                {
                    "date": item.usage_date.isoformat(),
                    "package": item.package_name,
                    "label": item.app_label,
                    "category": item.app_category,
                    "foreground_minutes": item.foreground_minutes,
                    "launch_count": item.launch_count,
                }
                for item in usage_apps
            ],
        },
        "habits": {
            "items": [
                {
                    "id": str(item.id),
                    "name": item.name,
                    "kind": item.kind,
                    "scene": item.scene,
                    "cue": item.cue,
                    "two_minute_version": item.two_minute_version,
                    "mantra": item.mantra,
                    "stack_after": item.stack_after,
                    "active": item.active,
                }
                for item in habits
            ],
            "logs": [
                {
                    "date": item.log_date.isoformat(),
                    "habit_id": str(item.habit_id),
                    "status": item.status,
                    "minutes": item.minutes,
                    "source": item.source,
                }
                for item in habit_logs
            ],
            "environment": [
                {
                    "label": item.label,
                    "configured_at": item.configured_at.isoformat()
                    if item.configured_at
                    else None,
                }
                for item in environment
            ],
        },
    }
