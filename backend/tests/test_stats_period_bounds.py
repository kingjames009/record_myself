from datetime import date

from app.services import stats


def test_week_bounds_and_previous():
    start, end, prev_start, prev_end = stats.period_bounds("week", date(2026, 11, 18))
    assert (start, end) == (date(2026, 11, 16), date(2026, 11, 22))
    assert (prev_start, prev_end) == (date(2026, 11, 9), date(2026, 11, 15))


def test_month_bounds_previous_and_january():
    start, end, prev_start, prev_end = stats.period_bounds("month", date(2026, 1, 15))
    assert (start, end) == (date(2026, 1, 1), date(2026, 1, 31))
    assert (prev_start, prev_end) == (date(2025, 12, 1), date(2025, 12, 31))


def test_year_bounds():
    start, end, prev_start, prev_end = stats.period_bounds("year", date(2026, 6, 1))
    assert (start, end) == (date(2026, 1, 1), date(2026, 12, 31))
    assert (prev_start, prev_end) == (date(2025, 1, 1), date(2025, 12, 31))


def test_trend_starts_for_week_and_year():
    weeks = stats.trend_period_starts("week", date(2026, 11, 16))
    assert len(weeks) == 8
    assert weeks[0] == date(2026, 9, 28)
    assert weeks[-1] == date(2026, 11, 16)

    years = stats.trend_period_starts("year", date(2026, 1, 1))
    assert years == [
        date(2022, 1, 1),
        date(2023, 1, 1),
        date(2024, 1, 1),
        date(2025, 1, 1),
        date(2026, 1, 1),
    ]


def test_date_range_utc_is_inclusive_of_end_date():
    start, end = stats.date_range_utc(
        date(2026, 11, 16), date(2026, 11, 16), "Asia/Shanghai"
    )
    assert start.isoformat() == "2026-11-15T16:00:00+00:00"
    assert end.isoformat() == "2026-11-16T16:00:00+00:00"
