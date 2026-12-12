import re
from datetime import date, datetime, timedelta, timezone
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.models.activity import Activity
from app.models.summary import Summary
from app.models.user import User
from app.services import habits as habit_service
from app.services import plans as plan_service
from app.services import stats
from app.services.llm import JsonLlm, LlmError

SUMMARY_PROMPT_VERSION = "m4-v4"

SYSTEM_PROMPT = """你是中文行为复盘助手。基于用户一个周期的活动数据，输出一段带固定分节的复盘，只输出 json：{"content":"..."}。
content 必须按以下五节输出，每节以【标题】开头：
【上期对照】上期复盘的建议/观察点；本期数据是否改善；没有上期复盘就写“上期没有复盘，本期建立基线”。
【本期事实】时间去向、次数、时长、情绪；引用具体日期和时段。如果提供了计划数据，必须写明计划完成情况；没有计划就写“本期没有设置计划”。如果提供了手机使用数据，必须对比“手机统计的短视频时长”和“用户自己记录的刷视频时长”，指出记录是否偏低；同时引用两分钟启动、冲动延迟和环境配置数据。
【正负模式】正面：…；负面：…；各引用具体记录。如果出现“该做/想做”被“刷手机/刷视频”替代的情况，明确指出替代关系和触发场景；有计划数据时说明计划被什么替代。
【建议】1. 触发场景：…；动作：…（10 分钟内能启动）；怎么衡量：…（1–3 条）。至少一条用「如果…就…」：如果卡住/想逃避，就…
【下期观察】一个可量化的观察点。
要求：只基于提供的数据，不编造；不诊断、不说教、不贴人格标签；建议避免“少玩手机”这类泛泛而谈；如果出现“太难/不想做/卡住”等描述，指出难度触发点，并给 10 分钟内能启动的最小动作；全文 300–600 字。"""


class InsufficientDataError(Exception):
    pass


class SummaryError(Exception):
    pass


def _bounds(period_type: str, period_start: date, timezone_name: str):
    if period_type == "day":
        start = stats.day_bounds_for(period_start, timezone_name)[0]
        end = stats.day_bounds_for(period_start + timedelta(days=1), timezone_name)[0]
        return start, end
    if period_type == "week":
        return stats.week_bounds(period_start, timezone_name)
    # 月口径以自然月为准：先把起始日归一到当月 1 号，避免用户传月中日期造成歧义
    month_start = period_start.replace(day=1)
    start, end, _, _ = stats.month_bounds(month_start.strftime("%Y-%m"), timezone_name)
    return start, end


def normalize_period_start(period_type: str, period_start: date) -> date:
    if period_type == "week":
        return period_start - timedelta(days=period_start.weekday())
    if period_type == "month":
        return period_start.replace(day=1)
    return period_start


def _previous_bounds(period_type: str, period_start: date, timezone_name: str):
    if period_type == "day":
        return _bounds("day", period_start - timedelta(days=1), timezone_name)
    if period_type == "week":
        return _bounds("week", period_start - timedelta(days=7), timezone_name)
    first = period_start.replace(day=1)
    previous_month = (first - timedelta(days=1)).replace(day=1)
    return _bounds("month", previous_month, timezone_name)


def _previous_period_start(period_type: str, period_start: date) -> date:
    if period_type == "day":
        return period_start - timedelta(days=1)
    if period_type == "week":
        return period_start - timedelta(days=7)
    return (period_start.replace(day=1) - timedelta(days=1)).replace(day=1)


def _period_end_date(period_type: str, period_start: date) -> date:
    if period_type == "day":
        return period_start
    if period_type == "week":
        return period_start + timedelta(days=6)
    next_month = (period_start.replace(day=1) + timedelta(days=32)).replace(day=1)
    return next_month - timedelta(days=1)


async def _previous_review_text(
    session: AsyncSession, user: User, period_type: str, period_start: date
) -> str:
    previous_start = _previous_period_start(period_type, period_start)
    row = await session.scalar(
        select(Summary).where(
            Summary.user_id == user.id,
            Summary.period_type == period_type,
            Summary.period_start == previous_start,
        )
    )
    return row.content[:800] if row else "无"


