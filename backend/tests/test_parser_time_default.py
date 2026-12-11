from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo

from app.services.parser import parse_text


class _User:
    timezone = "Asia/Shanghai"


def _payload(occurred_at: datetime, *, precision: str = "period", tod: str = "unknown"):
    return {
        "activities": [
            {
                "occurred_at": occurred_at.isoformat(),
                "time_precision": precision,
                "time_of_day": tod,
                "title": "壶铃",
                "category": "运动",
                "duration_minutes": 10,
            }
        ]
    }


_NOW = datetime(2026, 11, 18, 10, 24, tzinfo=timezone.utc)


async def test_unknown_near_now_becomes_minute(fake_llm):
    now = _NOW
    occurred = now - timedelta(seconds=30)
    fake_llm.responses = [_payload(occurred)]
    activities = await parse_text(fake_llm, "做了十分钟的壶铃锻炼", _User(), now)
    assert activities[0]["time_precision"] == "minute"
    assert activities[0]["time_of_day"] == "exact"
    assert activities[0]["occurred_at"] == now


async def test_unknown_old_time_is_kept(fake_llm):
    now = _NOW
    old = now - timedelta(hours=5)
    fake_llm.responses = [_payload(old)]
    activities = await parse_text(fake_llm, "上午做了十分钟壶铃", _User(), now)
    assert activities[0]["time_precision"] == "period"
    assert activities[0]["time_of_day"] == "unknown"
    assert activities[0]["occurred_at"] == old


async def test_known_time_of_day_is_not_touched(fake_llm):
    now = datetime(2026, 11, 18, 12, 2, tzinfo=timezone.utc)
    occurred = now - timedelta(minutes=1)
    fake_llm.responses = [_payload(occurred, precision="period", tod="morning")]
    activities = await parse_text(fake_llm, "上午做了十分钟壶铃", _User(), now)
    assert activities[0]["time_precision"] == "period"
    assert activities[0]["time_of_day"] == "morning"
    assert activities[0]["occurred_at"] == occurred


async def test_day_precision_is_not_rewritten(fake_llm):
    now = datetime(2026, 11, 18, 12, 2, tzinfo=timezone.utc)
    occurred = datetime(2026, 11, 18, 12, 0, tzinfo=timezone.utc)
    fake_llm.responses = [_payload(occurred, precision="day", tod="unknown")]
    activities = await parse_text(fake_llm, "在家待了一天", _User(), now)
    assert activities[0]["time_precision"] == "day"
    assert activities[0]["time_of_day"] == "unknown"
    assert activities[0]["occurred_at"] == occurred


async def test_unknown_300_seconds_old_converts(fake_llm):
    now = _NOW
    edge = now - timedelta(seconds=300)
    fake_llm.responses = [_payload(edge)]
    activities = await parse_text(fake_llm, "刚刚做了十分钟壶铃", _User(), now)
    assert activities[0]["time_precision"] == "minute"
    assert activities[0]["time_of_day"] == "exact"
    assert activities[0]["occurred_at"] == now


async def test_unknown_301_seconds_old_is_kept(fake_llm):
    now = _NOW
    edge = now - timedelta(seconds=301)
    fake_llm.responses = [_payload(edge)]
    activities = await parse_text(fake_llm, "刚刚做了十分钟壶铃", _User(), now)
    assert activities[0]["time_precision"] == "period"
    assert activities[0]["time_of_day"] == "unknown"
    assert activities[0]["occurred_at"] == edge


async def test_future_300_seconds_converts(fake_llm):
    now = _NOW
    edge = now + timedelta(seconds=300)
    fake_llm.responses = [_payload(edge)]
    activities = await parse_text(fake_llm, "刚刚做了十分钟壶铃", _User(), now)
    assert activities[0]["time_precision"] == "minute"
    assert activities[0]["time_of_day"] == "exact"
    assert activities[0]["occurred_at"] == now


async def test_future_301_seconds_is_kept(fake_llm):
    now = _NOW
    edge = now + timedelta(seconds=301)
    fake_llm.responses = [_payload(edge)]
    activities = await parse_text(fake_llm, "刚刚做了十分钟壶铃", _User(), now)
    assert activities[0]["time_precision"] == "period"
    assert activities[0]["time_of_day"] == "unknown"
    assert activities[0]["occurred_at"] == edge


async def test_cross_timezone_near_now_converts_to_utc_now(fake_llm):
    now = _NOW
    occurred = (now - timedelta(seconds=60)).astimezone(ZoneInfo("Asia/Shanghai"))
    fake_llm.responses = [_payload(occurred)]
    activities = await parse_text(fake_llm, "刚刚做了十分钟壶铃", _User(), now)
    assert activities[0]["time_precision"] == "minute"
    assert activities[0]["time_of_day"] == "exact"
    assert activities[0]["occurred_at"] == now
    assert activities[0]["occurred_at"].utcoffset() == timedelta(0)


async def test_multi_activity_normalizes_only_unknown_near_now(fake_llm):
    now = datetime(2026, 11, 18, 12, 2, tzinfo=timezone.utc)
    day_time = datetime(2026, 11, 18, 12, 0, tzinfo=timezone.utc)
    near_now = now - timedelta(seconds=30)
    fake_llm.responses = [
        {
            "activities": [
                {
                    "occurred_at": day_time.isoformat(),
                    "time_precision": "day",
                    "time_of_day": "unknown",
                    "title": "在家待了一天",
                    "category": "生活",
                },
                {
                    "occurred_at": near_now.isoformat(),
                    "time_precision": "period",
                    "time_of_day": "unknown",
                    "title": "壶铃",
                    "category": "运动",
                    "duration_minutes": 10,
                },
            ]
        }
    ]
    activities = await parse_text(fake_llm, "在家待了一天，刚刚做了十分钟壶铃", _User(), now)
    assert len(activities) == 2
    assert activities[0]["time_precision"] == "day"
    assert activities[0]["time_of_day"] == "unknown"
    assert activities[0]["occurred_at"] == day_time
    assert activities[1]["time_precision"] == "minute"
    assert activities[1]["time_of_day"] == "exact"
    assert activities[1]["occurred_at"] == now
