"""Limited multimodal journey: walk -> transit stop -> (scheduled ride if GTFS present) -> walk.
Never claims boarding accessibility that is not in the data."""
from datetime import datetime
from typing import Optional

import pandas as pd

import config
from services import gis_service as gis, routing_service

GTFS_DIR = config.RAW_DIR / "gtfs"


def _nearest_stop(stops: list, lat: float, lon: float, max_m: float = 1500) -> Optional[dict]:
    best = min(stops, key=lambda s: gis.haversine_m(lat, lon, s["latitude"], s["longitude"]), default=None)
    if best and gis.haversine_m(lat, lon, best["latitude"], best["longitude"]) <= max_m:
        return best
    return None


def _scheduled_trips(src_id: str, dst_id: str, limit: int = 3) -> list:
    st_path = GTFS_DIR / "stop_times.txt"
    if not st_path.exists():
        return []
    st = pd.read_csv(st_path, dtype={"stop_id": str, "trip_id": str})
    a = st[st.stop_id == src_id][["trip_id", "stop_sequence", "departure_time"]]
    b = st[st.stop_id == dst_id][["trip_id", "stop_sequence"]]
    m = a.merge(b, on="trip_id", suffixes=("_a", "_b"))
    m = m[m.stop_sequence_a < m.stop_sequence_b].sort_values("departure_time")
    now = datetime.now().strftime("%H:%M:%S")
    later = m[m.departure_time >= now]
    pick = (later if len(later) else m).head(limit)
    route_names = {}
    if (GTFS_DIR / "trips.txt").exists() and (GTFS_DIR / "routes.txt").exists():
        trips = pd.read_csv(GTFS_DIR / "trips.txt", dtype=str)
        routes = pd.read_csv(GTFS_DIR / "routes.txt", dtype=str)
        j = trips.merge(routes, on="route_id")
        name_col = "route_short_name" if "route_short_name" in j else "route_id"
        route_names = dict(zip(j.trip_id, j[name_col]))
    return [{"trip_id": r.trip_id, "route": route_names.get(r.trip_id), "departure_time": r.departure_time}
            for r in pick.itertuples()]


def _best_stop(stops: list, lat: float, lon: float) -> Optional[dict]:
    """Prefer a train/metro/monorail station within 2 km, otherwise the nearest stop of any mode."""
    rail = [s for s in stops if s.get("mode") in ("train", "metro", "monorail")]
    return _nearest_stop(rail, lat, lon, 2000) or _nearest_stop(stops, lat, lon)


def plan(store, stops: list, source: tuple, destination: tuple, req: dict, landmarks: list) -> dict:
    """store: GraphStore (or any object with graph_for(points))."""
    limitations = []
    s_stop = _best_stop(stops, *source)
    d_stop = _best_stop(stops, *destination)
    if not s_stop or not d_stop:
        raise routing_service.NoRouteError("No transport stop within 1.5 km of the source or destination")
    if s_stop["stop_id"] == d_stop["stop_id"]:
        raise routing_service.NoRouteError("Source and destination share the same nearest stop; walk instead")

    legs = []
    for label, a, b, frm, to in (
            ("walk_to_stop", source, (s_stop["latitude"], s_stop["longitude"]), "Your location", s_stop["name"]),
            ("walk_from_stop", (d_stop["latitude"], d_stop["longitude"]), destination, d_stop["name"], "Destination")):
        try:
            r = routing_service.compute_route(store.graph_for([a, b]), a, b, req, landmarks)
            legs.append({"mode": "walk", "leg": label, "from": frm, "to": to,
                         "accessible": True if r["accessibility_status"] == "verified_for_profile" else None,
                         **{k: r[k] for k in ("distance_m", "estimated_duration_min", "accessibility_status",
                                              "accessibility_detail", "stairs_present", "geometry", "instructions")}})
        except routing_service.NoRouteError as e:
            legs.append({"mode": "walk", "leg": label, "from": frm, "to": to, "accessible": None, "error": str(e)})
            limitations.append(f"{label}: {e}")

    trips = _scheduled_trips(s_stop["stop_id"], d_stop["stop_id"]) if s_stop["source"] == "gtfs" else []
    if not trips:
        limitations.append("No scheduled trip data loaded for this stop pair; timetable not available.")
    for tag, stop in (("boarding", s_stop), ("alighting", d_stop)):
        if stop["accessibility_status"] in ("unknown", None):
            limitations.append(f"Wheelchair accessibility at the {tag} stop '{stop['name']}' is unknown. Verify with station staff.")
        elif stop["accessibility_status"] == "no":
            limitations.append(f"The {tag} stop '{stop['name']}' is recorded as NOT wheelchair accessible.")
    board = {"yes": True, "no": False}.get(s_stop["accessibility_status"])
    alight = {"yes": True, "no": False}.get(d_stop["accessibility_status"])
    accessible = False if (board is False or alight is False) else (True if (board and alight) else None)
    legs.insert(1, {"mode": "transit", "transit_mode": s_stop.get("mode"), "from": s_stop["name"],
                    "to": d_stop["name"], "accessible": accessible,
                    "from_stop": s_stop, "to_stop": d_stop, "upcoming_trips": trips})
    return {"legs": legs, "limitations": limitations,
            "fully_verified": not limitations}
