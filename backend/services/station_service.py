"""What step-free / disability access is known around a transport stop, where it is, and
what to do when a stop has none. Never invents data: features come from OSM tags, the
infrastructure survey (rows marked demo_sample are flagged as demo) and mapped facilities."""
from typing import Optional

from services import accessibility_service as acc
from services import gis_service as gis
from services import routing_service

COMPASS = ["n", "ne", "e", "se", "s", "sw", "w", "nw"]
STEP_FREE_TYPES = ("lift", "ramp", "accessible_entrance")
SUMMARY_RADIUS_M = 150
HELPLINE = {"name": "Indian Railways helpline", "phone": "139",
            "note": "Ask about wheelchair assistance and accessible facilities at the station. "
                    "Availability varies by station and is not guaranteed by this app."}


def compass(lat1, lon1, lat2, lon2) -> str:
    return COMPASS[round(gis.bearing_deg(lat1, lon1, lat2, lon2) / 45) % 8]


def nearby_stops(stops: list, lat: float, lon: float, radius_m: float = 2500, limit: int = 8,
                 modes: tuple = ()) -> list:
    out = []
    for s in stops:
        if modes and s.get("mode") not in modes:
            continue
        d = gis.haversine_m(lat, lon, s["latitude"], s["longitude"])
        if d <= radius_m:
            out.append(dict(s, distance_m=round(d)))
    out.sort(key=lambda s: s["distance_m"])
    return out[:limit]


def _feature(kind, status, lat, lon, stop, source, verified, **extra) -> dict:
    return {"type": kind, "status": status, "latitude": lat, "longitude": lon,
            "distance_m": round(gis.haversine_m(stop["latitude"], stop["longitude"], lat, lon)),
            "direction": compass(stop["latitude"], stop["longitude"], lat, lon),
            "source": source, "verified": verified, "demo": source == "demo_sample", **extra}


def _graph_features(graph, stop) -> list:
    cl = routing_service.get_classified(graph)
    found = {}
    for (u, v, k), c in cl.items():
        lat = (graph.nodes[u]["y"] + graph.nodes[v]["y"]) / 2
        lon = (graph.nodes[u]["x"] + graph.nodes[v]["x"]) / 2
        d = gis.haversine_m(stop["latitude"], stop["longitude"], lat, lon)
        if d > 250:
            continue
        source = str(graph[u][v][k].get("survey_source") or "osm")
        verified = c["verified"]
        candidates = []
        if c["lift_status"]:
            candidates.append(("lift", "available" if c["lift"] else "out_of_order", {}))
        if c["ramp"]:
            slope = c["slope_pct"]
            candidates.append(("ramp", "available", {"slope_percent": slope, "width_cm": c["width_cm"],
                                                       "steep": bool(slope and slope > 8.33)}))
        if c["tactile"] and d <= 150:
            candidates.append(("tactile_paving", "available", {}))
        if c["stairs"] and d <= 120:
            candidates.append(("stairs", "avoid", {}))
        for kind, status, extra in candidates:
            key = (kind, round(lat / 0.00025), round(lon / 0.00025))
            feat = _feature(kind, status, lat, lon, stop, source, verified, **extra)
            if key not in found or feat["distance_m"] < found[key]["distance_m"]:
                found[key] = feat
    return list(found.values())


def _stop_tag_features(stop) -> list:
    """Features the OSM stop itself is tagged with (bench, shelter, tactile paving, lift ...)."""
    t = stop.get("tags") or {}
    lat, lon = stop["latitude"], stop["longitude"]
    out = []
    if t.get("bench") == "yes":
        out.append(_feature("resting_point", "available", lat, lon, stop, "osm", False))
    if t.get("shelter") == "yes" or t.get("covered") == "yes":
        out.append(_feature("shelter", "available", lat, lon, stop, "osm", False))
    if t.get("tactile_paving") == "yes":
        out.append(_feature("tactile_paving", "available", lat, lon, stop, "osm", False))
    if t.get("elevator") == "yes":
        out.append(_feature("lift", "available", lat, lon, stop, "osm", False))
    if t.get("toilets:wheelchair") == "yes":
        out.append(_feature("accessible_toilet", "available", lat, lon, stop, "osm", False))
    for key, kind in (("departures_board", "information_display"), ("passenger_information_display", "information_display"),
                      ("speech_output", "audio_announcements"), ("tactile_map", "tactile_map")):
        if t.get(key) == "yes" and not any(f["type"] == kind for f in out):
            out.append(_feature(kind, "available", lat, lon, stop, "osm", False))
    return out


