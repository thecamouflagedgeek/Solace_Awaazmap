from datetime import datetime
from enum import StrEnum

from pydantic import BaseModel, Field


class Location(BaseModel):
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    accuracy_m: float | None = Field(default=None, ge=0)


class ContactRequest(BaseModel):
    user_id: int
    name: str = Field(min_length=1)
    phone: str = Field(min_length=1)


class ContactResponse(ContactRequest):
    id: int


class NotificationStatus(StrEnum):
    PENDING = "pending"
    SENT = "sent"
    DELIVERED = "delivered"
    FAILED = "failed"
    SIMULATED = "simulated"


class SOSRequest(BaseModel):
    user_id: int
    location: Location | None = None


class Incident(SOSRequest):
    id: int
    created_at: datetime
    notification_status: NotificationStatus
    test_mode: bool


class RescuePacket(BaseModel):
    incident_id: int
    location: Location | None = None
    nearest_landmark: str | None = None
    barriers: list[str] | None = None
    accessible_entrances: list[str] | None = None
    medical_summary: str | None = None
