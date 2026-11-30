from enum import StrEnum

from pydantic import BaseModel, Field


class Intent(StrEnum):
    NAVIGATE = "navigate"
    SET_ORIGIN = "set_origin"
    ROUTE_QUERY = "route_query"
    FIND_FACILITY = "find_facility"
    FIND_TRANSPORT = "find_transport"
    REPEAT_INSTRUCTION = "repeat_instruction"
    SHARE_JOURNEY = "share_journey"
    EMERGENCY_SOS = "emergency_sos"
    STOP_NAVIGATION = "stop_navigation"
    START_NAVIGATION = "start_navigation"
    DECLINE = "decline"
    CHANGE_ROUTE = "change_route"
    QUERY_ROUTE_ACCESSIBILITY = "query_route_accessibility"
    REPORT_DELAY = "report_delay"
    PAUSE_NAVIGATION = "pause_navigation"
    RESUME_NAVIGATION = "resume_navigation"
    GET_NAVIGATION_STATUS = "get_navigation_status"
    FIND_ACCESSIBLE_FACILITY = "find_accessible_facility"
    GET_SHARING_STATUS = "get_sharing_status"
    SEND_CHECK_IN = "send_check_in"
    REQUEST_ASSISTANCE = "request_assistance"
    STOP_JOURNEY_SHARING = "stop_journey_sharing"
    CALL_CONTACT = "call_contact"
    READ_JOURNEY_DATA = "read_journey_data"
    MEDICAL_ID = "medical_id"
    OPEN_PAGE = "open_page"
    UNKNOWN = "unknown"


class VoiceRequest(BaseModel):
    transcript: str = Field(min_length=1, max_length=500)
    language: str = Field(max_length=16)


class VoiceResponse(BaseModel):
    intent: Intent
    origin: str | None = None
    destination: str | None = None
    contact: str | None = None
    transit: bool = False

    facility_category: str | None = None
    accessibility_feature: str | None = None
    page: str | None = None        # for open_page: home, settings, contacts, profile, journeys, ...
    requirements: list[str] = Field(default_factory=list)
    clarification: str | None = None
