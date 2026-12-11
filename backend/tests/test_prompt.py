from datetime import datetime, timezone

from app.services import prompt


def test_prompt_version_is_stable():
    assert prompt.PROMPT_VERSION == "m2-v6"


def test_messages_include_core_rules_and_context():
    messages = prompt.build_messages(
        "今天早上起床没有玩手机",
        now=datetime(2026, 11, 16, 1, 30, tzinfo=timezone.utc),
        timezone_name="Asia/Shanghai",
    )
    assert messages[0]["role"] == "system"
    system = messages[0]["content"]
    for rule in ["did_not", "components", "outcomes", "明天", "不得编造", "刚刚"]:
        assert rule in system
    assert "明确钟点（10 点、10:20）→ minute + exact" in system
    assert "「10 点左右」→ hour + exact" in system
    assert "相对时间（刚刚、刚才、N 分钟前、N 小时前）→ minute + exact" in system
    assert "今天且没有更细时间 → 视为刚刚完成（minute + exact + 当前时间）" in system
    assert "完全没有时间词 → 视为刚刚完成（minute + exact + 当前时间）" in system
    assert "time_of_day 对应" in system
    assert system.count("取当天 12:00") == 2
    assert "昨天/更早 → day" in system
    assert 'behavior_key="刷视频"' in system
    assert 'behavior_key="看学习视频"' in system
    assert 'behavior_key="玩手机"' in system
    assert "上下文承接" in system
    assert "最近记录" in system
    user = messages[1]["content"]
    assert "Asia/Shanghai" in user
    assert "今天早上起床没有玩手机" in user
    assert "2026-11-16T09:30:00+08:00" in user


def test_messages_include_recent_context_when_provided():
    messages = prompt.build_messages(
        "又操作了25分钟",
        now=datetime(2026, 11, 16, 1, 30, tzinfo=timezone.utc),
        timezone_name="Asia/Shanghai",
        recent=[
            {
                "title": "学习《动手学深度学习》40分钟",
                "category": "学习",
                "behavior_key": "学习《动手学深度学习》",
                "duration_minutes": 40,
                "occurred_at": datetime(2026, 11, 16, 1, 0, tzinfo=timezone.utc),
            }
        ],
    )
    user = messages[1]["content"]
    assert "最近记录" in user
    assert "09:00 学习《动手学深度学习》40分钟" in user
    assert "学习，40分钟" in user
    assert "当前输入：又操作了25分钟" in user
