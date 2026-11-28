from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy.orm import Session

from database import get_db
from models.transport import TransportStop
from routes.navigation import landmark_dicts, requirements_for
from schemas.transport import TransportRequest
from services import routing_service, transport_service

router = APIRouter(prefix="/api/transport", tags=["transport"])


@router.post("/route")
def transport_route(body: TransportRequest, request: Request, db: Session = Depends(get_db)):
    stops = [{"stop_id": s.stop_id, "name": s.name, "latitude": s.latitude, "longitude": s.longitude,
              "accessibility_status": s.accessibility_status, "source": s.source} for s in db.query(TransportStop)]
    if not stops:
        raise HTTPException(503, "No transport stops loaded. Run scripts/import_gtfs.py")
    req = requirements_for(db, body.user_id, body.requirements.model_dump(exclude_none=True))
    try:
        return transport_service.plan(request.app.state.graph, stops,
                                      (body.source.latitude, body.source.longitude),
                                      (body.destination.latitude, body.destination.longitude), req, landmark_dicts(db))
    except routing_service.NoRouteError as e:
        raise HTTPException(404, str(e))
