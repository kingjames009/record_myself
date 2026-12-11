import json
from pathlib import Path

FIXTURE = Path(__file__).parent / "fixtures" / "parse_cases.jsonl"


def test_fixture_has_78_cases_and_valid_json():
    lines = [line for line in FIXTURE.read_text(encoding="utf-8").splitlines() if line.strip()]
    assert len(lines) == 78
    for line in lines:
        payload = json.loads(line)
        assert isinstance(payload["text"], str) and payload["text"]
        assert "expect_kind" in payload and "expect_keyword" in payload
        if "context" in payload:
            assert isinstance(payload["context"], list)
            assert all(isinstance(item, str) for item in payload["context"])
        if "expect_category" in payload:
            assert isinstance(payload["expect_category"], str)
        if "expect_duration" in payload:
            assert isinstance(payload["expect_duration"], int)
        if "expect_no_duration" in payload:
            assert isinstance(payload["expect_no_duration"], bool)
        if "expect_duration_min" in payload:
            assert isinstance(payload["expect_duration_min"], int)
        if "expect_duration_max" in payload:
            assert isinstance(payload["expect_duration_max"], int)
