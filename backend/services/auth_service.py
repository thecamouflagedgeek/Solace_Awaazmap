import os
from collections import deque
from datetime import timedelta
from threading import Lock
from time import monotonic
from typing import Annotated
from uuid import uuid4

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import VerificationError
from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from database import SessionLocal
from models.account import AuthSession, User, utc_now

hasher = PasswordHasher()
_dummy_hash = hasher.hash(uuid4().hex)
_bearer = HTTPBearer(auto_error=False)
_lock = Lock()
_attempts: dict[str, deque[float]] = {}


def rate_limit(key: str):
    now = monotonic()
    with _lock:
        if key not in _attempts and len(_attempts) >= 2048:
            for old_key, times in list(_attempts.items()):
                if now - times[-1] >= 60:
                    del _attempts[old_key]
            if len(_attempts) >= 2048:
                raise HTTPException(429, "Too many attempts")
        times = _attempts.setdefault(key, deque())
        while times and now - times[0] >= 60:
            times.popleft()
        if len(times) >= 12:
            raise HTTPException(429, "Too many attempts", headers={"Retry-After": "60"})
        times.append(now)


def get_db():
    with SessionLocal() as session:
        yield session


Db = Annotated[Session, Depends(get_db)]


def signing_key() -> str:
    key = os.getenv("JWT_SECRET", "")
    if len(key) < 32:
        raise HTTPException(503, "Authentication is not configured")
    return key


def invalid_session():
    return HTTPException(401, "Invalid or expired session", headers={"WWW-Authenticate": "Bearer"})


def issue_token(db: Session, user: User):
    now = utc_now()
    session_id = uuid4().hex
    expiry = now + timedelta(hours=24)
    from datetime import UTC

    token = jwt.encode({
        "sub": str(user.id), "jti": session_id, "iss": "awaazmap",
        "iat": now.replace(tzinfo=UTC), "exp": expiry.replace(tzinfo=UTC),
    }, signing_key(), algorithm="HS256")
    db.add(AuthSession(id=session_id, user_id=user.id, expires_at=expiry))
    return token


def password_matches(password: str, user: User | None):
    try:
        valid = hasher.verify(user.password_hash if user else _dummy_hash, password)
    except VerificationError:
        return False
    return valid and user is not None


def current_session(
    db: Db, credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)]
) -> AuthSession:
    if credentials is None:
        raise invalid_session()
    try:
        claims = jwt.decode(credentials.credentials, signing_key(), algorithms=["HS256"],
                            issuer="awaazmap", options={"require": ["sub", "jti", "iat", "exp"]})
    except jwt.InvalidTokenError:
        raise invalid_session() from None
    session = db.get(AuthSession, claims["jti"])
    if session is None or str(session.user_id) != claims["sub"] or session.expires_at <= utc_now():
        raise invalid_session()
    return session


CurrentSession = Annotated[AuthSession, Depends(current_session)]


def current_user(db: Db, session: CurrentSession) -> User:
    user = db.get(User, session.user_id)
    if user is None:
        raise invalid_session()
    return user


CurrentUser = Annotated[User, Depends(current_user)]
