from datetime import date, timedelta

from app.services.daytime import day_bounds_utc


def test_day_bounds_use_user_timezone():
    start, end = day_bounds_utc(date(2026, 11, 16), "Asia/Shanghai")
    assert start.isoformat() == "2026-11-15T16:00:00+00:00"
    assert end.isoformat() == "2026-11-16T16:00:00+00:00"


def test_day_bounds_are_half_open():
    start, end = day_bounds_utc(date(2026, 11, 16), "UTC")
    assert end - start == timedelta(days=1)
