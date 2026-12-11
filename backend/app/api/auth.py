from datetime import datetime, timezone

from fastapi import APIRouter, Depends, Query, Response, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import api_error, get_current_user, get_mailer
from app.config import get_settings
from app.db import get_session
from app.models.user import User
from app.schemas.auth import (
    AuthResponse,
    ForgotPasswordRequest,
    LoginRequest,
    RefreshRequest,
    RegisterRequest,
    ResetPasswordRequest,
    UserOut,
    VerifyEmailRequest,
)
from app.services import auth as auth_service
from app.services import tokens
from app.services.mailer import Mailer

router = APIRouter(prefix="/auth", tags=["auth"])


async def _send_verification(session: AsyncSession, user: User, mailer: Mailer) -> None:
    from app.services import verification

    raw = await verification.issue_token(session, user)
    link = f"{get_settings().app_base_url}/api/v1/auth/verify-email?token={raw}"
    try:
        await mailer.send(
            to=user.email,
            subject="验证你的邮箱",
            html=f'<p>点击链接完成验证：<a href="{link}">{link}</a></p>',
        )
    except Exception:
        # 邮件失败不阻塞注册；用户可稍后重发
        pass


@router.post("/register", response_model=AuthResponse, status_code=status.HTTP_201_CREATED)
async def register(
    payload: RegisterRequest,
    session: AsyncSession = Depends(get_session),
    mailer: Mailer = Depends(get_mailer),
) -> AuthResponse:
    if not get_settings().allow_registration:
        raise api_error(403, "REGISTRATION_CLOSED", "注册已关闭")
    try:
        user = await auth_service.create_user(
            session, payload.email, payload.password, payload.timezone
        )
    except auth_service.EmailTakenError:
        raise api_error(409, "EMAIL_TAKEN", "该邮箱已注册") from None
    pair = await tokens.issue_tokens(session, user, commit=False)
    await session.commit()
    await session.refresh(user)
    await _send_verification(session, user, mailer)
    return AuthResponse(user=UserOut.model_validate(user), **pair)


@router.post("/login", response_model=AuthResponse)
async def login(
    payload: LoginRequest, session: AsyncSession = Depends(get_session)
) -> AuthResponse:
    try:
        user = await auth_service.authenticate(session, payload.email, payload.password)
    except auth_service.InvalidCredentialsError:
        raise api_error(401, "INVALID_CREDENTIALS", "邮箱或密码错误") from None
    user.last_login_at = datetime.now(timezone.utc)
    pair = await tokens.issue_tokens(session, user, commit=False)
    await session.commit()
    return AuthResponse(user=UserOut.model_validate(user), **pair)


@router.post("/refresh", response_model=AuthResponse)
async def refresh(
    payload: RefreshRequest, session: AsyncSession = Depends(get_session)
) -> AuthResponse:
    try:
        user, pair = await tokens.rotate_refresh_token(session, payload.refresh_token)
    except tokens.InvalidRefreshTokenError:
        raise api_error(401, "INVALID_REFRESH_TOKEN", "登录已失效，请重新登录") from None
    except tokens.RefreshTokenExpiredError:
        raise api_error(401, "REFRESH_TOKEN_EXPIRED", "登录已过期，请重新登录") from None
    return AuthResponse(user=UserOut.model_validate(user), **pair)


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
async def logout(
    payload: RefreshRequest, session: AsyncSession = Depends(get_session)
) -> Response:
    await tokens.revoke_refresh_token(session, payload.refresh_token)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post("/verify-email", status_code=status.HTTP_202_ACCEPTED)
async def verify_email(
    payload: VerifyEmailRequest,
    session: AsyncSession = Depends(get_session),
) -> dict[str, str]:
    from app.services import verification

    user = await verification.consume_token(session, payload.token)
    if user is None:
        raise api_error(400, "INVALID_TOKEN", "链接无效或已过期")
    return {"status": "verified"}


@router.get("/verify-email", status_code=status.HTTP_202_ACCEPTED)
async def verify_email_link(
    token: str = Query(min_length=1, max_length=256),
    session: AsyncSession = Depends(get_session),
) -> dict[str, str]:
    from app.services import verification

    user = await verification.consume_token(session, token)
    if user is None:
        raise api_error(400, "INVALID_TOKEN", "链接无效或已过期")
    return {"status": "verified"}


@router.post("/resend-verification", status_code=status.HTTP_202_ACCEPTED)
async def resend_verification(
    user: User = Depends(get_current_user),
    session: AsyncSession = Depends(get_session),
    mailer: Mailer = Depends(get_mailer),
) -> dict[str, str]:
    await _send_verification(session, user, mailer)
    return {"status": "sent"}


@router.post("/forgot-password", status_code=status.HTTP_202_ACCEPTED)
async def forgot_password(
    payload: ForgotPasswordRequest,
    session: AsyncSession = Depends(get_session),
    mailer: Mailer = Depends(get_mailer),
) -> dict[str, str]:
    from app.services import reset

    # 未知邮箱同样返回 202 且不发信，避免泄漏账号是否存在。
    user = await auth_service.find_by_email(session, payload.email)
    if user is not None:
        raw = await reset.issue_token(session, user)
        link = f"{get_settings().app_base_url}/reset?token={raw}"
        try:
            await mailer.send(
                to=user.email,
                subject="重置密码",
                html=f'<p>链接 1 小时内有效，可重置密码：<a href="{link}">{link}</a></p>',
            )
        except Exception:
            # 发信失败不对外暴露，也不影响 202 响应
            pass
    return {"status": "accepted"}


@router.post("/reset-password", status_code=status.HTTP_202_ACCEPTED)
async def reset_password(
    payload: ResetPasswordRequest,
    session: AsyncSession = Depends(get_session),
) -> dict[str, str]:
    from app.services import reset

    user = await reset.consume_token(session, payload.token, payload.new_password)
    if user is None:
        raise api_error(400, "INVALID_TOKEN", "链接无效或已过期")
    return {"status": "reset"}
