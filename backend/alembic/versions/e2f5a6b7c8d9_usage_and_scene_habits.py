"""usage and scene habits

Revision ID: e2f5a6b7c8d9
Revises: d1e4f5a6b7c8
Create Date: 2026-12-12 18:05:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "e2f5a6b7c8d9"
down_revision: Union[str, Sequence[str], None] = "d1e4f5a6b7c8"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "device_daily",
        sa.Column("user_id", sa.UUID(), nullable=False),
        sa.Column("usage_date", sa.Date(), nullable=False),
        sa.Column("unlock_count", sa.Integer(), server_default="0", nullable=False),
        sa.Column("first_unlock_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("screen_on_minutes", sa.Integer(), nullable=True),
        sa.Column("source", sa.String(length=16), server_default="android", nullable=False),
        sa.Column("synced_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("id", sa.UUID(), server_default=sa.text("gen_random_uuid()"), nullable=False),
        sa.CheckConstraint("unlock_count BETWEEN 0 AND 5000", name="ck_device_unlock"),
        sa.CheckConstraint(
            "screen_on_minutes IS NULL OR screen_on_minutes BETWEEN 0 AND 1440",
            name="ck_device_screen",
        ),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("user_id", "usage_date", name="uq_device_daily_user_date"),
    )
    op.create_index(op.f("ix_device_daily_user_id"), "device_daily", ["user_id"])
    op.create_index(op.f("ix_device_daily_usage_date"), "device_daily", ["usage_date"])

    op.create_table(
        "app_usage_daily",
        sa.Column("user_id", sa.UUID(), nullable=False),
        sa.Column("usage_date", sa.Date(), nullable=False),
        sa.Column("package_name", sa.String(length=200), nullable=False),
        sa.Column("app_label", sa.String(length=100), nullable=False),
        sa.Column("app_category", sa.String(length=16), server_default="other", nullable=False),
        sa.Column("foreground_minutes", sa.Integer(), server_default="0", nullable=False),
        sa.Column("launch_count", sa.Integer(), server_default="0", nullable=False),
        sa.Column("first_used_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("last_used_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("id", sa.UUID(), server_default=sa.text("gen_random_uuid()"), nullable=False),
        sa.CheckConstraint(
            "app_category IN ('short_video','social','learning','tool','other')",
            name="ck_app_usage_category",
        ),
        sa.CheckConstraint("foreground_minutes BETWEEN 0 AND 1440", name="ck_app_usage_minutes"),
        sa.CheckConstraint("launch_count BETWEEN 0 AND 10000", name="ck_app_usage_launches"),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "user_id", "usage_date", "package_name", name="uq_app_usage_user_date_package"
        ),
    )
    op.create_index(op.f("ix_app_usage_daily_user_id"), "app_usage_daily", ["user_id"])
    op.create_index(op.f("ix_app_usage_daily_usage_date"), "app_usage_daily", ["usage_date"])

    op.add_column("habits", sa.Column("scene", sa.String(length=24), server_default="anytime", nullable=False))
    op.add_column("habits", sa.Column("sort_order", sa.Integer(), server_default="0", nullable=False))
    op.create_check_constraint(
        "ck_habits_scene",
        "habits",
        "scene IN ('work_block','lunch','commute_home','before_sleep','anytime')",
    )

    op.add_column("habit_logs", sa.Column("source", sa.String(length=16), server_default="manual", nullable=False))
    op.execute(
        """
        DELETE FROM habit_logs a
        USING habit_logs b
        WHERE a.habit_id = b.habit_id
          AND a.log_date = b.log_date
          AND (a.created_at, a.id) < (b.created_at, b.id)
        """
    )
    op.create_unique_constraint(
        "uq_habit_logs_habit_date", "habit_logs", ["habit_id", "log_date"]
    )
    op.create_check_constraint(
        "ck_habit_logs_source",
        "habit_logs",
        "source IN ('manual','timer','widget','plan')",
    )

    op.add_column("environment_items", sa.Column("configured_at", sa.DateTime(timezone=True), nullable=True))

    op.create_table(
        "environment_reviews",
        sa.Column("user_id", sa.UUID(), nullable=False),
        sa.Column("week_start", sa.Date(), nullable=False),
        sa.Column("item_id", sa.UUID(), nullable=True),
        sa.Column("note", sa.String(length=120), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("id", sa.UUID(), server_default=sa.text("gen_random_uuid()"), nullable=False),
        sa.ForeignKeyConstraint(["item_id"], ["environment_items.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("user_id", "week_start", name="uq_env_review_user_week"),
    )

    op.add_column("activities", sa.Column("habit_id", sa.UUID(), nullable=True))
    op.create_foreign_key(
        "fk_activities_habit_id", "activities", "habits", ["habit_id"], ["id"], ondelete="SET NULL"
    )
    op.create_index(op.f("ix_activities_habit_id"), "activities", ["habit_id"])
    op.drop_constraint("ck_activities_source", "activities", type_="check")
    op.create_check_constraint(
        "ck_activities_source", "activities", "source IN ('ai','manual','habit')"
    )


def downgrade() -> None:
    op.drop_constraint("ck_activities_source", "activities", type_="check")
    op.create_check_constraint(
        "ck_activities_source", "activities", "source IN ('ai','manual')"
    )
    op.drop_index(op.f("ix_activities_habit_id"), table_name="activities")
    op.drop_constraint("fk_activities_habit_id", "activities", type_="foreignkey")
    op.drop_column("activities", "habit_id")

    op.drop_table("environment_reviews")
    op.drop_column("environment_items", "configured_at")

    op.drop_constraint("ck_habit_logs_source", "habit_logs", type_="check")
    op.drop_constraint("uq_habit_logs_habit_date", "habit_logs", type_="unique")
    op.drop_column("habit_logs", "source")

    op.drop_constraint("ck_habits_scene", "habits", type_="check")
    op.drop_column("habits", "sort_order")
    op.drop_column("habits", "scene")

    op.drop_table("app_usage_daily")
    op.drop_table("device_daily")
