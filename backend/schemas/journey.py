from datetime import datetime
from typing import Literal

from pydantic import BaseModel

from schemas.emergency import Location


class JourneyStart(BaseModel):
    user_id: int
    destination: Location
    sharing_consent: Literal[True]


class Journey(JourneyStart):
    id: int
    current_location: Location | None = None
    status: Literal["active", "ended"]
    updated_at: datetime
    share_token: str | None = None
    share_expires_at: datetime | None = None


class SharedJourney(BaseModel):
    destination: Location
    current_location: Location | None = None
    updated_at: datetime
