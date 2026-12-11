from datetime import datetime, timedelta, timezone

import jwt
import pytest

from app.services.security import (
    create_access_token,
    decode_access_token,
    hash_password,
    hash_refresh_token,
    new_refresh_token,
    verify_password,
)


def test_password_hash_roundtrip():
    hashed = hash_password("secret123")
    assert hashed != "secret123"
    assert verify_password("secret123", hashed)
    assert not verify_password("wrong", hashed)


def test_access_token_roundtrip():
    token = create_access_token("u1", "test-secret-key-0123456789abcdef", 15)
    assert decode_access_token(token, "test-secret-key-0123456789abcdef")["sub"] == "u1"


def test_refresh_token_is_hashed():
    raw, hashed = new_refresh_token()
    assert raw != hashed
    assert hashed == hash_refresh_token(raw)
    assert len(hashed) == 64


def test_verify_password_with_malformed_hash_returns_false():
    assert verify_password("anything", "not-a-valid-hash") is False


def test_expired_access_token_is_rejected():
    token = create_access_token("u1", "test-secret-key-0123456789abcdef", -1)
    with pytest.raises(jwt.ExpiredSignatureError):
        decode_access_token(token, "test-secret-key-0123456789abcdef")


def test_refresh_style_token_rejected_by_access_decoder():
    now = datetime.now(timezone.utc)
    payload = {
        "sub": "u1",
        "type": "refresh",
        "iat": now,
        "exp": now + timedelta(minutes=5),
    }
    token = jwt.encode(payload, "test-secret-key-0123456789abcdef", algorithm="HS256")
    with pytest.raises(jwt.InvalidTokenError):
        decode_access_token(token, "test-secret-key-0123456789abcdef")
