from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from database import get_db
from routes.navigation import landmark_dicts
from services import landmark_service, destination_service

router = APIRouter(prefix="/api/landmarks", tags=["landmarks"])


@router.get("/search")
def search(q: str = Query(..., min_length=1), limit: int = 5, db: Session = Depends(get_db)):
    found = landmark_service.search_landmarks(q, destination_service.with_name_aliases(landmark_dicts(db)), limit)
    results = [{**l, "id": l["landmark_id"], "location": {"latitude": l["latitude"], "longitude": l["longitude"]}}
               for l in found]
    return {"query": q, "results": results, "landmarks": results}
