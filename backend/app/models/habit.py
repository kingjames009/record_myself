import uuid
from datetime import date, datetime

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    Date,
    DateTime,
    ForeignKey,
    Integer,
    String,
    UniqueConstraint,
)
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, IdMixin, TimestampMixin


class Habit(IdMixin, TimestampMixin, Base):
    __tablename__ = "habits"
    __table_args__ = (
        CheckConstraint("kind IN ('good','bad')", name="ck_habits_kind"),
        CheckConstraint("char_length(name) BETWEEN 1 AND 60", name="ck_habits_name"),
        CheckConstraint(
            "scene IN ('work_block','lunch','commute_home','before_sleep','anytime')",
            name="ck_habits_scene",
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    name: Mapped[str] = mapped_column(String(60), nullable=False)
    kind: Mapped[str] = mapped_column(String(8), nullable=False, default="good", server_default="good")
    cue: Mapped[str | None] = mapped_column(String(120))
    two_minute_version: Mapped[str | None] = mapped_column(String(120))
    stack_after: Mapped[str | None] = mapped_column(String(120))
    mantra: Mapped[str | None] = mapped_column(String(120))
    active: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True, server_default="true")
    scene: Mapped[str] = mapped_column(
        String(24), nullable=False, default="anytime", server_default="anytime"
    )
    sort_order: Mapped[int] = mapped_column(Integer, nullable=False, default=0, server_default="0")


class HabitLog(IdMixin, TimestampMixin, Base):
    __tablename__ = "habit_logs"
    __table_args__ = (
        UniqueConstraint("habit_id", "log_date", name="uq_habit_logs_habit_date"),
        CheckConstraint(
            "status IN ('two_minute','continued','skipped')", name="ck_habit_logs_status"
        ),
        CheckConstraint(
            "source IN ('manual','timer','widget','plan')", name="ck_habit_logs_source"
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    habit_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("habits.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    log_date: Mapped[date] = mapped_column(Date, nullable=False, index=True)
    status: Mapped[str] = mapped_column(String(16), nullable=False)
    minutes: Mapped[int | None] = mapped_column(Integer)
    source: Mapped[str] = mapped_column(
        String(16), nullable=False, default="manual", server_default="manual"
    )


class UrgeLog(IdMixin, TimestampMixin, Base):
    __tablename__ = "urge_logs"
    __table_args__ = (
        CheckConstraint(
            "trigger IN ('bored','tired','anxious','habit','lonely','other')",
            name="ck_urge_logs_trigger",
        ),
        CheckConstraint(
            "action IN ('substitute','scroll')", name="ck_urge_logs_action"
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    occurred_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, index=True)
    trigger: Mapped[str] = mapped_column(String(16), nullable=False)
    action: Mapped[str] = mapped_column(String(16), nullable=False)
    resisted: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)


class EnvironmentItem(IdMixin, TimestampMixin, Base):
    __tablename__ = "environment_items"

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    label: Mapped[str] = mapped_column(String(120), nullable=False)
    sort_order: Mapped[int] = mapped_column(Integer, nullable=False, default=0, server_default="0")
    active: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True, server_default="true")
    configured_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class EnvironmentCheck(IdMixin, TimestampMixin, Base):
    __tablename__ = "environment_checks"
    __table_args__ = (
        UniqueConstraint("user_id", "item_id", "check_date", name="uq_env_check_user_item_date"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    item_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("environment_items.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    check_date: Mapped[date] = mapped_column(Date, nullable=False, index=True)
    done: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False, server_default="false")


class EnvironmentReview(IdMixin, TimestampMixin, Base):
    __tablename__ = "environment_reviews"
    __table_args__ = (
        UniqueConstraint("user_id", "week_start", name="uq_env_review_user_week"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    week_start: Mapped[date] = mapped_column(Date, nullable=False)
    item_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("environment_items.id", ondelete="SET NULL")
    )
    note: Mapped[str | None] = mapped_column(String(120))
