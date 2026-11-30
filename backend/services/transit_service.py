"""Turns planner output into journeys the app can show: real step-free walking legs, rides with
their stops, and the accessibility of every station used to board, alight or change."""
import math
from typing import Optional

from services import gis_service as gis
from services import routing_service
from services.transit_planner import TransitNetwork, needs_step_free, walk_speed_m_per_min, WALK_DETOUR

LEVEL_ORDER = {"reported": 0, "limited": 1, "unknown": 2, "not_accessible": 3}


def _station(net: TransitNetwork, sid: int) -> dict:
    s = net.stations[sid]
    return {"id": sid, "name": s["name"], "mode": s["mode"], "latitude": s["lat"], "longitude": s["lon"],
            "stop_id": s["stop_id"] or f"osm-transit-{sid}",
            "level": s["level"], "status": s["status"], "features": s["features"]}


def _straight_walk(a, b, req) -> dict:
    d = gis.haversine_m(a[0], a[1], b[0], b[1])
    return {"distance_m": round(d * WALK_DETOUR),
            "estimated_duration_min": max(1, round(d * WALK_DETOUR / walk_speed_m_per_min(req))),
            "estimated": True, "geometry": {"type": "LineString", "coordinates": [[a[1], a[0]], [b[1], b[0]]]}}


class _Walker:
    """Real walking routes between two points (cached for the request); straight-line estimate on failure."""

    def __init__(self, store, req, landmarks_for):
        self.store, self.req, self.landmarks_for = store, req, landmarks_for
        self.cache = {}

    def walk(self, a: tuple, b: tuple) -> dict:
        key = (round(a[0], 5), round(a[1], 5), round(b[0], 5), round(b[1], 5))
        if key in self.cache:
            return self.cache[key]
        if gis.haversine_m(a[0], a[1], b[0], b[1]) < 15:
            out = {"distance_m": 0, "estimated_duration_min": 0, "geometry": {"type": "LineString", "coordinates": []},
                   "instructions": [], "stairs_present": False, "accessibility_status": "unknown"}
        else:
            try:
                graph = self.store.graph_for([a, b], margin_m=800)
                r = routing_service.compute_route(graph, a, b, self.req, self.landmarks_for(a, b))
                out = {k: r[k] for k in ("distance_m", "estimated_duration_min", "geometry", "instructions",
                                         "stairs_present", "accessibility_status", "accessibility_detail")}
            except routing_service.NoRouteError as e:
                out = {**_straight_walk(a, b, self.req), "error": e.code, "instructions": [], "stairs_present": None,
                       "accessibility_status": "unknown"}
        self.cache[key] = out
        return out


def _real_distances(net: TransitNetwork, store, req, point: tuple, per_mode: int = 6, cutoff_m: float = 4500):
    """Step-free walking metres from a point to its nearby stations, in one search over the walking
    network. Returns {station: metres}, or None if the point is not covered (the planner then
    falls back to straight-line estimates)."""
    straight = net.candidates(point[0], point[1], None, per_mode)
    if not straight:
        return {}
    pts = [point] + [(net.lat[sid], net.lon[sid]) for sid, _ in straight]
    try:
        graph = store.graph_for(pts, margin_m=500, max_tiles=36)
    except routing_service.NoRouteError:
        return None
    src = gis.nearest_nodes_d(graph, point[0], point[1])
    if not src:
        return None
    classified = routing_service.get_classified(graph)
    allowed = lambda c: routing_service.acc.is_allowed(c, req)

    def weight(u, v, parallel):
        best = None
        for k in parallel:
            c = classified[(u, v, k)]
            if allowed(c):
                best = c["length"] if best is None else min(best, c["length"])
        return best

    comp = routing_service._components(graph, req)
    reach = [(n, d) for n, d in src if comp.get(n) == comp.get(src[0][0])] or src[:1]
    lengths = routing_service.nx.single_source_dijkstra_path_length(graph, reach[0][0], cutoff=cutoff_m, weight=weight)
    out = {}
    for sid, _ in straight:
        near = gis.nearest_nodes_d(graph, float(net.lat[sid]), float(net.lon[sid]), k=6, slack_m=60)
        options = [lengths[n] + d for n, d in near if n in lengths]
        if options:
            out[sid] = min(options) + reach[0][1]
    return out


