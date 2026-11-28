from datetime import UTC, datetime

from sqlalchemy import JSON, ForeignKey
from sqlalchemy.orm import Mapped, mapped_column

from database import Base


def utc_now():
    return datetime.now(UTC).replace(tzinfo=None)


class User(Base):
    __tablename__ = "account_users"
    __table_args__ = {"sqlite_autoincrement": True}

    id: Mapped[int] = mapped_column(primary_key=True)
    full_name: Mapped[str]
    email: Mapped[str] = mapped_column(unique=True)
    phone: Mapped[str] = mapped_column(unique=True)
    password_hash: Mapped[str]
    date_of_birth: Mapped[str]
    gender: Mapped[str | None]
    city: Mapped[str]
    preferred_language: Mapped[str]
    onboarding_step: Mapped[int] = mapped_column(default=0)
    onboarding_completed: Mapped[bool] = mapped_column(default=False)
    created_at: Mapped[datetime] = mapped_column(default=utc_now)
    updated_at: Mapped[datetime] = mapped_column(default=utc_now, onupdate=utc_now)


class MedicalProfile(Base):
    __tablename__ = "account_medical_profiles"

    user_id: Mapped[int] = mapped_column(ForeignKey("account_users.id"), primary_key=True)
    medical: Mapped[dict] = mapped_column(JSON, default=dict)
    accessibility: Mapped[dict] = mapped_column(JSON, default=dict)
    consent: Mapped[dict] = mapped_column(JSON, default=dict)
    consent_version: Mapped[int] = mapped_column(default=0)
    consent_updated_at: Mapped[datetime | None]
    updated_at: Mapped[datetime] = mapped_column(default=utc_now, onupdate=utc_now)


class ConsentAudit(Base):
    __tablename__ = "consent_audit"

    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("account_users.id"), index=True)
    consent_type: Mapped[str]
    previous_value: Mapped[bool]
    new_value: Mapped[bool]
    timestamp: Mapped[datetime] = mapped_column(default=utc_now)


class AuthSession(Base):
    __tablename__ = "auth_sessions"

    id: Mapped[str] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("account_users.id"), index=True)
    expires_at: Mapped[datetime]
