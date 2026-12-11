"""habit system

Revision ID: d1e4f5a6b7c8
Revises: c8d2e3f4a5b6
Create Date: 2026-12-11 16:10:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "d1e4f5a6b7c8"
down_revision: Union[str, Sequence[str], None] = "c8d2e3f4a5b6"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("users", sa.Column("identity_statement", sa.String(length=200), nullable=True))

    op.create_table(
        "habits",
        sa.Column("user_id", sa.UUID(), nullable=False),
        sa.Column("name", sa.String(length=60), nullable=False),
        sa.Column("kind", sa.String(length=8), server_default="good", nullable=False),
        sa.Column("cue", sa.String(length=120), nullable=True),
        sa.Column("two_minute_version", sa.String(length=120), nullable=True),
        sa.Column("stack_after", sa.String(length=120), nullable=True),
        sa.Column("mantra", sa.String(length=120), nullable=True),
        sa.Column("active", sa.Boolean(), server_default="true", nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("id", sa.UUID(), server_default=sa.text("gen_random_uuid()"), nullable=False),
        sa.CheckConstraint("kind IN ('good','bad')", name="ck_habits_kind"),
        sa.CheckConstraint("char_length(name) BETWEEN 1 AND 60", name="ck_habits_name"),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(op.f("ix_habits_user_id"), "habits", ["user_id"])

    op.create_table(
        "habit_logs",
        sa.Column("user_id", sa.UUID(), nullable=False),
        sa.Column("habit_id", sa.UUID(), nullable=False),
        sa.Column("log_date", sa.Date(), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False),
        sa.Column("minutes", sa.Integer(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("id", sa.UUID(), server_default=sa.text("gen_random_uuid()"), nullable=False),
        sa.CheckConstraint("status IN ('two_minute','continued','skipped')", name="ck_habit_logs_status"),
        sa.ForeignKeyConstraint(["habit_id"], ["habits.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(op.f("ix_habit_logs_user_id"), "habit_logs", ["user_id"])
    op.create_index(op.f("ix_habit_logs_habit_id"), "habit_logs", ["habit_id"])
    op.create_index(op.f("ix_habit_logs_log_date"), "habit_logs", ["log_date"])

    op.create_table(
        "urge_logs",
        sa.Column("user_id", sa.UUID(), nullable=False),
        sa.Column("occurred_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("trigger", sa.String(length=16), nullable=False),
        sa.Column("action", sa.String(length=16), nullable=False),
        sa.Column("resisted", sa.Boolean(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("id", sa.UUID(), server_default=sa.text("gen_random_uuid()"), nullable=False),
        sa.CheckConstraint(
            "trigger IN ('bored','tired','anxious','habit','lonely','other')",
            name="ck_urge_logs_trigger",
        ),
        sa.CheckConstraint("action IN ('substitute','scroll')", name="ck_urge_logs_action"),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(op.f("ix_urge_logs_user_id"), "urge_logs", ["user_id"])
    op.create_index(op.f("ix_urge_logs_occurred_at"), "urge_logs", ["occurred_at"])

    op.create_table(
        "environment_items",
        sa.Column("user_id", sa.UUID(), nullable=False),
        sa.Column("label", sa.String(length=120), nullable=False),
        sa.Column("sort_order", sa.Integer(), server_default="0", nullable=False),
        sa.Column("active", sa.Boolean(), server_default="true", nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("id", sa.UUID(), server_default=sa.text("gen_random_uuid()"), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(op.f("ix_environment_items_user_id"), "environment_items", ["user_id"])

    op.create_table(
        "environment_checks",
        sa.Column("user_id", sa.UUID(), nullable=False),
        sa.Column("item_id", sa.UUID(), nullable=False),
        sa.Column("check_date", sa.Date(), nullable=False),
        sa.Column("done", sa.Boolean(), server_default="false", nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("id", sa.UUID(), server_default=sa.text("gen_random_uuid()"), nullable=False),
        sa.ForeignKeyConstraint(["item_id"], ["environment_items.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("user_id", "item_id", "check_date", name="uq_env_check_user_item_date"),
    )
    op.create_index(op.f("ix_environment_checks_user_id"), "environment_checks", ["user_id"])
    op.create_index(op.f("ix_environment_checks_item_id"), "environment_checks", ["item_id"])
    op.create_index(op.f("ix_environment_checks_check_date"), "environment_checks", ["check_date"])


def downgrade() -> None:
    op.drop_table("environment_checks")
    op.drop_table("environment_items")
    op.drop_table("urge_logs")
    op.drop_table("habit_logs")
    op.drop_table("habits")
    op.drop_column("users", "identity_statement")
