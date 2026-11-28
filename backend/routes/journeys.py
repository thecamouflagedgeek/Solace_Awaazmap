from fastapi import APIRouter, HTTPException
from fastapi.responses import HTMLResponse
from config import BACKEND_ROOT
from schemas.emergency import Location
from schemas.journey import JourneyStart, Journey, SharedJourney

router = APIRouter(prefix="/journeys", tags=["journeys"])


@router.post("/start", response_model=Journey)
def start(request: JourneyStart):
    raise HTTPException(501, "Operation unavailable in Phase 1")


@router.post("/{id}/location", response_model=Journey)
def update_location(id: int, location: Location):
    raise HTTPException(501, "Operation unavailable in Phase 1")


@router.get("/share/{token}", response_model=SharedJourney)
def share(token: str):
    raise HTTPException(501, "Operation unavailable in Phase 1")


@router.post("/{id}/end", response_model=Journey)
def end(id: int):
    raise HTTPException(501, "Operation unavailable in Phase 1")


@router.get("/track/{token}", include_in_schema=False)
def track(token: str):
    return HTMLResponse(
        (BACKEND_ROOT / "templates" / "journey_tracking.html").read_text(encoding="utf-8"),
        status_code=501,
        headers={"Cache-Control": "no-store", "Referrer-Policy": "no-referrer"},
    )
