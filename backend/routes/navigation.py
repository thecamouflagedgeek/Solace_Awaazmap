from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy.orm import Session

from database import get_db
from models.landmark import Landmark
from models.medical_profile import MedicalProfile
from schemas.navigation import RouteRequest
from services import routing_service, medical_context_service

router = APIRouter(prefix="/api/navigation", tags=["navigation"])


def landmark_dicts(db: Session) -> list:
    return [{"landmark_id": l.landmark_id, "name": l.name, "aliases": l.aliases or [], "category": l.category,
             "latitude": l.latitude, "longitude": l.longitude, "accessibility_status": l.accessibility_status}
            for l in db.query(Landmark).all()]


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
    graph = getattr(request.app.state, "graph", None)
    if graph is None:
        raise HTTPException(503, {"code": "routing_not_ready"})
    req = requirements_for(db, body.user_id, body.requirements.model_dump(exclude_none=True))
    try:
        result = routing_service.compute_route(
            graph, (body.source.latitude, body.source.longitude),
            (body.destination.latitude, body.destination.longitude), req, landmark_dicts(db))
    except routing_service.NoRouteError as e:
        raise HTTPException(404, {"code": e.code, "message": str(e)}) from e
    result["route_id"] = f"R-{abs(hash((body.source.latitude, body.source.longitude, body.destination.latitude, body.destination.longitude))) % 100000:05d}"
    result["requirements_applied"] = {k: v for k, v in req.items() if v not in (False, None)}
    result["language"] = body.language
    return result
