import asyncio
import uuid
from datetime import date, datetime, timedelta, timezone

from sqlalchemy import and_, exists, or_, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.models.activity import Activity
from app.models.entry import Entry
from app.models.user import User
from app.services import normalization, parser
from app.services.daytime import day_bounds_utc
from app.services.llm import JsonLlm
from app.services.parser import ParseError


def _to_activity(entry: Entry, user: User, item: dict) -> Activity:
    """把解析器返回的 dict 映射成 Activity，create / update 共用。"""
    item = normalization.canonicalize_activity(item)
    return Activity(
        entry_id=entry.id,
        user_id=user.id,
        occurred_at=item.get("occurred_at") or datetime.now(timezone.utc),
        time_precision=item.get("time_precision", "period"),
        time_of_day=item.get("time_of_day", "unknown"),
        title=item["title"],
        behavior_kind=item.get("behavior_kind", "did"),
        behavior_key=item.get("behavior_key"),
        category=item.get("category", "其他"),
        tags=item.get("tags", []),
        detail=item.get("detail"),
        duration_minutes=item.get("duration_minutes"),
        components=item.get("components", []),
        outcomes=item.get("outcomes", []),
        intensity=item.get("intensity", "unknown"),
        mood_score=item.get("mood_score"),
        mood_label=item.get("mood_label"),
        valence=item.get("valence"),
        source="ai",
        prompt_version=parser.PROMPT_VERSION,
    )


async def _recent_context(
    session: AsyncSession,
    user: User,
    now: datetime,
    exclude_entry_id: uuid.UUID | None = None,
) -> list[dict]:
    """取最近 6 小时的 did 活动，供解析器理解省略和指代。"""
    statement = select(Activity).where(
        Activity.user_id == user.id,
        Activity.deleted_at.is_(None),
        Activity.behavior_kind == "did",
        Activity.occurred_at >= now - timedelta(hours=6),
        Activity.occurred_at <= now,
    )
    if exclude_entry_id is not None:
        statement = statement.where(Activity.entry_id != exclude_entry_id)
    statement = statement.order_by(Activity.occurred_at.desc()).limit(3)
    activities = list(await session.scalars(statement))
    activities.reverse()
    return [
        {
            "title": item.title,
            "category": item.category,
            "behavior_key": item.behavior_key,
            "duration_minutes": item.duration_minutes,
            "occurred_at": item.occurred_at,
        }
        for item in activities
    ]


async def create_entry(
    session: AsyncSession,
    user: User,
    text: str,
    request_id: str,
    client_tz: str | None,
    llm: JsonLlm,
) -> tuple[Entry, bool]:
    now = datetime.now(timezone.utc)
    # rollback 会让 user 实例过期，这里先取出 id，避免回查时触发同步懒加载（MissingGreenlet）
    user_id = user.id
    entry = Entry(
        user_id=user_id,
        raw_text=text,
        request_id=request_id,
        input_at=now,
        client_tz=client_tz,
        status="parsing",
        llm_model=None,
        prompt_version=None,
    )
    session.add(entry)
    try:
        # 先把 parsing 状态落库：解析发生在事务之外，LLM 超时不会把整条记录回滚掉
        await session.commit()
    except IntegrityError:
        # 并发同 request_id 时唯一索引会拒绝第二条插入。赢家可能还在解析中，
        # 这里最多等 2 秒（10 × 0.2s）让它把状态从 parsing 落成 parsed/failed，
        # 避免把半成品（缺 activities）返回给客户端。
        await session.rollback()
        existing = None
        for _ in range(10):
            existing = await session.scalar(
                select(Entry)
                .where(
                    Entry.user_id == user_id,
                    Entry.request_id == request_id,
                    Entry.deleted_at.is_(None),
                )
                # 首次查询后对象已进 identity map，不刷新会一直读到陈旧的 parsing
                .execution_options(populate_existing=True)
            )
            if existing is not None and existing.status != "parsing":
                return existing, True
            await asyncio.sleep(0.2)
        if existing is not None:
            return existing, True
        raise

    status = "parsed"
    error_message: str | None = None
    parsed: list[dict] = []
    try:
        recent = await _recent_context(session, user, now, exclude_entry_id=entry.id)
        parsed = await parser.parse_text(llm, text, user, now, recent=recent)
    except ParseError as error:
        # 解析失败也要留下原文：entry 落 failed，便于后续重解析
        status = "failed"
        error_message = str(error)[:200]
    except Exception:
        # 未预期异常同样兜底成 failed，既不冒泡成 500 也不回显内部细节
        status = "failed"
        error_message = "内部错误"

    session.add_all([_to_activity(entry, user, item) for item in parsed])
    entry.status = status
    entry.error_message = error_message
    # 失败也记录这次尝试用的模型与提示词版本，便于排查
    entry.llm_model = get_settings().llm_model
    entry.prompt_version = parser.PROMPT_VERSION
    entry.parsed_at = now if status == "parsed" else None
    await session.commit()
    await session.refresh(entry, ["activities"])
    return entry, False


