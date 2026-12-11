from app.db import SessionLocal
from app.models.user import User


async def test_user_roundtrip():
    async with SessionLocal() as session:
        user = User(email="a@example.com", password_hash="x")
        session.add(user)
        await session.commit()
        await session.refresh(user)
        assert user.id is not None
        assert user.timezone == "Asia/Shanghai"
        assert user.created_at is not None