def _time_label(activity: Activity, timezone_name: str) -> str:
    local = activity.occurred_at.astimezone(ZoneInfo(timezone_name))
    if activity.time_precision == "minute":
        return local.strftime("%m/%d %H:%M")
    if activity.time_precision == "hour":
        return f"{local.strftime('%m/%d')} {local.hour} 点左右"
    if activity.time_precision == "period":
        labels = {"morning": "上午", "afternoon": "下午", "evening": "晚上", "night": "夜里"}
        return f"{local.strftime('%m/%d')} {labels.get(activity.time_of_day, '未注明')}"
    if activity.time_precision == "day":
        return f"{local.strftime('%m/%d')} 当天"
    return "未注明"


SECTION_RE = re.compile(r"^【([^】]+)】\s*(.*)$")


def split_sections(content: str) -> list[dict]:
    sections: list[dict] = []
    current: dict | None = None
    for raw_line in content.splitlines():
        line = raw_line.strip()
        match = SECTION_RE.match(line)
        if match:
            if current:
                sections.append(current)
            current = {"title": match.group(1).strip(), "body": match.group(2).strip()}
        elif current:
            current["body"] = f"{current['body']}\n{line}".strip()
    if current:
        sections.append(current)
    return [item for item in sections if item["title"] and item["body"]]


