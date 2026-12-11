from dataclasses import dataclass
from datetime import datetime, timezone

from app.services import stats


@dataclass
class _Activity:
    id: str
    occurred_at: datetime
    title: str
    category: str
    behavior_kind: str = "did"
    behavior_key: str | None = None
    tags: list[str] | None = None
    duration_minutes: int | None = None
    mood_score: int | None = None
    valence: str | None = None
    time_of_day: str = "exact"
    time_precision: str = "minute"


def _at(hour: int, minute: int = 0) -> datetime:
    # 2026-11-16 是周一；这里用 UTC 时间，测试里统一按 Asia/Shanghai 归属
    return datetime(2026, 11, 16, hour, minute, tzinfo=timezone.utc)


def _sample() -> list[_Activity]:
    return [
        _Activity("a1", _at(1, 30), "开会", "工作", duration_minutes=120, mood_score=-1),
        _Activity("a2", _at(6, 0), "跑步", "运动", behavior_key="跑步", tags=["跑步"], duration_minutes=30, mood_score=2, valence="positive"),
        _Activity("a3", _at(7, 0), "没玩手机", "休息娱乐", behavior_kind="did_not", behavior_key="玩手机", valence="positive"),
        _Activity("a4", _at(8, 0), "没去健身", "运动", behavior_kind="did_not", behavior_key="健身", valence="negative"),
        _Activity("a5", _at(9, 0), "看剧", "休息娱乐", behavior_key="看剧", duration_minutes=60, valence="negative"),
    ]


def test_category_stats_only_count_did():
    result = stats.aggregate(_sample())
    categories = {item["category"]: item for item in result["categories"]}
    assert categories["运动"]["count"] == 1
    assert categories["运动"]["duration_minutes"] == 30
    assert "休息娱乐" in categories  # 看剧是 did
    assert categories["休息娱乐"]["count"] == 1
    assert categories["休息娱乐"]["duration_minutes"] == 60
    # did_not 的「没玩手机」「没去健身」不进入分类
    assert sum(item["count"] for item in result["categories"]) == 3


def test_mood_average_is_activity_weighted():
    result = stats.aggregate(_sample())
    assert result["mood_average"] == 0.5  # (-1 + 2) / 2


def test_self_control_and_missed():
    result = stats.aggregate(_sample())
    assert result["self_control_count"] == 1
    assert result["missed_count"] == 1
    assert result["self_control_rate"] == 0.5


def test_behavior_comparison_and_valence():
    result = stats.aggregate(_sample())
    comparison = {item["behavior_key"]: item for item in result["behavior_comparison"]}
    assert comparison["玩手机"] == {"behavior_key": "玩手机", "did_count": 0, "did_not_count": 1}
    assert result["valence"] == {
        "positive": 2,
        "neutral": 0,
        "negative": 2,
    }


def test_mood_average_weights_activities_not_days():
    items = [
        _Activity("a", datetime(2026, 11, 16, 2, tzinfo=timezone.utc), "x", "其他", mood_score=2),
        _Activity("b", datetime(2026, 11, 17, 2, tzinfo=timezone.utc), "y", "其他", mood_score=-2),
        _Activity("c", datetime(2026, 11, 17, 3, tzinfo=timezone.utc), "z", "其他", mood_score=-2),
    ]
    assert stats.aggregate(items)["mood_average"] == -0.67


def test_behavior_comparison_both_sides():
    items = [
        _Activity("a", datetime(2026, 11, 16, 2, tzinfo=timezone.utc), "玩手机", "休息娱乐", behavior_key="玩手机"),
        _Activity("b", datetime(2026, 11, 17, 2, tzinfo=timezone.utc), "没玩手机", "休息娱乐", behavior_kind="did_not", behavior_key="玩手机"),
    ]
    result = {item["behavior_key"]: item for item in stats.aggregate(items)["behavior_comparison"]}
    assert result["玩手机"] == {"behavior_key": "玩手机", "did_count": 1, "did_not_count": 1}


def test_top_tags_only_did():
    result = stats.aggregate(_sample())
    assert result["top_tags"] == [{"tag": "跑步", "count": 1}]


def test_empty_period():
    result = stats.aggregate([])
    assert result["categories"] == []
    assert result["mood_average"] is None
    assert result["self_control_rate"] is None
    assert result["behavior_comparison"] == []
    assert result["valence"] == {"positive": 0, "neutral": 0, "negative": 0}


def test_video_aliases_merge_in_grouping():
    items = [
        _Activity("a", _at(2), "看短视频", "休息娱乐", behavior_key="看短视频", duration_minutes=10),
        _Activity("b", _at(3), "刷短视频", "休息娱乐", behavior_key="刷短视频", duration_minutes=20),
    ]
    groups = stats.group_by_behavior(items, "Asia/Shanghai")
    assert set(groups) == {"刷视频"}
    assert groups["刷视频"]["did_count"] == 2
    assert groups["刷视频"]["duration_minutes"] == 30


def test_category_totals_and_missing_duration():
    items = [
        _Activity("a", _at(2), "看短视频", "休息娱乐", behavior_key="看短视频", duration_minutes=10),
        _Activity("b", _at(3), "刷短视频", "休息娱乐", behavior_key="刷短视频", duration_minutes=20),
        _Activity("c", _at(4), "玩手机", "休息娱乐", behavior_key="玩手机"),
        _Activity("d", _at(5), "学习视频", "学习", behavior_key="看视频", duration_minutes=30),
    ]
    cats = {item["category"]: item for item in stats.category_totals(items)}
    assert cats["休息娱乐"]["duration_minutes"] == 30
    assert cats["休息娱乐"]["count"] == 3
    assert cats["学习"]["duration_minutes"] == 30
    assert stats.missing_duration_count(items) == 1
