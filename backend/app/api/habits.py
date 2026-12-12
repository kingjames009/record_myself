from datetime import date
import uuid

from fastapi import APIRouter, Depends, Query
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user
from app.db import get_session
from app.models.user import User
from app.schemas.habit import (
    EnvironmentCheckIn,
    EnvironmentConfigureIn,
    EnvironmentReviewIn,
    HabitCreate,
    HabitLogIn,
    HabitOut,
    HabitOverviewOut,
    HabitUpdate,
    UrgeLogIn,
)
from app.services import habits as habit_service

router = APIRouter(prefix="/habits", tags=["habits"])


def _to_out(habit) -> HabitOut:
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
    )


@router.get("/overview", response_model=HabitOverviewOut)
async def get_overview(
    day: date | None = Query(default=None, alias="date"),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> HabitOverviewOut:
    return await habit_service.overview(session, user, day)


@router.post("", response_model=HabitOut, status_code=201)
async def create_habit(
    payload: HabitCreate,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> HabitOut:
    habit = await habit_service.create_habit(session, user, payload)
    return _to_out(habit)


@router.patch("/{habit_id}", response_model=HabitOut)
async def update_habit(
    habit_id: uuid.UUID,
    payload: HabitUpdate,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> HabitOut:
    habit = await habit_service.update_habit(session, user, habit_id, payload)
    if habit is None:
        raise api_error(404, "NOT_FOUND", "习惯不存在")
    return _to_out(habit)


@router.post("/{habit_id}/log")
async def log_habit(
    habit_id: uuid.UUID,
    payload: HabitLogIn,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
):
    result = await habit_service.log_habit(session, user, habit_id, payload)
    if result is None:
        raise api_error(404, "NOT_FOUND", "习惯不存在")
    log, effective_status, effective_minutes = result
    return {
        "status": "ok",
        "log_id": str(log.id),
        "effective_status": effective_status,
        "effective_minutes": effective_minutes,
    }


@router.delete("/{habit_id}", status_code=204)
async def archive_habit(
    habit_id: uuid.UUID,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
):
    habit = await habit_service.update_habit(
        session, user, habit_id, HabitUpdate(active=False)
    )
    if habit is None:
        raise api_error(404, "NOT_FOUND", "习惯不存在")
    return None


@router.post("/urges", status_code=201)
async def log_urge(
    payload: UrgeLogIn,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
):
    urge = await habit_service.log_urge(session, user, payload)
    return {"status": "ok", "urge_id": str(urge.id)}


@router.put("/environment/{item_id}/configure")
async def configure_environment(
    item_id: uuid.UUID,
    payload: EnvironmentConfigureIn,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
):
    item = await habit_service.configure_environment(
        session, user, item_id, payload.configured
    )
    if item is None:
        raise api_error(404, "NOT_FOUND", "环境项不存在")
    return {
        "configured": item.configured_at is not None,
        "configured_at": item.configured_at,
    }


@router.post("/environment/review")
async def review_environment(
    payload: EnvironmentReviewIn,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
):
    review = await habit_service.review_environment(
        session, user, payload.item_id, payload.note
    )
    return {
        "week_start": review.week_start,
        "item_id": review.item_id,
        "note": review.note,
        "votes": 1,
    }


@router.put("/environment/{item_id}")
async def check_environment(
    item_id: uuid.UUID,
    payload: EnvironmentCheckIn,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
):
    item = await habit_service.check_environment(
        session, user, item_id, payload.done
    )
    if item is None:
        raise api_error(404, "NOT_FOUND", "环境项不存在")
    return {"status": "ok", "item_id": str(item.id), "done": payload.done}
