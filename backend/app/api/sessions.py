import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, Response, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user
from app.db import get_session
from app.models.token import RefreshToken
from app.models.user import User
from app.services.tokens import _revoke_family

router = APIRouter(prefix="/sessions", tags=["sessions"])


@router.get("")
async def list_sessions(
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> dict:
    """按 refresh token family 聚合当前用户的活跃设备会话。"""
    rows = (
        await session.scalars(
            select(RefreshToken).where(
                RefreshToken.user_id == user.id,
                RefreshToken.revoked_at.is_(None),
                RefreshToken.expires_at > datetime.now(timezone.utc),
            )
        )
    ).all()
    families: dict[str, dict] = {}
    for row in rows:
        item = families.setdefault(
            str(row.family_id),
            {"family_id": str(row.family_id), "created_at": row.created_at, "tokens": 0},
        )
        item["tokens"] += 1
        item["created_at"] = min(item["created_at"], row.created_at)
    items = sorted(families.values(), key=lambda value: value["created_at"], reverse=True)
    return {"items": items}


@router.delete("/{family_id}", status_code=status.HTTP_204_NO_CONTENT)
async def revoke_session(
    family_id: str,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> Response:
    try:
        parsed = uuid.UUID(family_id)
    except ValueError:
        raise api_error(404, "NOT_FOUND", "会话不存在") from None
    # 归属校验：只允许撤销本人的会话，不存在或非本人一律 404，避免泄露会话是否存在
    owned = await session.scalar(
        select(RefreshToken).where(
            RefreshToken.user_id == user.id, RefreshToken.family_id == parsed
        )
    )
    if owned is None:
        raise api_error(404, "NOT_FOUND", "会话不存在")
    await _revoke_family(session, parsed, reason="logout")
    return Response(status_code=status.HTTP_204_NO_CONTENT)
