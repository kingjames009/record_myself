import uuid
from datetime import date, datetime

from sqlalchemy import (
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


class DeviceDaily(IdMixin, TimestampMixin, Base):
    __tablename__ = "device_daily"
    __table_args__ = (
        UniqueConstraint("user_id", "usage_date", name="uq_device_daily_user_date"),
        CheckConstraint("unlock_count BETWEEN 0 AND 5000", name="ck_device_unlock"),
        CheckConstraint(
            "screen_on_minutes IS NULL OR screen_on_minutes BETWEEN 0 AND 1440",
            name="ck_device_screen",
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    usage_date: Mapped[date] = mapped_column(Date, nullable=False, index=True)
    unlock_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0, server_default="0")
    first_unlock_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    screen_on_minutes: Mapped[int | None] = mapped_column(Integer)
    source: Mapped[str] = mapped_column(String(16), nullable=False, default="android", server_default="android")
    synced_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)


class AppUsageDaily(IdMixin, TimestampMixin, Base):
    __tablename__ = "app_usage_daily"
    __table_args__ = (
        UniqueConstraint(
            "user_id", "usage_date", "package_name", name="uq_app_usage_user_date_package"
        ),
        CheckConstraint(
            "app_category IN ('short_video','social','learning','tool','other')",
            name="ck_app_usage_category",
        ),
        CheckConstraint("foreground_minutes BETWEEN 0 AND 1440", name="ck_app_usage_minutes"),
        CheckConstraint("launch_count BETWEEN 0 AND 10000", name="ck_app_usage_launches"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    usage_date: Mapped[date] = mapped_column(Date, nullable=False, index=True)
    package_name: Mapped[str] = mapped_column(String(200), nullable=False)
    app_label: Mapped[str] = mapped_column(String(100), nullable=False)
    app_category: Mapped[str] = mapped_column(
        String(16), nullable=False, default="other", server_default="other"
    )
    foreground_minutes: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    launch_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0, server_default="0")
    first_used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    last_used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
