"""day stats window

Revision ID: c8d2e3f4a5b6
Revises: b7c1d2e3f4a5
Create Date: 2026-11-23 20:20:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "c8d2e3f4a5b6"
down_revision: Union[str, Sequence[str], None] = "b7c1d2e3f4a5"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("users", sa.Column("day_window_start", sa.Time(), nullable=True))
    op.add_column("users", sa.Column("day_window_end", sa.Time(), nullable=True))


def downgrade() -> None:
    op.drop_column("users", "day_window_end")
    op.drop_column("users", "day_window_start")