async def get_entry(session: AsyncSession, user: User, entry_id: uuid.UUID) -> Entry | None:
    return await session.scalar(
        select(Entry).where(
            Entry.id == entry_id, Entry.user_id == user.id, Entry.deleted_at.is_(None)
        )
    )


async def update_entry_text(
    session: AsyncSession, user: User, entry: Entry, text: str, llm: JsonLlm
) -> Entry:
    now = datetime.now(timezone.utc)

    # 用户编辑先落库（短事务）：即使解析超时/失败，新原文也不会丢
    entry.raw_text = text
    await session.commit()

    try:
        recent = await _recent_context(session, user, now, exclude_entry_id=entry.id)
        parsed = await parser.parse_text(llm, text, user, now, recent=recent)
        status = "parsed"
        error_message: str | None = None
    except ParseError as error:
        parsed = []
        status = "failed"
        error_message = str(error)[:200]
    except Exception:
        # 未预期异常同样兜底成 failed，既不冒泡成 500 也不回显内部细节
        parsed = []
        status = "failed"
        error_message = "内部错误"

    # 旧 AI 活动对应旧原文，失败时同样要删；用户手工录入的活动（manual）始终保留
    await session.execute(
        Activity.__table__.delete().where(
            Activity.entry_id == entry.id, Activity.source == "ai"
        )
    )
    if status == "parsed":
        session.add_all([_to_activity(entry, user, item) for item in parsed])

    entry.status = status
    entry.error_message = error_message
    entry.llm_model = get_settings().llm_model
    entry.prompt_version = parser.PROMPT_VERSION
    entry.parsed_at = now if status == "parsed" else None
    await session.commit()
    await session.refresh(entry, ["activities"])
    return entry


async def reparse_entry(
    session: AsyncSession, user: User, entry: Entry, llm: JsonLlm
) -> Entry:
    now = datetime.now(timezone.utc)
    try:
        recent = await _recent_context(session, user, now, exclude_entry_id=entry.id)
        parsed = await parser.parse_text(llm, entry.raw_text, user, now, recent=recent)
        status = "parsed"
        error_message: str | None = None
    except ParseError as error:
        # 原文没变，旧 AI 结果仍然有效：失败时保留，避免用户丢掉已解析的数据
        parsed = []
        status = "failed"
        error_message = str(error)[:200]
    except Exception:
        # 未预期异常同样兜底成 failed，既不冒泡成 500 也不回显内部细节
        parsed = []
        status = "failed"
        error_message = "内部错误"

    if status == "parsed":
        await session.execute(
            Activity.__table__.delete().where(
                Activity.entry_id == entry.id, Activity.source == "ai"
            )
        )
        session.add_all([_to_activity(entry, user, item) for item in parsed])

    entry.status = status
    entry.error_message = error_message
    entry.llm_model = get_settings().llm_model
    entry.prompt_version = parser.PROMPT_VERSION
    entry.parsed_at = now if status == "parsed" else None
    await session.commit()
    await session.refresh(entry, ["activities"])
    return entry


async def soft_delete_entry(session: AsyncSession, entry: Entry) -> None:
    # FR-EDIT-4：删除条目时级联软删其名下所有未删活动，避免活动成为孤儿
    now = datetime.now(timezone.utc)
    entry.deleted_at = now
    await session.execute(
        update(Activity)
        .where(Activity.entry_id == entry.id, Activity.deleted_at.is_(None))
        .values(deleted_at=now)
    )
    await session.commit()


async def list_entries_for_day(
    session: AsyncSession, user: User, day: date, limit: int = 20, cursor: datetime | None = None
) -> list[Entry]:
    start, end = day_bounds_utc(day, user.timezone)
    stmt = (
        select(Entry)
        .where(
            Entry.user_id == user.id,
            Entry.deleted_at.is_(None),
            Entry.input_at >= start,
            Entry.input_at < end,
        )
        .order_by(Entry.input_at.desc(), Entry.id.desc())
        .limit(limit)
    )
    if cursor is not None:
        stmt = stmt.where(Entry.input_at < cursor)
    result = await session.scalars(stmt)
    return list(result)


async def list_pending_entries_for_day(
    session: AsyncSession, user: User, day: date
) -> list[Entry]:
    """记录当天、需要用户处理的条目：失败，或 parsed 且没有未删除活动。"""
    start, end = day_bounds_utc(day, user.timezone)
    active_activity = exists().where(
        Activity.entry_id == Entry.id,
        Activity.deleted_at.is_(None),
    )
    statement = (
        select(Entry)
        .where(
            Entry.user_id == user.id,
            Entry.deleted_at.is_(None),
            Entry.input_at >= start,
            Entry.input_at < end,
            or_(
                Entry.status == "failed",
                and_(Entry.status == "parsed", ~active_activity),
            ),
        )
        .order_by(Entry.input_at.asc(), Entry.id.asc())
    )
    return list(await session.scalars(statement))
