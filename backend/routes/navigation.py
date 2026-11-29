from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy.orm import Session

from database import get_db
from models.landmark import Landmark
from models.medical_profile import MedicalProfile
from schemas.navigation import RouteRequest
from services import medical_context_service, place_search, routing_service

router = APIRouter(prefix="/api/navigation", tags=["navigation"])


def landmark_dicts(db: Session, lat: float = 19.0544, lon: float = 72.8406, radius_m: float = 3000) -> list:
    """Places near a point (the whole city is too large to load per request)."""
    return place_search.landmarks_near(db, lat, lon, radius_m)


def requirements_for(db: Session, user_id, explicit: dict) -> dict:
    aid, constraints = None, None
    if user_id is not None:
        m = db.query(MedicalProfile).filter_by(user_id=user_id).first()
        if not m:
            raise HTTPException(404, f"No profile for user_id {user_id}")
        aid, constraints = m.mobility_aid, m.functional_constraints
    return medical_context_service.profile_to_requirements(aid, constraints, explicit)


@router.post("/route")
def route(body: RouteRequest, request: Request, db: Session = Depends(get_db)):
    store = request.app.state.graph_store
    if not store.ready:
        raise HTTPException(503, {"code": "routing_not_ready"})
    req = requirements_for(db, body.user_id, body.requirements.model_dump(exclude_none=True))
    source = (body.source.latitude, body.source.longitude)
    destination = (body.destination.latitude, body.destination.longitude)
    try:
        graph = store.graph_for([source, destination])
        result = routing_service.compute_route(graph, source, destination, req,
                                               place_search.landmarks_between(db, source, destination))
    except routing_service.NoRouteError as e:
        raise HTTPException(404, {"code": e.code, "message": str(e)}) from e
    result["route_id"] = f"R-{abs(hash((body.source.latitude, body.source.longitude, body.destination.latitude, body.destination.longitude))) % 100000:05d}"
    result["requirements_applied"] = {k: v for k, v in req.items() if v not in (False, None)}
    result["language"] = body.language
    return result
