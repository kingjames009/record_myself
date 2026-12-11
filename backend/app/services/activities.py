import uuid
from datetime import datetime, timezone

from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.activity import Activity
from app.models.entry import Entry
from app.models.user import User


class VersionConflictError(Exception):
    def __init__(self, current: Activity):
        self.current = current


class InvalidActivityError(Exception):
    pass


# 这些列在库里是 NOT NULL，显式传 null 会在 UPDATE 时触发 IntegrityError（500），提前拦成 422
NON_NULLABLE_FIELDS = {
    "title",
    "category",
    "occurred_at",
    "time_precision",
    "time_of_day",
    "tags",
    "components",
    "outcomes",
    "intensity",
}


async def create_activity(
    session: AsyncSession, user: User, entry_id: uuid.UUID, data: dict
) -> Activity | None:
    entry = await session.scalar(
        select(Entry).where(
            Entry.id == entry_id, Entry.user_id == user.id, Entry.deleted_at.is_(None)
        )
    )
    if entry is None:
        return None
    activity = Activity(entry_id=entry.id, user_id=user.id, **data)
    session.add(activity)
    await session.commit()
    await session.refresh(activity)
    return activity


async def update_activity(
    session: AsyncSession, user: User, activity_id: uuid.UUID, expected_version: int, data: dict
) -> Activity | None:
    # rollback 会让 user 实例过期，这里先取出 id，避免回查时触发同步懒加载（MissingGreenlet）
    user_id = user.id
    activity = await session.scalar(
        select(Activity).where(
            Activity.id == activity_id,
            Activity.user_id == user_id,
            Activity.deleted_at.is_(None),
        )
    )
    if activity is None:
        return None
    for key in NON_NULLABLE_FIELDS & data.keys():
        if data[key] is None:
            raise InvalidActivityError
    if activity.behavior_kind == "did_not" and data.get("duration_minutes") is not None:
        raise InvalidActivityError
    result = await session.execute(
        update(Activity)
        .where(
            Activity.id == activity_id,
            Activity.user_id == user_id,
            Activity.version == expected_version,
            Activity.deleted_at.is_(None),
        )
        .values(**data, version=Activity.version + 1)
    )
    if result.rowcount == 0:
        await session.rollback()
        current = await session.scalar(
            select(Activity).where(Activity.id == activity_id, Activity.user_id == user_id)
        )
        raise VersionConflictError(current)
    await session.commit()
    await session.refresh(activity)
    return activity


async def soft_delete_activity(session: AsyncSession, user: User, activity_id: uuid.UUID) -> bool:
    activity = await session.scalar(
        select(Activity).where(
            Activity.id == activity_id,
            Activity.user_id == user.id,
            Activity.deleted_at.is_(None),
        )
    )
    if activity is None:
        return False
    activity.deleted_at = datetime.now(timezone.utc)
    await session.commit()
    return True
