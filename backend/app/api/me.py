from fastapi import APIRouter, Depends, Response, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user
from app.db import get_session
from app.models.user import User
from app.schemas.auth import DeleteAccountRequest, MeUpdateRequest, UserOut
from app.services.security import verify_password

router = APIRouter(tags=["me"])


@router.get("/me", response_model=UserOut)
async def read_me(user: User = Depends(get_current_user)) -> User:
    return user


@router.patch("/me", response_model=UserOut)
async def update_me(
    payload: MeUpdateRequest,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> User:
    if payload.timezone is not None:
        user.timezone = payload.timezone
    if "identity_statement" in payload.model_fields_set:
        user.identity_statement = payload.identity_statement
    if "day_window_start" in payload.model_fields_set:
        user.day_window_start = payload.day_window_start
        user.day_window_end = payload.day_window_end
    await session.commit()
    await session.refresh(user)
    return user


@router.delete("/me", status_code=status.HTTP_204_NO_CONTENT)
async def delete_me(
    payload: DeleteAccountRequest,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> Response:
    """注销账号：需二次确认密码，删除后条目/活动/总结/令牌由外键级联清理。"""
    if not verify_password(payload.password, user.password_hash):
        raise api_error(400, "INVALID_PASSWORD", "密码不正确")
    await session.delete(user)
    await session.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)
