import uuid

from fastapi import APIRouter, Depends, Header, Response, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user
from app.db import get_session
from app.models.user import User
from app.schemas.activity import ActivityCreate, ActivityUpdate
from app.schemas.entry import ActivityOut
from app.services import activities as activity_service

router = APIRouter(prefix="/activities", tags=["activities"])


@router.post("", response_model=ActivityOut, status_code=status.HTTP_201_CREATED)
async def create_activity(
    payload: ActivityCreate,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> ActivityOut:
    # 手工创建的活动强制 source=manual：客户端伪造 ai 会在条目重解析时被硬删
    data = payload.model_dump(exclude={"entry_id"})
    data["source"] = "manual"
    activity = await activity_service.create_activity(session, user, payload.entry_id, data)
    if activity is None:
        raise api_error(404, "NOT_FOUND", "记录不存在")
    return ActivityOut.model_validate(activity)


@router.patch("/{activity_id}", response_model=ActivityOut)
async def update_activity(
    activity_id: uuid.UUID,
    payload: ActivityUpdate,
    if_match: str | None = Header(default=None),
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> ActivityOut:
    if if_match is None:
        raise api_error(428, "IF_MATCH_REQUIRED", "需要 If-Match 版本号")
    try:
        expected = int(if_match)
    except ValueError:
        raise api_error(400, "VALIDATION_ERROR", "If-Match 必须是整数版本号") from None
    try:
        activity = await activity_service.update_activity(
            session, user, activity_id, expected, payload.model_dump(exclude_unset=True)
        )
    except activity_service.VersionConflictError as exc:
        current = exc.current
        raise api_error(
            409,
            "VERSION_CONFLICT",
            f"版本已更新，当前版本 {current.version}" if current else "版本已更新",
            details={"current": ActivityOut.model_validate(current).model_dump(mode="json")}
            if current
            else None,
        ) from None
    except activity_service.InvalidActivityError:
        raise api_error(
            422, "VALIDATION_ERROR", "活动字段不合法（必填字段不能为空，did_not 不能有时长）"
        ) from None
    if activity is None:
        raise api_error(404, "NOT_FOUND", "活动不存在")
    return ActivityOut.model_validate(activity)


@router.delete("/{activity_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_activity(
    activity_id: uuid.UUID,
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
) -> Response:
    ok = await activity_service.soft_delete_activity(session, user, activity_id)
    if not ok:
        raise api_error(404, "NOT_FOUND", "活动不存在")
    return Response(status_code=status.HTTP_204_NO_CONTENT)
