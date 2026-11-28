"""Geographic accessibility context for the Emergency Accessibility Packet.
Member 2's /api/emergency/{id}/rescue-packet calls rescue_geo_context() and merges it with
incident + consented medical data."""
from typing import Optional

from services import gis_service as gis, routing_service


def _midpoint(graph, u, v):
    return ((graph.nodes[u]["y"] + graph.nodes[v]["y"]) / 2, (graph.nodes[u]["x"] + graph.nodes[v]["x"]) / 2)


def rescue_geo_context(graph, landmarks: list, facilities: list, lat: float, lon: float,
                       radius_m: float = 150) -> dict:
    cl = routing_service.get_classified(graph)
    near_landmark = min(landmarks, key=lambda l: gis.haversine_m(lat, lon, l["latitude"], l["longitude"]), default=None)
    if near_landmark:
        d = gis.haversine_m(lat, lon, near_landmark["latitude"], near_landmark["longitude"])
        near_landmark = {"name": near_landmark["name"], "distance_m": round(d)} if d <= 300 else None

    barriers, accesses = [], []
    for (u, v, k), c in cl.items():
        mlat, mlon = _midpoint(graph, u, v)
        d = gis.haversine_m(lat, lon, mlat, mlon)
        if d > radius_m:
            continue
        item = {"distance_m": round(d), "latitude": mlat, "longitude": mlon, "verified": c["verified"]}
        if c["stairs"]:
            barriers.append({**item, "type": "stairs"})
        if c["ramp"]:
            accesses.append({**item, "type": "ramp", "slope_percent": c["slope_pct"]})
    barriers = sorted({(b["latitude"], b["longitude"]): b for b in barriers}.values(), key=lambda b: b["distance_m"])[:5]
    accesses = sorted({(a["latitude"], a["longitude"]): a for a in accesses}.values(), key=lambda a: a["distance_m"])[:5]

    hospitals = [f for f in facilities if f["category"] == "hospital"]
    hosp = min(hospitals, key=lambda f: gis.haversine_m(lat, lon, f["latitude"], f["longitude"]), default=None)
    return {
        "location": {"latitude": lat, "longitude": lon},
        "nearest_landmark": near_landmark,
        "nearby_barriers": barriers,
        "nearby_accessible_access": accesses,
        "nearest_hospital": ({"name": hosp["name"], "accessibility_status": hosp["accessibility_status"],
                              "distance_m": round(gis.haversine_m(lat, lon, hosp["latitude"], hosp["longitude"]))}
                             if hosp else None),
        "data_note": "Derived from OSM and any imported survey rows; entries with verified=false are unconfirmed.",
    }
