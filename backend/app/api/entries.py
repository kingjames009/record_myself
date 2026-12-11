import uuid
from datetime import date, datetime

from fastapi import APIRouter, Depends, Query, Response, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user, get_llm
from app.db import get_session
from app.models.user import User
from app.schemas.entry import EntryCreate, EntryListOut, EntryOut, EntryUpdate
from app.services import entries as entry_service
from app.services.llm import JsonLlm

router = APIRouter(prefix="/entries", tags=["entries"])


@router.post("", response_model=EntryOut, status_code=status.HTTP_201_CREATED)
async def create_entry(
    payload: EntryCreate,
    response: Response,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
    llm: JsonLlm = Depends(get_llm),
) -> EntryOut:
    entry, existed = await entry_service.create_entry(
        session, user, payload.text, payload.request_id, client_tz=None, llm=llm
    )
    if existed:
        response.status_code = status.HTTP_200_OK
    return EntryOut.from_entry(entry)


@router.get("", response_model=EntryListOut)
async def list_entries(
    day: date = Query(alias="date"),
    limit: int = Query(default=20, ge=1, le=100),
    cursor: datetime | None = Query(default=None),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> EntryListOut:
    items = await entry_service.list_entries_for_day(session, user, day, limit, cursor)
    next_cursor = items[-1].input_at if len(items) == limit else None
    return EntryListOut(
        items=[EntryOut.from_entry(item) for item in items],
        next_cursor=next_cursor,
    )


@router.get("/{entry_id}", response_model=EntryOut)
async def get_entry(
    entry_id: uuid.UUID,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> EntryOut:
    entry = await entry_service.get_entry(session, user, entry_id)
    if entry is None:
        raise api_error(404, "NOT_FOUND", "记录不存在")
    return EntryOut.from_entry(entry)


@router.patch("/{entry_id}", response_model=EntryOut)
async def update_entry(
    entry_id: uuid.UUID,
    payload: EntryUpdate,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
    llm: JsonLlm = Depends(get_llm),
) -> EntryOut:
    entry = await entry_service.get_entry(session, user, entry_id)
    if entry is None:
        raise api_error(404, "NOT_FOUND", "记录不存在")
    entry = await entry_service.update_entry_text(session, user, entry, payload.raw_text, llm)
    return EntryOut.from_entry(entry)


@router.post("/{entry_id}/reparse", response_model=EntryOut)
async def reparse_entry(
    entry_id: uuid.UUID,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
    llm: JsonLlm = Depends(get_llm),
) -> EntryOut:
    entry = await entry_service.get_entry(session, user, entry_id)
    if entry is None:
        raise api_error(404, "NOT_FOUND", "记录不存在")
    entry = await entry_service.reparse_entry(session, user, entry, llm)
    return EntryOut.from_entry(entry)


@router.delete("/{entry_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_entry(
    entry_id: uuid.UUID,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> Response:
    entry = await entry_service.get_entry(session, user, entry_id)
    if entry is None:
        raise api_error(404, "NOT_FOUND", "记录不存在")
    await entry_service.soft_delete_entry(session, entry)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
