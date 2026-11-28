from typing import Optional
from pydantic import BaseModel


class LatLon(BaseModel):
    latitude: float
    longitude: float


class Requirements(BaseModel):
    step_free: Optional[bool] = None
    wheelchair_accessible: Optional[bool] = None
    avoid_steep_slopes: Optional[bool] = None
    max_slope_percent: Optional[float] = None


class RouteRequest(BaseModel):
    user_id: Optional[int] = None
    source: LatLon
    destination: LatLon
    language: str = "en-IN"
    requirements: Requirements = Requirements()
