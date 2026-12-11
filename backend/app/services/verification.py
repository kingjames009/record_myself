import secrets
from datetime import datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.email_token import EmailVerificationToken
from app.models.user import User
from app.services.security import hash_refresh_token


def _now() -> datetime:
    return datetime.now(timezone.utc)


async def issue_token(session: AsyncSession, user: User) -> str:
    raw = secrets.token_urlsafe(32)
    session.add(
        EmailVerificationToken(
            user_id=user.id,
            token_hash=hash_refresh_token(raw),
            expires_at=_now() + timedelta(hours=24),
        )
    )
    await session.commit()
    return raw


async def consume_token(session: AsyncSession, raw: str) -> User | None:
    token = await session.scalar(
        select(EmailVerificationToken).where(
            EmailVerificationToken.token_hash == hash_refresh_token(raw)
        )
    )
    if token is None or token.used_at is not None or token.expires_at <= _now():
        return None
    user = await session.get(User, token.user_id)
    if user is None:
        return None
    token.used_at = _now()
    user.email_verified_at = _now()
    await session.commit()
    return user
