"""daily_plans

Revision ID: b7c1d2e3f4a5
Revises: aaefecabf6a0
Create Date: 2026-11-22 17:10:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "b7c1d2e3f4a5"
down_revision: Union[str, Sequence[str], None] = "aaefecabf6a0"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "daily_plans",
        sa.Column("user_id", sa.UUID(), nullable=False),
        sa.Column("plan_date", sa.Date(), nullable=False),
        sa.Column("title", sa.String(length=120), nullable=False),
        sa.Column("expected_minutes", sa.Integer(), nullable=True),
        sa.Column(
            "status",
            sa.String(length=16),
            server_default="pending",
            nullable=False,
        ),
        sa.Column("blocker", sa.String(length=200), nullable=True),
        sa.Column("checked_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column(
            "id",
            sa.UUID(),
            server_default=sa.text("gen_random_uuid()"),
            nullable=False,
        ),
        sa.CheckConstraint(
            "status IN ('pending','done','partial','missed')",
            name="ck_daily_plans_status",
        ),
        sa.CheckConstraint(
            "char_length(title) BETWEEN 1 AND 120",
            name="ck_daily_plans_title_len",
        ),
        sa.CheckConstraint(
            "expected_minutes IS NULL OR expected_minutes BETWEEN 1 AND 1440",
            name="ck_daily_plans_expected",
        ),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("user_id", "plan_date", name="uq_daily_plans_user_date"),
    )
    op.create_index(op.f("ix_daily_plans_user_id"), "daily_plans", ["user_id"])
    op.create_index(op.f("ix_daily_plans_plan_date"), "daily_plans", ["plan_date"])


def downgrade() -> None:
    op.drop_index(op.f("ix_daily_plans_plan_date"), table_name="daily_plans")
    op.drop_index(op.f("ix_daily_plans_user_id"), table_name="daily_plans")
    op.drop_table("daily_plans")