async def generate_summary(
    session: AsyncSession,
    user: User,
    period_type: str,
    period_start: date,
    llm: JsonLlm,
    force: bool = False,
) -> Summary:
    settings = get_settings()
    # 同一周期的不同起始日（如月中任意一天）必须落到同一个 key，否则会重复计费
    period_start = normalize_period_start(period_type, period_start)
    start, end = _bounds(period_type, period_start, user.timezone)
    activities = await stats.fetch_activities(session, user, start, end)
    if len(activities) < 2:
        raise InsufficientDataError

    previous_start, previous_end = _previous_bounds(period_type, period_start, user.timezone)
    previous_activities = await stats.fetch_activities(
        session, user, previous_start, previous_end
    )
    previous_summary = stats.period_summary(previous_activities)

    latest = max((item.updated_at for item in activities), default=None)
    existing = await session.scalar(
        select(Summary).where(
            Summary.user_id == user.id,
            Summary.period_type == period_type,
            Summary.period_start == period_start,
        )
    )
    if existing and not force:
        if latest is None or (existing.source_updated_at and existing.source_updated_at >= latest):
            return existing

    summary_data = stats.aggregate(activities)
    behaviors = stats.group_by_behavior(activities, user.timezone)
    behavior_lines = []
    for key, item in sorted(
        behaviors.items(),
        key=lambda pair: (
            -(pair[1]["did_count"] + pair[1]["did_not_count"]),
            -pair[1]["duration_minutes"],
            pair[0],
        ),
    )[:20]:
        slots = " ".join(
            f"{stats.SLOT_LABELS[slot]}(did{item['by_time_of_day'][slot]['did_count']}/"
            f"{item['by_time_of_day'][slot]['duration_minutes']}m,"
            f"not{item['by_time_of_day'][slot]['did_not_count']})"
            for slot in stats.TIME_SLOTS
        )
        behavior_lines.append(
            f"- {key} / {item['category']} / did {item['did_count']} 次 "
            f"{item['duration_minutes']} 分钟 / did_not {item['did_not_count']} 次 / 时段 {slots}"
        )

    recent_lines = []
    for activity in reversed(activities[-30:]):
        if activity.duration_minutes is not None:
            duration_text = f"{activity.duration_minutes} 分钟"
        elif activity.behavior_kind == "did_not":
            duration_text = "忍住"
        else:
            duration_text = "未知"
        detail = f" / 上下文：{activity.detail}" if activity.detail else ""
        tags = f" / 标签：{','.join(activity.tags)}" if activity.tags else ""
        outcomes = f" / 效果：{','.join(activity.outcomes)}" if activity.outcomes else ""
        recent_lines.append(
            f"- {_time_label(activity, user.timezone)} {activity.title} / "
            f"{activity.category} / {activity.behavior_kind} / "
            f"{duration_text}{outcomes}{detail}{tags}"
        )

    previous_review = await _previous_review_text(session, user, period_type, period_start)
    if period_type == "day":
        plan = await plan_service.get_plan(session, user, period_start)
        if plan is None:
            plan_text = "无（今天没有设置计划）"
        else:
            expected = (
                f"，预计 {plan.expected_minutes} 分钟"
                if plan.expected_minutes is not None
                else ""
            )
            blocker = f"，原因：{plan.blocker}" if plan.blocker else ""
            plan_text = f"{plan.title}，状态：{plan.status}{expected}{blocker}"
    else:
        plan_summary = await plan_service.summarize_plans(
            session, user, period_start, _period_end_date(period_type, period_start)
        )
        plan_text = (
            f"计划 {plan_summary.planned} 件，完成 {plan_summary.done}，"
            f"部分 {plan_summary.partial}，未完成 {plan_summary.missed}，"
            f"完成率 {plan_summary.completion_rate}"
        )
        if plan_summary.top_blocker:
            plan_text += f"，最常见原因：{plan_summary.top_blocker}"
    habit_summary = await habit_service.summary(
        session,
        user,
        period_start,
        _period_end_date(period_type, period_start),
    )
    if habit_summary.short_video_minutes == 0 and habit_summary.unlock_count == 0:
        usage_text = "本期没有手机使用数据"
    else:
        usage_text = (
            f"手机统计短视频 {habit_summary.short_video_minutes} 分钟，"
            f"解锁 {habit_summary.unlock_count} 次；"
            f"用户自己记录刷视频 {habit_summary.recorded_video_minutes} 分钟"
        )
    habit_text = (
        f"两分钟启动 {habit_summary.two_minute_count} 次，"
        f"冲动 {habit_summary.urge_count} 次（延迟 {habit_summary.resisted_count} 次），"
        f"环境已配置 {habit_summary.environment_completed}/{habit_summary.environment_total}，"
        f"身份票 {habit_summary.votes}"
    )
    payload = (
        f"周期：{period_type}，起始：{period_start.isoformat()}\n"
        f"活动数：{len(activities)}，分类：{summary_data['categories']}\n"
        f"情绪均值：{summary_data['mood_average']}，自律：{summary_data['self_control_count']}，"
        f"未完成：{summary_data['missed_count']}\n"
        f"计划：{plan_text}\n"
        f"手机使用：{usage_text}\n"
        f"习惯：{habit_text}\n"
        f"上一周期：{previous_summary}\n"
        f"行为聚合：\n" + "\n".join(behavior_lines) + "\n"
        f"最近活动（按时间倒序，最多 30 条）：\n" + "\n".join(recent_lines) + "\n"
        f"上期复盘（原文，最多 800 字）：\n{previous_review}\n"
    )
    try:
        raw = await llm.complete_json(
            [
                {"role": "system", "content": SYSTEM_PROMPT},
                {"role": "user", "content": payload},
            ]
        )
        if not isinstance(raw, dict):
            raise SummaryError("模型返回结构不合法")
        content = raw.get("content", "")
        if not isinstance(content, str):
            raise SummaryError("模型返回结构不合法")
        content = content.strip()
    except LlmError as error:
        raise SummaryError(str(error)) from error
    if len(content) < 80:
        raise SummaryError("总结内容过短")

    if existing is None:
        existing = Summary(
            user_id=user.id,
            period_type=period_type,
            period_start=period_start,
            content=content,
            model=settings.llm_model,
            prompt_version=SUMMARY_PROMPT_VERSION,
            source_updated_at=latest,
        )
        session.add(existing)
    else:
        existing.content = content
        existing.model = settings.llm_model
        existing.prompt_version = SUMMARY_PROMPT_VERSION
        existing.source_updated_at = latest
        # 列上有 server_default，覆盖时显式赋值才会真的刷新时间
        existing.generated_at = datetime.now(timezone.utc)
    await session.commit()
    await session.refresh(existing)
    return existing


def is_stale(summary: Summary, activities: list[Activity]) -> bool:
    latest = max((item.updated_at for item in activities), default=None)
    if latest is None or summary.source_updated_at is None:
        return False
    return latest > summary.source_updated_at
