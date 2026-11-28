from fastapi import APIRouter, Request
from services import routing_service

router = APIRouter(prefix="/api/infrastructure", tags=["infrastructure"])


@router.get("")
def infrastructure(request: Request, only_barriers: bool = False):
    """GeoJSON of pedestrian segments with normalised accessibility attributes (for the map layer)."""
    g = request.app.state.graph
    cl = routing_service.get_classified(g)
    feats, seen = [], set()
    for (u, v, k), c in cl.items():
        key = frozenset((u, v))
        if key in seen:
            continue
        seen.add(key)
        if only_barriers and not (c["stairs"] or c["ramp"]):
            continue
        feats.append({"type": "Feature",
                      "geometry": {"type": "LineString", "coordinates": [
                          [g.nodes[u]["x"], g.nodes[u]["y"]], [g.nodes[v]["x"], g.nodes[v]["y"]]]},
                      "properties": {"stairs": c["stairs"], "ramp": c["ramp"], "width_cm": c["width_cm"],
                                     "slope_pct": c["slope_pct"], "surface": c["surface"], "verified": c["verified"]}})
    return {"type": "FeatureCollection", "features": feats}
