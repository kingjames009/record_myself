import uuid
from datetime import datetime, timezone

from app.db import SessionLocal
from app.models.activity import Activity
from app.models.entry import Entry
from app.models.user import User


async def test_entry_with_activities():
    async with SessionLocal() as session:
        user = User(email=f"{uuid.uuid4().hex}@example.com", password_hash="x")
        session.add(user)
        await session.commit()
        await session.refresh(user)

        entry = Entry(
            user_id=user.id,
            raw_text="刚锻炼了30分钟，散步为主",
            request_id="req-1",
            input_at=datetime.now(timezone.utc),
            status="parsed",
        )
        session.add(entry)
        await session.commit()
        await session.refresh(entry)

        activity = Activity(
            entry_id=entry.id,
            user_id=user.id,
            occurred_at=datetime.now(timezone.utc),
            time_precision="minute",
            time_of_day="exact",
            title="散步",
            behavior_kind="did",
            behavior_key="散步",
            category="运动",
            duration_minutes=30,
            source="ai",
        )
        session.add(activity)
        await session.commit()
        await session.refresh(activity)
        assert activity.version == 1
        assert activity.is_trivial is False
        assert activity.components == []
