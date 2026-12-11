import json
from typing import Protocol

import httpx


class LlmError(Exception):
    pass


class JsonLlm(Protocol):
    async def complete_json(self, messages: list[dict[str, str]]) -> dict:
        ...


class HttpJsonLlm:
    def __init__(
        self, *, base_url: str, api_key: str, model: str, timeout_seconds: float = 20.0
    ):
        self.base_url = base_url.rstrip("/")
        self.api_key = api_key
        self.model = model
        self.timeout_seconds = timeout_seconds
        # None 表示使用 httpx 默认 transport；测试注入 MockTransport
        self._transport_factory = lambda: None

    async def complete_json(self, messages: list[dict[str, str]]) -> dict:
        if not self.api_key:
            raise LlmError("LLM_API_KEY 未配置")
        try:
            async with httpx.AsyncClient(
                timeout=self.timeout_seconds, transport=self._transport_factory()
            ) as client:
                response = await client.post(
                    f"{self.base_url}/chat/completions",
                    headers={"Authorization": f"Bearer {self.api_key}"},
                    json={
                        "model": self.model,
                        "messages": messages,
                        "temperature": 0,
                        "response_format": {"type": "json_object"},
                    },
                )
                response.raise_for_status()
                data = response.json()
        except httpx.HTTPError as error:
            raise LlmError(f"模型服务请求失败：{error}") from error
        except ValueError as error:
            raise LlmError(f"模型服务返回非 JSON：{error}") from error

        try:
            choice = data["choices"][0]
            if choice.get("finish_reason") == "length":
                raise LlmError("模型输出被截断（finish_reason=length）")
            content = choice["message"]["content"]
            return json.loads(content)
        except (KeyError, IndexError, TypeError, AttributeError) as error:
            raise LlmError("模型响应结构不符合预期") from error
        except json.JSONDecodeError as error:
            raise LlmError(f"模型内容不是合法 JSON：{error}") from error
