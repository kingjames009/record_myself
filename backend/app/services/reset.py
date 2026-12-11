import secrets
from datetime import datetime, timedelta, timezone

from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.reset_token import PasswordResetToken
from app.models.token import RefreshToken
from app.models.user import User
from app.services.security import hash_password, hash_refresh_token


def _now() -> datetime:
    return datetime.now(timezone.utc)


async def issue_token(session: AsyncSession, user: User) -> str:
    raw = secrets.token_urlsafe(32)
    session.add(
        PasswordResetToken(
            user_id=user.id,
            token_hash=hash_refresh_token(raw),
            expires_at=_now() + timedelta(hours=1),
        )
    )
    await session.commit()
    return raw


async def consume_token(session: AsyncSession, raw: str, new_password: str) -> User | None:
    token = await session.scalar(
        select(PasswordResetToken).where(
            PasswordResetToken.token_hash == hash_refresh_token(raw)
        )
    )
    if token is None or token.used_at is not None or token.expires_at <= _now():
        return None
    user = await session.get(User, token.user_id)
    if user is None:
        return None
    token.used_at = _now()
    user.password_hash = hash_password(new_password)
    # 一次重置成功即作废该用户其余未使用的重置链接，避免旧邮件继续可用。
    await session.execute(
        update(PasswordResetToken)
        .where(
            PasswordResetToken.user_id == user.id,
            PasswordResetToken.used_at.is_(None),
        )
        .values(used_at=_now())
    )
    # 密码重置后该用户全部 refresh token 立即失效，旧会话无法续期。
    await session.execute(
        update(RefreshToken)
        .where(RefreshToken.user_id == user.id, RefreshToken.revoked_at.is_(None))
        .values(revoked_at=_now(), revoked_reason="password_reset")
    )
    await session.commit()
    return user
