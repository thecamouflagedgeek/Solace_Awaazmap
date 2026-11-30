from typing import Optional
from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy.orm import Session

from database import get_db
from routes.navigation import requirements_for
from services import destination_service, place_search

router = APIRouter(prefix="/api/destinations", tags=["destinations"])


@router.get("/resolve")
def resolve(request: Request, q: str = Query(..., min_length=1), lat: float = Query(...), lon: float = Query(...),
            user_id: Optional[int] = None, limit: int = 3, transit: bool = False, db: Session = Depends(get_db)):
    """Turn typed or spoken destination text into candidate places across Mumbai, nearest first."""
    facilities = place_search.facilities_near(db, lat, lon, 8000)
    stops = place_search.stops_near(db, lat, lon, 55_000 if transit else 10_000)
    landmarks = place_search.search_candidates(db, q, lat, lon)
    net = getattr(request.app.state, "transit", None)
    if transit and net is not None:
        mapped = net.public_stops_near(lat, lon, 55_000)
        stops += mapped
        landmarks += [dict(stop, category="station" if stop["mode"] != "bus" else "bus_stop",
                           aliases=[], id=stop["stop_id"]) for stop in mapped]
    req = requirements_for(db, user_id, {}) if user_id is not None else None
    return destination_service.resolve(q, lat, lon, facilities, landmarks, req, limit,
                                       stops=stops, radius_m=8000, strict_stop_name=transit)
