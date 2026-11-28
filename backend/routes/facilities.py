from typing import Optional
from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from database import get_db
from models.facility import Facility
from routes.navigation import requirements_for
from services import facility_service

router = APIRouter(prefix="/api/facilities", tags=["facilities"])


@router.get("/nearby")
def nearby(lat: float, lon: float, category: Optional[str] = None, user_id: Optional[int] = None,
           radius_m: float = 1500, limit: int = 10, db: Session = Depends(get_db)):
    q = db.query(Facility)
    if category:
        q = q.filter(Facility.category == category)
    facs = [{"id": f.id, "name": f.name or f.category.replace("_", " ").title(), "category": f.category,
             "latitude": f.latitude, "longitude": f.longitude, "accessibility_status": f.accessibility_status}
            for f in q.all()]
    req = requirements_for(db, user_id, {}) if user_id is not None else None
    results = [facility_service.to_contract(f) for f in facility_service.nearby(facs, lat, lon, req, radius_m, limit)]
    return {"results": results, "facilities": results}
