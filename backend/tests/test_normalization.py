from app.services.normalization import canonicalize, canonicalize_activity


def test_leisure_video_aliases_merge():
    for key in ["看视频", "刷视频", "看短视频", "刷短视频", "短视频"]:
        assert canonicalize(key, "休息娱乐") == ("刷视频", "休息娱乐")


def test_learning_video_alias():
    assert canonicalize("看学习视频", "休息娱乐") == ("看学习视频", "学习")
    assert canonicalize("看课程", "其他") == ("看学习视频", "学习")


def test_generic_video_with_learning_hint():
    assert canonicalize("看视频", "休息娱乐", title="看机器学习课程") == (
        "看学习视频",
        "学习",
    )
    assert canonicalize("看视频", "学习") == ("看学习视频", "学习")


def test_phone_aliases():
    assert canonicalize("看手机", "其他") == ("玩手机", "休息娱乐")
    assert canonicalize("玩手机", "休息娱乐") == ("玩手机", "休息娱乐")


def test_other_behavior_unchanged():
    assert canonicalize("跑步", "运动") == ("跑步", "运动")
    assert canonicalize(" 看剧 ", "休息娱乐") == ("看剧", "休息娱乐")
    assert canonicalize(None, "其他") == ("", "其他")


def test_canonicalize_activity_returns_copy():
    item = {"title": "刷短视频", "behavior_key": "刷短视频", "category": "休息娱乐"}
    result = canonicalize_activity(item)
    assert result["behavior_key"] == "刷视频"
    assert item["behavior_key"] == "刷短视频"
