from typing import Optional
from pydantic import BaseModel
from schemas.navigation import LatLon, Requirements


class TransportRequest(BaseModel):
    user_id: Optional[int] = None
    source: LatLon
    destination: LatLon
    requirements: Requirements = Requirements()
