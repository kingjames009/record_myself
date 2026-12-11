import asyncio
import uuid
from datetime import datetime, timedelta, timezone

from sqlalchemy import select

from app.db import SessionLocal
from app.models.token import RefreshToken
from app.models.user import User
from app.services import tokens


async def _make_user() -> User:
    async with SessionLocal() as session:
        user = User(email=f"{uuid.uuid4().hex}@example.com", password_hash="x")
        session.add(user)
        await session.commit()
        await session.refresh(user)
        return user


async def test_issue_and_rotate():
    user = await _make_user()
    async with SessionLocal() as session:
        pair = await tokens.issue_tokens(session, user)
        assert pair["access_token"]
        assert pair["refresh_token"]

        rotated_user, rotated = await tokens.rotate_refresh_token(session, pair["refresh_token"])
        assert rotated_user.id == user.id
        assert rotated["refresh_token"] != pair["refresh_token"]


async def test_reusing_revoked_token_revokes_family():
    user = await _make_user()
    async with SessionLocal() as session:
        pair = await tokens.issue_tokens(session, user)
        _, rotated = await tokens.rotate_refresh_token(session, pair["refresh_token"])

        try:
            await tokens.rotate_refresh_token(session, pair["refresh_token"])
        except tokens.InvalidRefreshTokenError:
            pass
        else:
            raise AssertionError("expected InvalidRefreshTokenError")

        try:
            await tokens.rotate_refresh_token(session, rotated["refresh_token"])
        except tokens.InvalidRefreshTokenError:
            pass
        else:
            raise AssertionError("family should be revoked")


async def test_expired_token_rejected():
    user = await _make_user()
    async with SessionLocal() as session:
        raw, hashed = tokens.new_refresh_token()
        session.add(
            RefreshToken(
                user_id=user.id,
                family_id=uuid.uuid4(),
                token_hash=hashed,
                expires_at=datetime.now(timezone.utc) - timedelta(seconds=1),
            )
        )
        await session.commit()
        try:
            await tokens.rotate_refresh_token(session, raw)
        except tokens.RefreshTokenExpiredError:
            pass
        else:
            raise AssertionError("expected RefreshTokenExpiredError")


async def test_concurrent_rotation_only_one_succeeds():
    user = await _make_user()
    async with SessionLocal() as session:
        pair = await tokens.issue_tokens(session, user)

    async def rotate():
        async with SessionLocal() as session:
            try:
                return await tokens.rotate_refresh_token(session, pair["refresh_token"])
            except (tokens.InvalidRefreshTokenError, tokens.RefreshTokenExpiredError):
                return None

    results = await asyncio.gather(rotate(), rotate())
    assert sum(result is not None for result in results) == 1

    async with SessionLocal() as session:
        rows = (
            await session.scalars(
                select(RefreshToken).where(RefreshToken.user_id == user.id)
            )
        ).all()
        assert rows
        assert all(row.revoked_at is not None for row in rows)


async def test_revoked_token_cannot_rotate():
    user = await _make_user()
    async with SessionLocal() as session:
        pair = await tokens.issue_tokens(session, user)
        await tokens.revoke_refresh_token(session, pair["refresh_token"])
        try:
            await tokens.rotate_refresh_token(session, pair["refresh_token"])
        except tokens.InvalidRefreshTokenError:
            pass
        else:
            raise AssertionError("expected InvalidRefreshTokenError")
