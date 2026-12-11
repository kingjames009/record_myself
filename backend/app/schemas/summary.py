from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, Field

PeriodType = Literal["day", "week", "month"]


class GenerateSummaryRequest(BaseModel):
    period_type: PeriodType
    period_start: date
    force: bool = False


class SummarySection(BaseModel):
    title: str
    body: str


class SummaryOut(BaseModel):
    period_type: str
    period_start: date
    content: str
    sections: list[SummarySection] = Field(default_factory=list)
    model: str
    generated_at: datetime
    stale: bool
