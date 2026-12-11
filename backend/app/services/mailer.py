from typing import Protocol

import httpx


class Mailer(Protocol):
    async def send(self, *, to: str, subject: str, html: str) -> None: ...


class ResendMailer:
    def __init__(self, *, api_key: str, sender: str, timeout_seconds: float = 10.0):
        self.api_key = api_key
        self.sender = sender
        self.timeout_seconds = timeout_seconds

    async def send(self, *, to: str, subject: str, html: str) -> None:
        if not self.api_key:
            raise RuntimeError("RESEND_API_KEY 未配置")
        async with httpx.AsyncClient(timeout=self.timeout_seconds) as client:
            response = await client.post(
                "https://api.resend.com/emails",
                headers={"Authorization": f"Bearer {self.api_key}"},
                json={"from": self.sender, "to": [to], "subject": subject, "html": html},
            )
            response.raise_for_status()
