from datetime import datetime

from sqlalchemy import ForeignKey
from sqlalchemy.orm import Mapped, mapped_column

from database import Base


class EmergencyIncident(Base):
    __tablename__ = "emergency_incidents"
    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(index=True)
    created_at: Mapped[datetime]
    latitude: Mapped[float | None]
    longitude: Mapped[float | None]
    accuracy_m: Mapped[float | None]
    test_mode: Mapped[bool]


class EmergencyNotification(Base):
    __tablename__ = "emergency_notifications"
    id: Mapped[int] = mapped_column(primary_key=True)
    incident_id: Mapped[int] = mapped_column(ForeignKey("emergency_incidents.id"))
    contact_id: Mapped[int] = mapped_column(ForeignKey("emergency_contacts.id"))
    status: Mapped[str]