def _facility_features(facilities: list, stop) -> list:
    out = []
    for f in facilities:
        d = gis.haversine_m(stop["latitude"], stop["longitude"], f["latitude"], f["longitude"])
        if d > 300:
            continue
        tag = f["accessibility_status"]
        accessible = tag in ("yes", "designated")
        base = dict(name=f.get("name") if f.get("named", True) else None)
        if f["category"] == "entrance":
            kind = "accessible_entrance" if accessible else "entrance"
            status = "available" if accessible else ("not_accessible" if tag == "no" else "unknown")
        elif f["category"] == "toilets":
            if tag == "no":
                continue
            kind, status = ("accessible_toilet", "available") if accessible else ("toilet", "unknown")
        elif f["category"] == "lift":
            # a mapped lift exists; only an explicit wheelchair=no counts against it
            kind, status = "lift", ("not_accessible" if tag == "no" else "available")
        elif f["category"] == "resting_point":
            kind, status = "resting_point", "available"
        else:
            continue
        out.append(_feature(kind, status, f["latitude"], f["longitude"], stop, "osm", False, **base))
    return out


def _summary(stop, features) -> dict:
    # Only features at the station itself count toward the summary (a lift 300 m away may serve
    # a different building).
    avail = [f for f in features if f["type"] in STEP_FREE_TYPES and f["status"] == "available"
             and f["distance_m"] <= SUMMARY_RADIUS_M]
    if any(f["verified"] for f in avail):
        level = "verified"
    elif stop["accessibility_status"] == "no":
        level = "not_accessible"
    elif any(not f["demo"] for f in avail) or stop["accessibility_status"] == "yes":
        level = "reported"      # community-reported (OSM tag), not field verified
    elif avail:
        level = "demo"          # only demonstration data
    elif stop["accessibility_status"] == "limited":
        level = "limited"
    else:
        level = "unknown"
    return {"step_free": level, "stop_tag": stop["accessibility_status"],
            "step_free_feature_count": len(avail)}


def _alternatives(graph, stops, stop, req, limit=3) -> list:
    others = []
    for s in stops:
        if s["stop_id"] == stop["stop_id"] or s["accessibility_status"] != "yes":
            continue
        d = gis.haversine_m(stop["latitude"], stop["longitude"], s["latitude"], s["longitude"])
        if d <= 2500:
            others.append((d, s))
    others.sort(key=lambda t: t[0])
    out = []
    for d, s in others[:limit]:
        item = {"stop_id": s["stop_id"], "name": s["name"], "latitude": s["latitude"],
                "longitude": s["longitude"], "straight_line_m": round(d),
                "accessibility_status": s["accessibility_status"], "step_free_route": None}
        try:
            r = routing_service.compute_route(graph, (stop["latitude"], stop["longitude"]),
                                              (s["latitude"], s["longitude"]), req)
            item["step_free_route"] = {"distance_m": r["distance_m"], "minutes": r["estimated_duration_min"],
                                       "stairs_present": r["stairs_present"],
                                       "accessibility_detail": r["accessibility_detail"]}
        except routing_service.NoRouteError as e:
            item["step_free_route_error"] = str(e)
        out.append(item)
    return out


def access_info(graph, stops: list, facilities: list, stop_id: str, req: dict,
                origin: Optional[tuple] = None, stop: Optional[dict] = None) -> dict:
    stop = stop or next((s for s in stops if s["stop_id"] == stop_id), None)
    if stop is None:
        raise KeyError(stop_id)
    features = (_graph_features(graph, stop) if graph is not None else [])
    features += _facility_features(facilities, stop) + _stop_tag_features(stop)
    features.sort(key=lambda f: (f["type"] == "stairs", f["distance_m"]))
    summary = _summary(stop, features)
    step_req = {**req, "step_free": True}

    access_route = access_route_error = None
    if origin is not None:
        try:
            r = routing_service.compute_route(graph, origin, (stop["latitude"], stop["longitude"]), step_req)
            access_route = {k: r[k] for k in ("distance_m", "estimated_duration_min", "accessibility_status",
                                              "accessibility_detail", "stairs_present", "instructions", "geometry")}
            access_route["shortest_distance_m"] = r["comparison"]["shortest"]["distance_m"]
            access_route["shortest_has_stairs"] = r["comparison"]["shortest"]["stairs_present"]
        except routing_service.NoRouteError as e:
            access_route_error = {"code": getattr(e, "code", None), "message": str(e)}

    alternatives = _alternatives(graph, stops, stop, step_req) if graph is not None and summary["step_free"] in (
        "unknown", "not_accessible", "limited", "demo") else []
    return {"stop": {**{k: stop[k] for k in ("stop_id", "name", "latitude", "longitude", "accessibility_status", "source")},
                     "mode": stop.get("mode", "bus"), "wheelchair_note": (stop.get("tags") or {}).get("wheelchair:description")},
            "summary": summary, "features": features, "access_route": access_route,
            "access_route_error": access_route_error, "alternatives": alternatives, "help": HELPLINE,
            "data_note": "Features come from OpenStreetMap and the infrastructure survey. Entries with "
                         "demo=true are demonstration data and verified=false means not confirmed on site."}
