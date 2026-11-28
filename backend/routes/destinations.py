from typing import Optional
from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from database import get_db
from models.facility import Facility
from routes.navigation import landmark_dicts, requirements_for
from services import destination_service

router = APIRouter(prefix="/api/destinations", tags=["destinations"])


@router.get("/resolve")
def resolve(q: str = Query(..., min_length=1), lat: float = Query(...), lon: float = Query(...),
            user_id: Optional[int] = None, limit: int = 3, db: Session = Depends(get_db)):
    """Turn a spoken destination into candidate places, nearest accessibility-compatible first."""
    facs = [{"id": f.id, "name": f.name or f.category.replace("_", " ").title(), "category": f.category,
             "latitude": f.latitude, "longitude": f.longitude, "accessibility_status": f.accessibility_status}
            for f in db.query(Facility).all()]
    req = requirements_for(db, user_id, {}) if user_id is not None else None
    return destination_service.resolve(q, lat, lon, facs, landmark_dicts(db), req, limit)
