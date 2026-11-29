from typing import Optional
from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy.orm import Session

import config
from database import get_db
from integrations import overpass
from models.facility import Facility
from routes.navigation import requirements_for
from services import facility_service, place_search

router = APIRouter(prefix="/api/facilities", tags=["facilities"])


@router.get("/nearby")
def nearby(lat: float, lon: float, category: Optional[str] = None, user_id: Optional[int] = None,
           radius_m: float = 1500, limit: int = 10, db: Session = Depends(get_db)):
    facs = place_search.facilities_near(db, lat, lon, radius_m, category)
    req = requirements_for(db, user_id, {}) if user_id is not None else None
    results = [facility_service.to_contract(f) for f in facility_service.nearby(facs, lat, lon, req, radius_m, limit)]
    return {"results": results, "facilities": results}

@router.get("/live-nearby")
async def live_nearby(
    lat: Optional[float] = Query(None, ge=-90, le=90),
    lon: Optional[float] = Query(None, ge=-180, le=180),
    category: Optional[str] = None,
    step_free: bool = False,
    per_category: Optional[int] = Query(None, ge=1, le=10),
    radius_m: int = Query(1500, ge=100, le=3000),
    limit: int = Query(20, ge=1, le=50),
):
    if (lat is None) != (lon is None):
        raise HTTPException(422, "Provide both latitude and longitude")
    if category is not None and category not in overpass.SELECTORS:
        raise HTTPException(422, "Unknown facility category")
    configured = lat is None
    if configured:
        lat, lon = config.PILOT_LATITUDE, config.PILOT_LONGITUDE
    try:
        mapped = await overpass.facilities(lat, lon, radius_m)
    except overpass.OverpassUnavailable:
        raise HTTPException(503, "OpenStreetMap lookup unavailable") from None
    matching = [
        facility for facility in mapped
        if (category is None or facility["category"] == category)
        and (not step_free or facility["accessibility_status"] in {"yes", "designated"})
    ]
    ranked = facility_service.nearby(matching, lat, lon, radius_m=radius_m,
                                     limit=len(matching) if per_category else limit)
    results = []
    counts = {}
    for item in ranked:
        key = item["category"]
        if per_category and counts.get(key, 0) >= per_category:
            continue
        results.append(item)
        counts[key] = counts.get(key, 0) + 1
        if len(results) == limit:
            break
    return {
        "source": "openstreetmap",
        "location_source": "configured" if configured else "device",
        "results": [facility_service.to_contract(facility) for facility in results],
    }
