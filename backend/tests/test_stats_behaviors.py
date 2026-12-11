from dataclasses import dataclass
from datetime import datetime, timezone
from zoneinfo import ZoneInfo

import pytest

from app.services import stats


@dataclass
class _Activity:
    id: str
    occurred_at: datetime
    title: str
    category: str
    behavior_kind: str = "did"
    behavior_key: str | None = None
    duration_minutes: int | None = None
    time_of_day: str = "unknown"
    time_precision: str = "period"


def _at(hour: int, minute: int = 0) -> datetime:
    return datetime(2026, 11, 16, hour, minute, tzinfo=timezone.utc)


def _local(hour: int, minute: int = 0) -> datetime:
    return datetime(
        2026, 11, 16, hour, minute, tzinfo=ZoneInfo("Asia/Shanghai")
    ).astimezone(timezone.utc)


def test_time_slot_uses_explicit_period():
    activity = _Activity("a", _at(1), "跑步", "运动", time_of_day="morning")
    assert stats.time_slot(activity, "Asia/Shanghai") == "morning"


def test_time_slot_derives_from_local_hour():
    activity = _Activity("a", _at(14, 30), "刷短视频", "休息娱乐", time_of_day="exact")
    assert stats.time_slot(activity, "Asia/Shanghai") == "evening"


def test_time_slot_day_precision_is_unknown_without_unknown_tod():
    # 上海 12:00：若走小时归组会是 afternoon，只有 day 分支能返回 unknown
    activity = _Activity(
        "a", _at(4), "待了一天", "生活", time_of_day="exact", time_precision="day"
    )
    assert stats.time_slot(activity, "Asia/Shanghai") == "unknown"


def test_time_slot_unknown_tod_is_unknown():
    activity = _Activity(
        "a", _at(4), "待了一天", "生活", time_of_day="unknown", time_precision="minute"
    )
    assert stats.time_slot(activity, "Asia/Shanghai") == "unknown"


def test_time_slot_prefers_explicit_slot_over_day():
    activity = _Activity(
        "a", _at(1), "晨跑", "运动", time_of_day="morning", time_precision="day"
    )
    assert stats.time_slot(activity, "Asia/Shanghai") == "morning"


@pytest.mark.parametrize(
    "hour,minute,expected",
    [
        (4, 59, "night"),
        (5, 0, "morning"),
        (11, 59, "morning"),
        (12, 0, "afternoon"),
        (17, 59, "afternoon"),
        (18, 0, "evening"),
        (22, 59, "evening"),
        (23, 0, "night"),
    ],
)
def test_time_slot_local_hour_boundaries(hour, minute, expected):
    activity = _Activity("a", _local(hour, minute), "活动", "其他", time_of_day="exact")
    assert stats.time_slot(activity, "Asia/Shanghai") == expected


def test_group_by_behavior_counts_slots_and_duration():
    items = [
        _Activity(
            "a", _at(14, 30), "刷短视频", "休息娱乐",
            behavior_key="刷短视频", duration_minutes=120, time_of_day="exact",
        ),
        _Activity(
            "b", _at(14, 45), "刷短视频", "休息娱乐",
            behavior_key="刷短视频", duration_minutes=60, time_of_day="exact",
        ),
        _Activity(
            "c", _at(1, 0), "刷短视频", "休息娱乐",
            behavior_key="刷短视频", duration_minutes=30, time_of_day="morning",
        ),
        _Activity(
            "d", _at(2, 0), "没玩手机", "休息娱乐",
            behavior_kind="did_not", behavior_key="玩手机", duration_minutes=45,
            time_of_day="morning",
        ),
    ]
    groups = stats.group_by_behavior(items, "Asia/Shanghai")

    video = groups["刷视频"]
    assert video["did_count"] == 3
    assert video["did_not_count"] == 0
    assert video["duration_minutes"] == 210
    assert video["category"] == "休息娱乐"
    assert video["by_time_of_day"]["evening"] == {
        "did_count": 2,
        "did_not_count": 0,
        "duration_minutes": 180,
    }
    assert video["by_time_of_day"]["morning"]["duration_minutes"] == 30

    phone = groups["玩手机"]
    assert phone["did_not_count"] == 1
    assert phone["duration_minutes"] == 0
    assert phone["by_time_of_day"]["morning"]["did_not_count"] == 1
    assert phone["by_time_of_day"]["morning"]["duration_minutes"] == 0


def test_group_by_behavior_falls_back_to_title_and_keeps_latest():
    items = [
        _Activity("a", _at(2), "练演讲", "学习", duration_minutes=20),
        _Activity("b", _at(1), "练演讲", "学习", duration_minutes=10),
    ]
    group = stats.group_by_behavior(items, "Asia/Shanghai")["练演讲"]
    assert group["did_count"] == 2
    assert group["duration_minutes"] == 30
    assert group["last_occurred_at"] == _at(2)


def test_group_by_behavior_normalizes_keys():
    items = [
        _Activity("a", _at(1), "刷短视频", "休息娱乐"),
        _Activity("b", _at(2), "刷短视频", "休息娱乐", behavior_key="   "),
        _Activity("c", _at(3), "刷短视频", "休息娱乐", behavior_key=" 刷短视频 "),
        _Activity("d", _at(4), "Run", "运动", behavior_key="Run"),
        _Activity("e", _at(5), "run", "运动", behavior_key="run"),
        _Activity("f", _at(6), "   ", "其他"),
    ]
    groups = stats.group_by_behavior(items, "Asia/Shanghai")
    assert set(groups) == {"刷短视频", "刷视频", "run", "未命名"}
    assert groups["刷短视频"]["did_count"] == 2
    assert groups["刷视频"]["did_count"] == 1
    assert groups["run"]["did_count"] == 2


def test_group_by_behavior_category_plurality_and_tie():
    items = [
        _Activity("a", _at(1), "跑步", "运动", behavior_key="跑步"),
        _Activity("b", _at(2), "跑步", "运动", behavior_key="跑步"),
        _Activity("c", _at(3), "跑步", "学习", behavior_key="跑步"),
    ]
    assert stats.group_by_behavior(items, "Asia/Shanghai")["跑步"]["category"] == "运动"

    tie = [
        _Activity("a", _at(1), "混合", "运动", behavior_key="混合"),
        _Activity("b", _at(2), "混合", "学习", behavior_key="混合"),
    ]
    assert stats.group_by_behavior(tie, "Asia/Shanghai")["混合"]["category"] == "学习"


def test_group_by_behavior_slots_shape_and_independence():
    items = [
        _Activity(
            "a", _at(1), "跑步", "运动",
            behavior_key="跑步", duration_minutes=10, time_of_day="morning",
        ),
        _Activity(
            "b", _at(2), "工作", "工作",
            behavior_key="工作", duration_minutes=20, time_of_day="afternoon",
        ),
    ]
    groups = stats.group_by_behavior(items, "Asia/Shanghai")
    assert set(groups["跑步"]["by_time_of_day"]) == set(stats.TIME_SLOTS)
    groups["跑步"]["by_time_of_day"]["morning"]["did_count"] = 99
    assert groups["工作"]["by_time_of_day"]["morning"]["did_count"] == 0


def test_group_by_behavior_empty_input():
    assert stats.group_by_behavior([], "Asia/Shanghai") == {}
