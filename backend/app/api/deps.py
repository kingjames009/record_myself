import uuid

import jwt
from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.db import get_session
from app.models.user import User
from app.services.llm import HttpJsonLlm, JsonLlm
from app.services.mailer import Mailer, ResendMailer
from app.services.security import decode_access_token

_bearer = HTTPBearer(auto_error=False)


def api_error(
    status_code: int, code: str, message: str, details: dict | None = None
) -> HTTPException:
    detail: dict = {"code": code, "message": message}
    if details is not None:
        detail["details"] = details
    return HTTPException(status_code=status_code, detail=detail)


async def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer),
    session: AsyncSession = Depends(get_session),
) -> User:
    if credentials is None:
        raise api_error(401, "UNAUTHORIZED", "未登录")
    try:
        payload = decode_access_token(credentials.credentials, get_settings().jwt_secret)
    except jwt.ExpiredSignatureError:
        raise api_error(401, "TOKEN_EXPIRED", "登录已过期，请重新登录") from None
    except jwt.InvalidTokenError:
        raise api_error(401, "UNAUTHORIZED", "登录状态无效") from None
    try:
        user_id = uuid.UUID(payload["sub"])
    except (KeyError, ValueError):
        raise api_error(401, "UNAUTHORIZED", "登录状态无效") from None
    user = await session.get(User, user_id)
    if user is None:
        raise api_error(401, "UNAUTHORIZED", "用户不存在")
    return user


def get_llm() -> JsonLlm:
    settings = get_settings()
    return HttpJsonLlm(
        base_url=settings.llm_base_url,
        api_key=settings.llm_api_key,
        model=settings.llm_model,
        timeout_seconds=settings.llm_timeout_seconds,
    )


def get_mailer() -> Mailer:
    settings = get_settings()
    return ResendMailer(api_key=settings.resend_api_key, sender=settings.mail_from)
