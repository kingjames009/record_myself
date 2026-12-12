from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, Query
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user
from app.db import get_session
from app.models.user import User
from app.schemas.usage import UsageDayOut, UsageRangeOut, UsageSyncIn, UsageSyncOut
from app.services import usage as usage_service

router = APIRouter(prefix="/usage", tags=["usage"])


def _today(user: User) -> date:
    return datetime.now(ZoneInfo(user.timezone)).date()


@router.post("/sync", response_model=UsageSyncOut)
async def sync_usage(
    payload: UsageSyncIn,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> UsageSyncOut:
    today = _today(user)
    if payload.date < today - timedelta(days=90) or payload.date > today + timedelta(days=1):
        raise api_error(422, "VALIDATION_ERROR", "日期超出允许范围")
    count, short_video, synced_at = await usage_service.upsert_daily(session, user, payload)
    return UsageSyncOut(
        date=payload.date,
        apps=count,
        short_video_minutes=short_video,
        synced_at=synced_at,
    )


@router.get("/day", response_model=UsageDayOut)
async def get_day(
    day: date | None = Query(default=None, alias="date"),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> UsageDayOut:
    return await usage_service.day_summary(session, user, day or _today(user))


@router.get("/range", response_model=UsageRangeOut)
async def get_range(
    start: date,
    end: date,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> UsageRangeOut:
    if start > end:
        raise api_error(422, "VALIDATION_ERROR", "start 不能晚于 end")
    if (end - start).days > 90:
        raise api_error(422, "VALIDATION_ERROR", "范围最多 90 天")
    return await usage_service.range_summary(session, user, start, end)
