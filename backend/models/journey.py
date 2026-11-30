from datetime import datetime

from sqlalchemy import JSON, DateTime, ForeignKey
from sqlalchemy.orm import Mapped, mapped_column

from database import Base


class Journey(Base):
    __tablename__ = "journeys"
    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(index=True)
    destination_latitude: Mapped[float]
    destination_longitude: Mapped[float]
    status: Mapped[str]
    updated_at: Mapped[datetime]
    share_token_hash: Mapped[str | None] = mapped_column(unique=True)
    share_expires_at: Mapped[datetime | None]
    sharing_consent: Mapped[bool]


class LocationUpdate(Base):
    __tablename__ = "location_updates"
    id: Mapped[int] = mapped_column(primary_key=True)
    journey_id: Mapped[int] = mapped_column(ForeignKey("journeys.id"), index=True)
    latitude: Mapped[float]
    longitude: Mapped[float]
    accuracy_m: Mapped[float | None]
    recorded_at: Mapped[datetime]

class JourneySharingDetails(Base):
    __tablename__ = "journey_sharing_details"
    journey_id: Mapped[int] = mapped_column(ForeignKey("journeys.id"), primary_key=True)
    data: Mapped[dict] = mapped_column(JSON, default=dict)


class SafetyCheckIn(Base):
    __tablename__ = "safety_checkins"
    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("account_users.id"), index=True)
    journey_id: Mapped[int | None] = mapped_column(ForeignKey("journeys.id"), nullable=True)
    checked_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), index=True)
