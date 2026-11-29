from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from database import get_db
from services import destination_service, landmark_service, place_search

router = APIRouter(prefix="/api/landmarks", tags=["landmarks"])


@router.get("/search")
def search(q: str = Query(..., min_length=1), lat: float = 19.0544, lon: float = 72.8406,
           limit: int = 5, db: Session = Depends(get_db)):
    candidates = destination_service.with_name_aliases(place_search.search_candidates(db, q, lat, lon))
    found = landmark_service.search_landmarks(q, candidates, limit)
    results = [{**l, "id": l["landmark_id"], "location": {"latitude": l["latitude"], "longitude": l["longitude"]}}
               for l in found]
    return {"query": q, "results": results, "landmarks": results}
