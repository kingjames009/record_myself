import uuid
from datetime import datetime

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    String,
    Text,
    UniqueConstraint,
    text,
)
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.models.base import Base, IdMixin, TimestampMixin


class Entry(IdMixin, TimestampMixin, Base):
    __tablename__ = "entries"
    __table_args__ = (
        # activities 的组合外键 (entry_id, user_id) 的引用目标，防止跨用户挂接活动
        UniqueConstraint("id", "user_id", name="uq_entries_id_user"),
        CheckConstraint("status IN ('parsing','parsed','failed')", name="ck_entries_status"),
        CheckConstraint("char_length(raw_text) BETWEEN 1 AND 500", name="ck_entries_raw_text_len"),
        Index(
            "uq_entries_user_request",
            "user_id",
            "request_id",
            unique=True,
            postgresql_where=text("deleted_at IS NULL"),
        ),
        Index(
            "ix_entries_user_id_input_at",
            "user_id",
            text("input_at DESC"),
            postgresql_where=text("deleted_at IS NULL"),
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    raw_text: Mapped[str] = mapped_column(Text, nullable=False)
    request_id: Mapped[str] = mapped_column(String(64), nullable=False)
    input_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, index=True)
    client_tz: Mapped[str | None] = mapped_column(String(64))
    status: Mapped[str] = mapped_column(
        String(16), nullable=False, default="parsing", server_default="parsing"
    )
    error_message: Mapped[str | None] = mapped_column(String(200))
    llm_model: Mapped[str | None] = mapped_column(String(64))
    prompt_version: Mapped[str | None] = mapped_column(String(32))
    parsed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    deleted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    activities: Mapped[list["Activity"]] = relationship(  # noqa: F821
        back_populates="entry", cascade="all, delete-orphan", lazy="selectin"
    )
