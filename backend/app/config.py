from functools import lru_cache

from pydantic import field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql+asyncpg://postgres:postgres@127.0.0.1:5434/record"
    jwt_secret: str = "dev-only-change-me"
    access_ttl_minutes: int = 15
    refresh_ttl_days: int = 30
    allow_registration: bool = True
    log_level: str = "INFO"
    llm_base_url: str = "https://api.deepseek.com"
    llm_api_key: str = ""
    llm_model: str = "deepseek-chat"
    llm_timeout_seconds: int = 10
    resend_api_key: str = ""
    mail_from: str = "no-reply@example.com"
    app_base_url: str = "http://127.0.0.1:8000"
    rate_limit_enabled: bool = True
    rate_limit_auth_per_minute: int = 10
    rate_limit_entries_per_minute: int = 30
    rate_limit_summaries_per_minute: int = 10
    rate_limit_usage_per_minute: int = 60
    trusted_proxies: str = ""  # 逗号分隔的 IP 或 CIDR，例如 "127.0.0.1,172.16.0.0/12"

    @field_validator("jwt_secret")
    @classmethod
    def _check_secret(cls, value: str) -> str:
        if len(value) < 32 or value == "dev-only-change-me":
            raise ValueError("JWT_SECRET 必须是长度 ≥32 且非默认值的随机字符串")
        return value


@lru_cache
def get_settings() -> Settings:
    return Settings()
