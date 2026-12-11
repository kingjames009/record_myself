import json
from datetime import datetime, timedelta

from pydantic import ValidationError

from app.models.user import User
from app.schemas.llm import LlmResult
from app.services import prompt
from app.services.llm import JsonLlm, LlmError

PROMPT_VERSION = prompt.PROMPT_VERSION
NEAR_NOW_WINDOW = timedelta(seconds=300)


class ParseError(Exception):
    pass


def _normalize_near_now(activity: dict, now: datetime) -> dict:
    """把 5 分钟内、time_of_day 仍为 unknown 的活动落成 (now, minute, exact)。

    day 精度表示整天，不参与；函数就地修改并返回传入的 dict。
    `now` 必须是 aware datetime。
    """
    if activity.get("time_of_day") != "unknown":
        return activity
    if activity.get("time_precision") == "day":
        return activity  # 整天记录不改成具体时刻
    occurred_at = activity.get("occurred_at")
    if not isinstance(occurred_at, datetime):
        return activity
    if abs(occurred_at - now) <= NEAR_NOW_WINDOW:
        activity["occurred_at"] = now
        activity["time_precision"] = "minute"
        activity["time_of_day"] = "exact"
    return activity


async def parse_text(
    llm: JsonLlm,
    text: str,
    user: User,
    now: datetime,
    recent: list[dict] | None = None,
) -> list[dict]:
    messages = prompt.build_messages(
        text, now=now, timezone_name=user.timezone, recent=recent
    )
    last_errors = ""

    for attempt in range(2):
        try:
            raw = await llm.complete_json(messages)
        except LlmError as error:
            raise ParseError(str(error)) from error

        try:
            result = LlmResult.model_validate(raw)
            return [_normalize_near_now(activity.model_dump(), now) for activity in result.activities]
        except ValidationError as error:
            last_errors = json.dumps(
                error.errors(include_url=False, include_input=False), ensure_ascii=False
            )
            if attempt == 0:
                messages = messages + [
                    {"role": "assistant", "content": json.dumps(raw, ensure_ascii=False)},
                    {
                        "role": "user",
                        "content": f"输出不符合约定 schema：{last_errors}。请修正后只输出 JSON。",
                    },
                ]

    raise ParseError(f"模型输出两次都不符合约定：{last_errors}")
