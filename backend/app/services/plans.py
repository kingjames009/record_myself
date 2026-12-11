from collections import Counter
from datetime import date, datetime, timezone

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.plan import DailyPlan
from app.models.user import User
from app.schemas.plan import DailyPlanOut, PlanSummary


def _now() -> datetime:
    return datetime.now(timezone.utc)


def to_out(plan: DailyPlan) -> DailyPlanOut:
    return DailyPlanOut(
        id=plan.id,
        plan_date=plan.plan_date,
        title=plan.title,
        expected_minutes=plan.expected_minutes,
        status=plan.status,
        blocker=plan.blocker,
        checked_at=plan.checked_at,
    )


async def get_plan(
    session: AsyncSession, user: User, plan_date: date
) -> DailyPlan | None:
    return await session.scalar(
        select(DailyPlan).where(
            DailyPlan.user_id == user.id, DailyPlan.plan_date == plan_date
        )
    )


async def upsert_plan(
    session: AsyncSession,
    user: User,
    plan_date: date,
    title: str,
    expected_minutes: int | None,
) -> DailyPlan:
    plan = await get_plan(session, user, plan_date)
    if plan is None:
        plan = DailyPlan(
            user_id=user.id,
            plan_date=plan_date,
            title=title,
            expected_minutes=expected_minutes,
            status="pending",
        )
        session.add(plan)
    else:
        plan.title = title
        plan.expected_minutes = expected_minutes
    await session.commit()
    await session.refresh(plan)
    return plan


async def check_plan(
    session: AsyncSession,
    user: User,
    plan_date: date,
    status: str,
    blocker: str | None,
) -> DailyPlan | None:
    plan = await get_plan(session, user, plan_date)
    if plan is None:
        return None
    plan.status = status
    plan.blocker = blocker
    plan.checked_at = _now()
    await session.commit()
    await session.refresh(plan)
    return plan


async def summarize_plans(
    session: AsyncSession, user: User, start: date, end: date
) -> PlanSummary:
    plans = list(
        await session.scalars(
            select(DailyPlan).where(
                DailyPlan.user_id == user.id,
                DailyPlan.plan_date >= start,
                DailyPlan.plan_date <= end,
            )
        )
    )
    if not plans:
        return PlanSummary()
    counts = Counter(plan.status for plan in plans)
    planned = len(plans)
    blockers = Counter(
        plan.blocker for plan in plans if plan.blocker and plan.status in ("partial", "missed")
    )
    top_blocker = blockers.most_common(1)[0][0] if blockers else None
    return PlanSummary(
        planned=planned,
        done=counts.get("done", 0),
        partial=counts.get("partial", 0),
        missed=counts.get("missed", 0),
        pending=counts.get("pending", 0),
        completion_rate=round(counts.get("done", 0) / planned, 4),
        top_blocker=top_blocker,
    )