def build(net: TransitNetwork, store, origin: tuple, destination: tuple, req: dict, landmarks_for,
          limit: int = 4) -> dict:
    walker = _Walker(store, req, landmarks_for)
    step_free_walk = needs_step_free(req)

    def transfer_check(a: int, b: int):
        sa, sb = net.stations[a], net.stations[b]
        w = walker.walk((sa["lat"], sa["lon"]), (sb["lat"], sb["lon"]))
        if w.get("error") and step_free_walk and w["error"] in ("accessibility_constraints", "unreachable"):
            return None      # no usable step-free walk between these two stations
        return w["distance_m"]

    plans = net.journeys(origin, destination, req, limit,
                         start_m=_real_distances(net, store, req, origin),
                         end_m=_real_distances(net, store, req, destination),
                         transfer_check=transfer_check)
    step_free = needs_step_free(req)
    out = []
    for plan in plans:
        legs, used, walk_m, issues = [], [], 0, []
        coords = []
        rides = [l for l in plan["legs"] if l["type"] == "ride"]
        for i, leg in enumerate(plan["legs"]):
            if leg["type"] == "ride":
                stations = [_station(net, s) for s in leg["stations"]]
                geometry = [[s["longitude"], s["latitude"]] for s in stations]
                legs.append({"type": "ride", "mode": leg["mode"], "line": leg.get("line_name"), "ref": leg.get("ref"),
                             "operator": leg.get("operator"), "towards": leg.get("towards"),
                             "from": stations[0], "to": stations[-1], "intermediate": [s["name"] for s in stations[1:-1]],
                             "stops": len(stations) - 1, "minutes": leg["minutes"], "wait_minutes": leg["wait_minutes"],
                             "estimated": True, "geometry": {"type": "LineString", "coordinates": geometry}})
                used += [("board", stations[0]), ("alight", stations[-1])]
                coords += geometry
            else:
                role = leg["role"]
                if role == "access":
                    a, b_st = origin, net.stations[leg["to"]]
                    b = (b_st["lat"], b_st["lon"])
                    frm, to = None, _station(net, leg["to"])
                elif role == "egress":
                    a_st = net.stations[leg["from"]]
                    a, b = (a_st["lat"], a_st["lon"]), destination
                    frm, to = _station(net, leg["from"]), None
                else:
                    a_st, b_st = net.stations[leg["from"]], net.stations[leg["to"]]
                    a, b = (a_st["lat"], a_st["lon"]), (b_st["lat"], b_st["lon"])
                    frm, to = _station(net, leg["from"]), _station(net, leg["to"])
                w = walker.walk(a, b)
                walk_m += w["distance_m"]
                legs.append({"type": "walk", "role": role, "from": frm, "to": to, "distance_m": w["distance_m"],
                             "minutes": w["estimated_duration_min"], "stairs_present": w.get("stairs_present"),
                             "accessibility_status": w.get("accessibility_status"),
                             "instructions": w.get("instructions", [])[:6], "geometry": w["geometry"],
                             "error": w.get("error"), "estimated": w.get("estimated", False)})
                coords += w["geometry"]["coordinates"]
                if role == "transfer":
                    used.append(("change", to))
        by_station = {}
        for role, st in used:
            entry = by_station.setdefault(st["id"], {"station": st, "roles": []})
            if role not in entry["roles"]:
                entry["roles"].append(role)
        for entry in by_station.values():
            st = entry["station"]
            if step_free and st["level"] != "reported":
                issues.append({"code": st["level"], "roles": entry["roles"], "station": st["name"],
                               "mode": st["mode"], "stop_id": st["stop_id"], "latitude": st["latitude"],
                               "longitude": st["longitude"]})
        worst = max((st["level"] for _, st in used), key=lambda l: LEVEL_ORDER[l], default="unknown")
        total = round(sum(l["minutes"] for l in legs))
        out.append({"id": plan["variant"], "variant": plan["variant"], "minutes": total, "score": plan["score"],
                    "changes": max(0, len(rides) - 1), "walk_m": walk_m, "relaxed_access": plan["relaxed_access"],
                    "accessibility": {"level": worst, "issues": issues,
                                      "step_free_requested": step_free},
                    "legs": legs, "geometry": {"type": "LineString", "coordinates": coords}})
    return {"journeys": out,
            "limitations": ["no_timetable", "times_estimated", "accessibility_from_map_data"],
            "requirements_applied": {k: v for k, v in req.items() if v not in (False, None)}}
