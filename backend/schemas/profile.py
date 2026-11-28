"""Profile JSON matches Member 2's Flutter UserProfile model (docs/api_contract.md)."""
from typing import Optional

from pydantic import BaseModel, ConfigDict


class Requirements(BaseModel):
    model_config = ConfigDict(extra="allow")   # extra keys such as max_slope_percent are kept
    step_free: bool = False
    wheelchair_accessible: bool = False
    avoid_steep_slopes: bool = False


class Medical(BaseModel):
    conditions: Optional[list[str]] = None
    allergies: Optional[list[str]] = None
    medications: Optional[list[str]] = None
    sharing_consent: bool = False


class ProfileIn(BaseModel):
    name: str
    language: str = "en-IN"
    disability_category: Optional[str] = None
    mobility_aid: Optional[str] = None
    requirements: Optional[Requirements] = None
    medical: Optional[Medical] = None
    contacts: Optional[list[dict]] = None        # stored verbatim; Member 2 owns the contacts endpoints
    journey_sharing_consent: bool = False


class ProfileOut(ProfileIn):
    id: int
