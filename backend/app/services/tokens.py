import uuid
from datetime import datetime, timedelta, timezone

from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.models.token import RefreshToken
from app.models.user import User
from app.services.security import create_access_token, hash_refresh_token, new_refresh_token


class InvalidRefreshTokenError(Exception):
    pass


class RefreshTokenExpiredError(Exception):
    pass


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _access_pair(user: User, refresh_raw: str) -> dict[str, str]:
    settings = get_settings()
    return {
        "access_token": create_access_token(str(user.id), settings.jwt_secret, settings.access_ttl_minutes),
        "refresh_token": refresh_raw,
    }


async def _revoke_family(
    session: AsyncSession, family_id: uuid.UUID, reason: str = "replay"
) -> None:
    await session.execute(
        update(RefreshToken)
        .where(RefreshToken.family_id == family_id, RefreshToken.revoked_at.is_(None))
        .values(revoked_at=_now(), revoked_reason=reason)
    )
    await session.commit()


async def issue_tokens(session: AsyncSession, user: User, commit: bool = True) -> dict[str, str]:
    settings = get_settings()
    raw, hashed = new_refresh_token()
    session.add(
        RefreshToken(
            user_id=user.id,
            family_id=uuid.uuid4(),
            token_hash=hashed,
            expires_at=_now() + timedelta(days=settings.refresh_ttl_days),
        )
    )
    if commit:
        await session.commit()
    else:
        await session.flush()
    return _access_pair(user, raw)


async def rotate_refresh_token(session: AsyncSession, raw: str) -> tuple[User, dict[str, str]]:
    settings = get_settings()
    record = await session.scalar(
        select(RefreshToken).where(RefreshToken.token_hash == hash_refresh_token(raw))
    )
    if record is None:
        await session.rollback()
        raise InvalidRefreshTokenError

    # 提前取出标量字段：后面 rollback 会让 ORM 对象过期，过期属性访问会触发同步 IO。
    token_id = record.id
    family_id = record.family_id
    user_id = record.user_id
    revoked_at = record.revoked_at
    expires_at = record.expires_at

    if revoked_at is not None:
        await _revoke_family(session, family_id)
        raise InvalidRefreshTokenError

    if expires_at <= _now():
        await session.rollback()
        raise RefreshTokenExpiredError

    user = await session.get(User, user_id)
    if user is None:
        await session.rollback()
        raise InvalidRefreshTokenError

    # 条件更新：只有仍处于未撤销状态的行才会被命中，并发的另一个请求会得到 rowcount == 0。
    result = await session.execute(
        update(RefreshToken)
        .where(RefreshToken.id == token_id, RefreshToken.revoked_at.is_(None))
        .values(revoked_at=_now(), revoked_reason="rotated")
    )
    if result.rowcount == 0:
        await session.rollback()
        await _revoke_family(session, family_id)
        raise InvalidRefreshTokenError

    new_raw, new_hash = new_refresh_token()
    session.add(
        RefreshToken(
            user_id=user_id,
            family_id=family_id,
            token_hash=new_hash,
            expires_at=_now() + timedelta(days=settings.refresh_ttl_days),
        )
    )
    await session.commit()
    return user, _access_pair(user, new_raw)


async def revoke_refresh_token(session: AsyncSession, raw: str) -> None:
    record = await session.scalar(
        select(RefreshToken).where(RefreshToken.token_hash == hash_refresh_token(raw))
    )
    if record is None:
        return
    # 撤销整个 family：logout 后该会话派生的所有 refresh token 一起失效。
    await _revoke_family(session, record.family_id, reason="logout")
