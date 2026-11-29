from fastapi import APIRouter, HTTPException, Query, Request

from services import routing_service

router = APIRouter(prefix="/api/infrastructure", tags=["infrastructure"])


@router.get("")
def infrastructure(request: Request, lat: float = Query(19.0544), lon: float = Query(72.8406),
                   radius_m: float = Query(600, le=2000), only_barriers: bool = False):
    """GeoJSON of walking segments near a point with normalised accessibility attributes."""
    store = request.app.state.graph_store
    try:
        g = store.graph_for([(lat, lon)], margin_m=radius_m)
    except routing_service.NoRouteError as e:
        raise HTTPException(404, {"code": e.code, "message": str(e)}) from e
    from services import gis_service
    cl = routing_service.get_classified(g)
    feats, seen = [], set()
    for (u, v, k), c in cl.items():
        key = frozenset((u, v))
        if key in seen:
            continue
        seen.add(key)
        if gis_service.haversine_m(lat, lon, g.nodes[u]["y"], g.nodes[u]["x"]) > radius_m:
            continue
        if only_barriers and not (c["stairs"] or c["ramp"]):
            continue
        feats.append({"type": "Feature",
                      "geometry": {"type": "LineString", "coordinates": [
                          [g.nodes[u]["x"], g.nodes[u]["y"]], [g.nodes[v]["x"], g.nodes[v]["y"]]]},
                      "properties": {"stairs": c["stairs"], "ramp": c["ramp"], "width_cm": c["width_cm"],
                                     "slope_pct": c["slope_pct"], "surface": c["surface"], "verified": c["verified"]}})
    return {"type": "FeatureCollection", "features": feats}
