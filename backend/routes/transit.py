from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy.orm import Session

from database import get_db
from routes.navigation import requirements_for
from schemas.transport import TransportRequest
from services import place_search, routing_service, transit_service

router = APIRouter(prefix="/api/transit", tags=["transit"])


@router.post("/journeys")
def journeys(body: TransportRequest, request: Request, db: Session = Depends(get_db)):
    """Public transport journeys (train, metro, monorail, bus, ferry) with the accessibility of every
    station used, and alternatives. Times are estimates: no timetables are available."""
    net = getattr(request.app.state, "transit", None)
    store = request.app.state.graph_store
    if net is None or not store.ready:
        raise HTTPException(503, {"code": "transit_not_ready",
                                  "message": "The transport network is not built yet (scripts/build_mumbai.py)"})
    req = requirements_for(db, body.user_id, body.requirements.model_dump(exclude_none=True))
    source = (body.source.latitude, body.source.longitude)
    destination = (body.destination.latitude, body.destination.longitude)
    result = transit_service.build(net, store, source, destination, req,
                                   lambda a, b: place_search.landmarks_between(db, a, b, 300))
    if not result["journeys"]:
        raise HTTPException(404, {"code": "no_transit_route",
                                  "message": "No public transport journey found between these points"})
    return result
