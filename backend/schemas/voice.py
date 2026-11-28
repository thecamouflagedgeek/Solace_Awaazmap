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
    UNKNOWN = "unknown"


class VoiceRequest(BaseModel):
    transcript: str = Field(min_length=1)
    language: str


class VoiceResponse(BaseModel):
    intent: Intent
    destination: str | None = None
