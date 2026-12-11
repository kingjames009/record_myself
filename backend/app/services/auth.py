from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.user import User
from app.services.security import hash_password, verify_password

# 账号不存在时也跑一次等价的哈希校验，让两条分支耗时接近（防账号枚举）。
# 启动时多花一次哈希的时间（~90ms），可接受。
DUMMY_HASH = hash_password("dummy-password-for-timing")


class EmailTakenError(Exception):
    pass


class InvalidCredentialsError(Exception):
    pass


async def create_user(session: AsyncSession, email: str, password: str, timezone: str) -> User:
    normalized = email.strip().lower()
    existing = await session.scalar(select(User).where(User.email == normalized))
    if existing is not None:
        raise EmailTakenError
    user = User(email=normalized, password_hash=hash_password(password), timezone=timezone)
    session.add(user)
    try:
        await session.flush()
    except IntegrityError:
        # 并发注册时两个请求都能通过上面的查重，唯一索引在这里兜底。
        await session.rollback()
        raise EmailTakenError from None
    return user


async def find_by_email(session: AsyncSession, email: str) -> User | None:
    return await session.scalar(select(User).where(User.email == email.strip().lower()))


async def authenticate(session: AsyncSession, email: str, password: str) -> User:
    normalized = email.strip().lower()
    user = await session.scalar(select(User).where(User.email == normalized))
    if user is None:
        verify_password(password, DUMMY_HASH)  # 与存在账号耗时对齐，防枚举
        raise InvalidCredentialsError
    if not verify_password(password, user.password_hash):
        raise InvalidCredentialsError
    return user
