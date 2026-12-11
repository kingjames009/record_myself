from datetime import date

from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user
from app.db import get_session
from app.models.user import User
from app.schemas.plan import DailyPlanOut, PlanCheck, PlanUpsert
from app.services import plans as plan_service

router = APIRouter(prefix="/plans", tags=["plans"])


@router.get("/{plan_date}", response_model=DailyPlanOut)
async def get_plan(
    plan_date: date,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> DailyPlanOut:
    plan = await plan_service.get_plan(session, user, plan_date)
    if plan is None:
        raise api_error(404, "NOT_FOUND", "当天还没有计划")
    return plan_service.to_out(plan)


@router.put("/{plan_date}", response_model=DailyPlanOut)
async def upsert_plan(
    plan_date: date,
    payload: PlanUpsert,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> DailyPlanOut:
    plan = await plan_service.upsert_plan(
        session,
        user,
        plan_date,
        payload.title.strip(),
        payload.expected_minutes,
    )
    return plan_service.to_out(plan)


@router.post("/{plan_date}/check", response_model=DailyPlanOut)
async def check_plan(
    plan_date: date,
    payload: PlanCheck,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> DailyPlanOut:
    plan = await plan_service.check_plan(
        session, user, plan_date, payload.status, payload.blocker
    )
    if plan is None:
        raise api_error(404, "NOT_FOUND", "当天还没有计划")
    return plan_service.to_out(plan)
