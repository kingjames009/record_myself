import uuid
from datetime import datetime

from sqlalchemy import (
    ARRAY,
    CheckConstraint,
    DateTime,
    ForeignKey,
    ForeignKeyConstraint,
    Index,
    Integer,
    SmallInteger,
    String,
    Text,
    text,
)
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.models.base import Base, IdMixin, TimestampMixin

CATEGORIES = ("运动", "工作", "学习", "生活", "社交", "休息娱乐", "健康", "其他")


class Activity(IdMixin, TimestampMixin, Base):
    __tablename__ = "activities"
    __table_args__ = (
        CheckConstraint(
            "category IN ('运动','工作','学习','生活','社交','休息娱乐','健康','其他')",
            name="ck_activities_category",
        ),
        CheckConstraint("behavior_kind IN ('did','did_not')", name="ck_activities_behavior_kind"),
        CheckConstraint(
            "valence IS NULL OR valence IN ('positive','neutral','negative')",
            name="ck_activities_valence",
        ),
        CheckConstraint(
            "mood_score IS NULL OR (mood_score BETWEEN -2 AND 2)", name="ck_activities_mood"
        ),
        CheckConstraint(
            "time_precision IN ('minute','hour','period','day')", name="ck_activities_precision"
        ),
        CheckConstraint(
            "time_of_day IN ('exact','morning','afternoon','evening','night','unknown')",
            name="ck_activities_tod",
        ),
        CheckConstraint(
            "intensity IN ('low','medium','high','unknown')", name="ck_activities_intensity"
        ),
        CheckConstraint("source IN ('ai','manual','habit')", name="ck_activities_source"),
        CheckConstraint(
            "behavior_kind <> 'did_not' OR duration_minutes IS NULL",
            name="ck_activities_not_done_has_no_duration",
        ),
        CheckConstraint(
            "duration_minutes IS NULL OR (duration_minutes BETWEEN 1 AND 1440)",
            name="ck_activities_duration_range",
        ),
        # 组合外键强制 activities.user_id 与所属 entry 的 user_id 一致，杜绝跨用户串数据
        ForeignKeyConstraint(
            ["entry_id", "user_id"],
            ["entries.id", "entries.user_id"],
            ondelete="CASCADE",
            name="fk_activities_entry_owner",
        ),
        Index(
            "ix_activities_user_id_occurred_at",
            "user_id",
            text("occurred_at DESC"),
            postgresql_where=text("deleted_at IS NULL"),
        ),
        Index(
            "ix_activities_user_id_behavior_key_occurred_at",
            "user_id",
            "behavior_key",
            text("occurred_at DESC"),
            postgresql_where=text("deleted_at IS NULL"),
        ),
    )

    entry_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), nullable=False, index=True)
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    habit_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("habits.id", ondelete="SET NULL"), index=True
    )
    occurred_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    time_precision: Mapped[str] = mapped_column(
        String(8), nullable=False, default="period", server_default="period"
    )
    time_of_day: Mapped[str] = mapped_column(
        String(16), nullable=False, default="unknown", server_default="unknown"
    )
    title: Mapped[str] = mapped_column(String(40), nullable=False)
    behavior_kind: Mapped[str] = mapped_column(
        String(8), nullable=False, default="did", server_default="did"
    )
    behavior_key: Mapped[str | None] = mapped_column(String(20))
    category: Mapped[str] = mapped_column(String(16), nullable=False)
    tags: Mapped[list[str]] = mapped_column(ARRAY(Text), nullable=False, server_default=text("'{}'"))
    detail: Mapped[str | None] = mapped_column(Text)
    duration_minutes: Mapped[int | None] = mapped_column(Integer)
    is_concurrent: Mapped[bool] = mapped_column(nullable=False, server_default=text("false"))
    is_trivial: Mapped[bool] = mapped_column(nullable=False, server_default=text("false"))
    components: Mapped[list] = mapped_column(JSONB, nullable=False, server_default=text("'[]'"))
    outcomes: Mapped[list[str]] = mapped_column(
        ARRAY(Text), nullable=False, server_default=text("'{}'")
    )
    intensity: Mapped[str] = mapped_column(
        String(8), nullable=False, default="unknown", server_default="unknown"
    )
    mood_score: Mapped[int | None] = mapped_column(SmallInteger)
    mood_label: Mapped[str | None] = mapped_column(String(20))
    valence: Mapped[str | None] = mapped_column(String(8))
    source: Mapped[str] = mapped_column(
        String(8), nullable=False, default="ai", server_default="ai"
    )
    prompt_version: Mapped[str | None] = mapped_column(String(32))
    version: Mapped[int] = mapped_column(Integer, nullable=False, server_default=text("1"))
    deleted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    entry: Mapped["Entry"] = relationship(back_populates="activities")  # noqa: F821
