from fastapi import APIRouter, HTTPException
from schemas.emergency import SOSRequest, Incident, RescuePacket
from services.emergency_service import simulate, get_incident

router = APIRouter(prefix="/emergency", tags=["emergency"])


@router.post("/sos", response_model=Incident)
def sos(request: SOSRequest):
    return simulate(request)


@router.get("/{id}", response_model=Incident)
def incident(id: int):
    return get_incident(id)


@router.get("/{id}/rescue-packet", response_model=RescuePacket)
def rescue_packet(id: int):
    raise HTTPException(501, "Operation unavailable in Phase 1")
