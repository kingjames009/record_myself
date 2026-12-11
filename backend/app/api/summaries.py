from datetime import date
from typing import Literal

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user, get_llm
from app.db import get_session
from app.models.summary import Summary
from app.models.user import User
from app.schemas.summary import GenerateSummaryRequest, SummaryOut, SummarySection
from app.services import stats
from app.services import summaries as summary_service
from app.services.llm import JsonLlm

router = APIRouter(prefix="/summaries", tags=["summaries"])


def _to_out(summary: Summary, stale: bool) -> SummaryOut:
    return SummaryOut(
        period_type=summary.period_type,
        period_start=summary.period_start,
        content=summary.content,
        sections=[
            SummarySection(**item)
            for item in summary_service.split_sections(summary.content)
        ],
        model=summary.model,
        generated_at=summary.generated_at,
        stale=stale,
    )


@router.get("", response_model=SummaryOut)
async def get_summary(
    period_type: Literal["day", "week", "month"] = Query(),
    period_start: date = Query(),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> SummaryOut:
    period_start = summary_service.normalize_period_start(period_type, period_start)
    summary = await session.scalar(
        select(Summary).where(
            Summary.user_id == user.id,
            Summary.period_type == period_type,
            Summary.period_start == period_start,
        )
    )
    if summary is None:
        raise api_error(404, "NOT_FOUND", "还没有生成总结")
    start, end = summary_service._bounds(period_type, period_start, user.timezone)
    activities = await stats.fetch_activities(session, user, start, end)
    return _to_out(summary, summary_service.is_stale(summary, activities))


@router.post("/generate", response_model=SummaryOut)
async def generate_summary(
    payload: GenerateSummaryRequest,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
    llm: JsonLlm = Depends(get_llm),
) -> SummaryOut:
    try:
        summary = await summary_service.generate_summary(
            session, user, payload.period_type, payload.period_start, llm, payload.force
        )
    except summary_service.InsufficientDataError:
        raise api_error(422, "INSUFFICIENT_DATA", "数据太少，先多记几句吧") from None
    except summary_service.SummaryError as error:
        raise api_error(502, "SUMMARY_FAILED", str(error)) from None
    start, end = summary_service._bounds(
        payload.period_type,
        summary_service.normalize_period_start(payload.period_type, payload.period_start),
        user.timezone,
    )
    activities = await stats.fetch_activities(session, user, start, end)
    return _to_out(summary, summary_service.is_stale(summary, activities))
