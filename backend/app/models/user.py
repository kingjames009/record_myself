from datetime import datetime, time

from sqlalchemy import DateTime, String, Text, Time
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, IdMixin, TimestampMixin


class User(IdMixin, TimestampMixin, Base):
    __tablename__ = "users"

    email: Mapped[str] = mapped_column(String(320), unique=True, nullable=False)
    password_hash: Mapped[str] = mapped_column(Text, nullable=False)
    timezone: Mapped[str] = mapped_column(String(64), nullable=False, server_default="Asia/Shanghai")
    email_verified_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    last_login_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    day_window_start: Mapped[time | None] = mapped_column(Time)
    day_window_end: Mapped[time | None] = mapped_column(Time)
    identity_statement: Mapped[str | None] = mapped_column(String(200))
