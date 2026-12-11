import json

import httpx
import pytest

from app.services.llm import HttpJsonLlm, LlmError


def _llm_with_transport(handler) -> HttpJsonLlm:
    llm = HttpJsonLlm(base_url="http://test", api_key="k", model="m")
    llm._transport_factory = lambda: httpx.MockTransport(handler)
    return llm


async def test_missing_api_key_raises():
    llm = HttpJsonLlm(base_url="http://x", api_key="", model="m")
    with pytest.raises(LlmError):
        await llm.complete_json([{"role": "user", "content": "hi"}])


async def test_success_returns_json():
    def handler(request):
        return httpx.Response(
            200,
            json={
                "choices": [
                    {
                        "finish_reason": "stop",
                        "message": {"content": json.dumps({"activities": []})},
                    }
                ]
            },
        )

    llm = _llm_with_transport(handler)
    assert await llm.complete_json([{"role": "user", "content": "hi"}]) == {"activities": []}


async def test_http_error_becomes_llm_error():
    llm = _llm_with_transport(lambda request: httpx.Response(500, json={"error": "boom"}))
    with pytest.raises(LlmError):
        await llm.complete_json([{"role": "user", "content": "hi"}])


async def test_non_json_body_becomes_llm_error():
    llm = _llm_with_transport(lambda request: httpx.Response(200, text="<html>"))
    with pytest.raises(LlmError):
        await llm.complete_json([{"role": "user", "content": "hi"}])


async def test_content_not_json_becomes_llm_error():
    def handler(request):
        return httpx.Response(
            200,
            json={"choices": [{"finish_reason": "stop", "message": {"content": "not json"}}]},
        )

    llm = _llm_with_transport(handler)
    with pytest.raises(LlmError):
        await llm.complete_json([{"role": "user", "content": "hi"}])


async def test_truncated_output_becomes_llm_error():
    def handler(request):
        return httpx.Response(
            200,
            json={"choices": [{"finish_reason": "length", "message": {"content": "{}"}}]},
        )

    llm = _llm_with_transport(handler)
    with pytest.raises(LlmError):
        await llm.complete_json([{"role": "user", "content": "hi"}])
