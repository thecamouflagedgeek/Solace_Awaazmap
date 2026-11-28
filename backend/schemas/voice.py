from enum import StrEnum

from pydantic import BaseModel, Field


class Intent(StrEnum):
    NAVIGATE = "navigate"
    ROUTE_QUERY = "route_query"
    FIND_FACILITY = "find_facility"
    FIND_TRANSPORT = "find_transport"
    REPEAT_INSTRUCTION = "repeat_instruction"
    SHARE_JOURNEY = "share_journey"
    EMERGENCY_SOS = "emergency_sos"
    STOP_NAVIGATION = "stop_navigation"
    MEDICAL_ID = "medical_id"
    UNKNOWN = "unknown"


class VoiceRequest(BaseModel):
    transcript: str = Field(min_length=1, max_length=500)
    language: str = Field(max_length=16)


class VoiceResponse(BaseModel):
    intent: Intent
    destination: str | None = None

    facility_category: str | None = None
    accessibility_feature: str | None = None
    requirements: list[str] = Field(default_factory=list)
    clarification: str | None = None
