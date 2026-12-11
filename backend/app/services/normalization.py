"""行为归一化：把同一行为的常见说法收敛到规范 `behavior_key`。

规则只覆盖视频/手机两类（见 2026-11-19 设计文档）：
- 娱乐视频 → 刷视频 / 休息娱乐
- 学习视频 → 看学习视频 / 学习
- 玩手机/看手机 → 玩手机 / 休息娱乐
其他行为原样返回。
"""

VIDEO_LEISURE = "刷视频"
VIDEO_LEARNING = "看学习视频"
PHONE = "玩手机"

_LEISURE_ALIASES = frozenset({"看视频", "刷视频", "看短视频", "刷短视频", "短视频"})
_LEARNING_ALIASES = frozenset(
    {"看学习视频", "学习视频", "看课程", "看教程", "看讲座", "学习课程"}
)
_PHONE_ALIASES = frozenset({"玩手机", "看手机"})
_LEARNING_HINTS = ("学习", "课程", "教程", "讲座", "网课", "公开课", "知识")


def canonicalize(
    behavior_key: str | None,
    category: str,
    title: str | None = None,
    tags: list[str] | None = None,
    detail: str | None = None,
) -> tuple[str, str]:
    """返回 (规范 behavior_key, 规范 category)；无法识别时原样返回。"""
    key = (behavior_key or "").strip()
    if not key:
        return key, category
    if key in _LEARNING_ALIASES:
        return VIDEO_LEARNING, "学习"
    if key in _LEISURE_ALIASES:
        text = " ".join([title or "", detail or "", *(tags or [])])
        if category == "学习" or any(hint in text for hint in _LEARNING_HINTS):
            return VIDEO_LEARNING, "学习"
        return VIDEO_LEISURE, "休息娱乐"
    if key in _PHONE_ALIASES:
        return PHONE, "休息娱乐"
    return key, category


def canonicalize_activity(item: dict) -> dict:
    """解析结果入库前调用；返回副本，不改原 dict。"""
    key, category = canonicalize(
        item.get("behavior_key"),
        item.get("category", "其他"),
        item.get("title"),
        item.get("tags"),
        item.get("detail"),
    )
    return {**item, "behavior_key": key or None, "category": category}
