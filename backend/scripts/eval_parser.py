"""用真实 LLM 跑评测集，输出准确率。需要 LLM_API_KEY。

用法：cd backend && uv run python scripts/eval_parser.py
"""
import asyncio
import json
import sys
from pathlib import Path

# 直接以脚本方式运行时 sys.path[0] 是 scripts/，需要把 backend/ 加进来才能 import app
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.config import get_settings  # noqa: E402
from app.services import parser  # noqa: E402
from app.services.llm import HttpJsonLlm  # noqa: E402

FIXTURE = Path(__file__).resolve().parents[1] / "tests" / "fixtures" / "parse_cases.jsonl"


class _User:
    timezone = "Asia/Shanghai"


def _matches(activity: dict, case: dict) -> bool:
    expected_kind = case["expect_kind"]
    if activity.get("behavior_kind") != expected_kind:
        return False

    keywords = [part for part in str(case["expect_keyword"]).split("|") if part]
    haystack = (
        activity.get("title", "")
        + str(activity.get("behavior_key", ""))
        + " ".join(activity.get("tags", []))
    )
    if not any(keyword in haystack for keyword in keywords):
        return False

    expected_category = case.get("expect_category")
    if expected_category and activity.get("category") != expected_category:
        return False

    duration = activity.get("duration_minutes")
    expected_duration = case.get("expect_duration")
    if expected_duration is not None and duration != expected_duration:
        return False
    if case.get("expect_no_duration") and duration is not None:
        return False
    minimum = case.get("expect_duration_min")
    if minimum is not None and (duration is None or duration < minimum):
        return False
    maximum = case.get("expect_duration_max")
    if maximum is not None and (duration is None or duration > maximum):
        return False
    return True


async def main() -> int:
    settings = get_settings()
    if not settings.llm_api_key:
        print("LLM_API_KEY 未配置，无法运行真实评估")
        return 1
    llm = HttpJsonLlm(
        base_url=settings.llm_base_url,
        api_key=settings.llm_api_key,
        model=settings.llm_model,
        timeout_seconds=settings.llm_timeout_seconds,
    )
    cases = [json.loads(line) for line in FIXTURE.read_text(encoding="utf-8").splitlines() if line.strip()]
    passed = 0
    from datetime import datetime, timezone

    for case in cases:
        try:
            recent = [
                {
                    "title": item,
                    "category": "",
                    "behavior_key": "",
                    "duration_minutes": None,
                    "occurred_at": datetime.now(timezone.utc),
                }
                for item in case.get("context", [])
            ]
            activities = await parser.parse_text(
                llm,
                case["text"],
                _User(),
                datetime.now(timezone.utc),
                recent=recent or None,
            )
        except parser.ParseError as error:
            print(f"FAIL parse error: {case['text']} -> {error}")
            continue
        expected_kind = case["expect_kind"]
        if expected_kind is None:
            ok = len(activities) == 0
        else:
            ok = any(_matches(activity, case) for activity in activities)
        if ok:
            passed += 1
        else:
            print(f"FAIL: {case['text']} -> {activities}")
    accuracy = passed / len(cases)
    print(f"accuracy={accuracy:.0%} ({passed}/{len(cases)})")
    return 0 if accuracy >= 0.9 else 1


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
