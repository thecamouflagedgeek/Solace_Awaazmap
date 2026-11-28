from typing import Optional

from services import gis_service as gis

WIRE_STATUS = {"yes": "verified_for_profile", "designated": "verified_for_profile", "no": "inaccessible"}


def to_contract(f: dict) -> dict:
    """Shape expected by the Flutter Facility model; raw OSM status kept in accessibility_detail."""
    return {**f, "id": f"F-{f['id']}", "location": {"latitude": f["latitude"], "longitude": f["longitude"]},
            "accessibility_status": WIRE_STATUS.get(f["accessibility_status"], "unknown"),
            "accessibility_detail": f["accessibility_status"]}


COMPAT_PENALTY_M = {"yes": 0, "designated": 0, "limited": 100, "unknown": 150, "no": None}


def nearby(facilities: list, lat: float, lon: float, requirements: Optional[dict] = None,
           radius_m: float = 1500, limit: int = 10) -> list:
    """Sorted by distance plus a compatibility penalty. Facilities known to be inaccessible are
    dropped for users who need step-free / wheelchair access; unknown stays visible but ranks lower."""
    needs_access = bool(requirements and (requirements.get("wheelchair_accessible") or requirements.get("step_free")))
    out = []
    for f in facilities:
        d = gis.haversine_m(lat, lon, f["latitude"], f["longitude"])
        if d > radius_m:
            continue
        pen = COMPAT_PENALTY_M.get(f["accessibility_status"], 150)
        if needs_access and pen is None:
            continue
        rank = d + (pen or 0 if needs_access else 0)
        out.append((rank, dict(f, distance_m=round(d))))
    out.sort(key=lambda t: t[0])
    return [f for _, f in out[:limit]]
