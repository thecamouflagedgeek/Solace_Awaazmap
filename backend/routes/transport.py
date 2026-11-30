from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy.orm import Session

from database import get_db
from routes.navigation import requirements_for
from schemas.transport import TransportRequest
from services import gis_service, place_search, routing_service, station_service, transport_service

router = APIRouter(prefix="/api/transport", tags=["transport"])

MODES = ("train", "metro", "monorail", "bus", "ferry", "tram")


@router.post("/route")
def transport_route(body: TransportRequest, request: Request, db: Session = Depends(get_db)):
    store = request.app.state.graph_store
    if not store.ready:
        raise HTTPException(503, {"code": "routing_not_ready"})
    source = (body.source.latitude, body.source.longitude)
    destination = (body.destination.latitude, body.destination.longitude)
    stops = (place_search.stops_near(db, *source, 2500) + place_search.stops_near(db, *destination, 2500))
    if not stops:
        raise HTTPException(404, {"code": "no_stops", "message": "No transport stops near these points"})
    req = requirements_for(db, body.user_id, body.requirements.model_dump(exclude_none=True))
    try:
        return transport_service.plan(store, stops, source, destination, req,
                                      place_search.landmarks_between(db, source, destination))
    except routing_service.NoRouteError as e:
        raise HTTPException(404, {"code": e.code, "message": str(e)}) from e


@router.get("/stops")
def nearby_stops(request: Request, lat: float, lon: float, radius_m: float = 2500, limit: int = 8, mode: Optional[str] = None,
                 db: Session = Depends(get_db)):
    """Transport stops near a point, nearest first (mode: train, metro, monorail, bus, ferry)."""
    if mode is not None and mode not in MODES:
        raise HTTPException(422, "Unknown mode")
    modes = (mode,) if mode else ()
    mapped = place_search.stops_near(db, lat, lon, radius_m, modes or None)
    net = getattr(request.app.state, "transit", None)
    if net is not None:
        existing = {}
        for stop in mapped:
            existing.setdefault((stop["mode"], stop["name"].casefold()), []).append(stop)
        for stop in net.public_stops_near(lat, lon, radius_m, mode):
            matches = existing.get((stop["mode"], stop["name"].casefold()), [])
            if not any(gis_service.haversine_m(stop["latitude"], stop["longitude"],
                                               item["latitude"], item["longitude"]) < 150 for item in matches):
                mapped.append(stop)
    stops = station_service.nearby_stops(mapped, lat, lon, radius_m, limit, modes)
    return {"results": stops, "stops": stops}


@router.get("/stops/{stop_id}/accessibility")
def stop_accessibility(stop_id: str, request: Request, user_id: Optional[int] = None,
                       from_lat: Optional[float] = None, from_lon: Optional[float] = None,
                       db: Session = Depends(get_db)):
    """Step-free features around a stop (where they are), a step-free walking route from the
    caller's position, and alternatives when the stop has no recorded step-free access."""
    store = request.app.state.graph_store
    stop = place_search.stop_by_id(db, stop_id)
    net = getattr(request.app.state, "transit", None)
    if stop is None and net is not None:
        stop = net.public_stop_by_id(stop_id)
    if stop is None:
        raise HTTPException(404, {"code": "stop_not_found", "message": f"No transport stop {stop_id}"})
    here = (stop["latitude"], stop["longitude"])
    stops = place_search.stops_near(db, *here, 3000)
    facilities = place_search.facilities_near(db, *here, 600)
    req = requirements_for(db, user_id, {}) if user_id is not None else {}
    origin = (from_lat, from_lon) if from_lat is not None and from_lon is not None else None
    origin_error = None
    try:
        graph = store.graph_for([here] + ([origin] if origin else []), margin_m=2800)
    except routing_service.NoRouteError as e:
        if origin is not None:
            origin_error = {"code": e.code, "message": str(e)}
        origin = None
        try:
            graph = store.graph_for([here], margin_m=2800)
        except routing_service.NoRouteError:
            graph = None
    info = station_service.access_info(graph, stops, facilities, stop_id, req, origin, stop=stop)
    if origin_error:
        info["access_route_error"] = origin_error
    return info
