import uuid
from datetime import time
from typing import Annotated
from zoneinfo import ZoneInfo

from pydantic import (
    AfterValidator,
    BaseModel,
    ConfigDict,
    EmailStr,
    Field,
    field_serializer,
    model_validator,
)


def _valid_timezone(value: str) -> str:
    try:
        ZoneInfo(value)
    except Exception:
        raise ValueError("无效的时区名称") from None
    return value


Timezone = Annotated[str, Field(max_length=64), AfterValidator(_valid_timezone)]


class RegisterRequest(BaseModel):
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    timezone: Timezone = "Asia/Shanghai"


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: uuid.UUID
    email: str
    timezone: str
    day_window_start: time | None = None
    day_window_end: time | None = None
    identity_statement: str | None = None

    @field_serializer("day_window_start", "day_window_end")
    def _serialize_window(self, value: time | None) -> str | None:
        return value.strftime("%H:%M") if value is not None else None


class TokenPair(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"


class AuthResponse(TokenPair):
    user: UserOut


class LoginRequest(BaseModel):
    email: EmailStr
    password: str


class RefreshRequest(BaseModel):
    refresh_token: str


class VerifyEmailRequest(BaseModel):
    token: str = Field(min_length=1, max_length=256)


class ForgotPasswordRequest(BaseModel):
    email: EmailStr


class ResetPasswordRequest(BaseModel):
    token: str = Field(min_length=1, max_length=256)
    new_password: str = Field(min_length=8, max_length=128)


class MeUpdateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    timezone: Timezone | None = None
    identity_statement: str | None = Field(default=None, max_length=200)
    day_window_start: time | None = None
    day_window_end: time | None = None

    @model_validator(mode="after")
    def _validate_window(self) -> "MeUpdateRequest":
        provided = {"day_window_start", "day_window_end"} & self.model_fields_set
        if not provided:
            return self
        if len(provided) != 2:
            raise ValueError("统计窗口的开始和结束必须同时提供")
        if (self.day_window_start is None) != (self.day_window_end is None):
            raise ValueError("统计窗口的开始和结束必须同时为空或同时设置")
        if (
            self.day_window_start is not None
            and self.day_window_end is not None
            and self.day_window_start >= self.day_window_end
        ):
            raise ValueError("统计窗口开始时间必须早于结束时间")
        return self


class DeleteAccountRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    password: str = Field(max_length=128)
