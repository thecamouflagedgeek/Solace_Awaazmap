"""Accessibility-aware routing: hard constraints first, then A* over adjusted cost."""
import math
from typing import Optional

import networkx as nx

import config
from services import accessibility_service as acc
from services import gis_service as gis
from services import landmark_service as lms


class NoRouteError(Exception):
    def __init__(self, message: str, code: str = "unreachable"):
        super().__init__(message)
        self.code = code


def _classify_all(graph) -> dict:
    return {(u, v, k): acc.classify_edge(d) for u, v, k, d in graph.edges(keys=True, data=True)}


def get_classified(graph) -> dict:
    cache = graph.graph.get("_classified")
    if cache is None:
        cache = _classify_all(graph)
        graph.graph["_classified"] = cache
    return cache


def _weight_fn(graph, classified, req, weights, enforce: bool):
    def weight(u, v, parallel):
        best = None
        for k in parallel:
            c = classified[(u, v, k)]
            if enforce and not acc.is_allowed(c, req):
                continue
            cost = acc.edge_cost(c, req, weights) if enforce else max(0.01, c["length"])
            best = cost if best is None else min(best, cost)
        return best  # None -> edge excluded
    return weight


def _components(graph, req) -> dict:
    """node -> strongly-connected component id under the hard constraints (cached per constraint set)."""
    key = tuple((k, req.get(k)) for k in ("step_free", "wheelchair_accessible", "avoid_steep_slopes",
                                           "max_slope_percent", "min_width_cm"))
    cache = graph.graph.setdefault("_scc", {})
    if key not in cache:
        classified = get_classified(graph)
        h = nx.DiGraph()
        h.add_nodes_from(graph.nodes)
        h.add_edges_from((u, v) for (u, v, k), c in classified.items() if acc.is_allowed(c, req))
        comp = {}
        for i, nodes in enumerate(nx.strongly_connected_components(h)):
            for n in nodes:
                comp[n] = i
        cache[key] = comp
    return cache[key]


def _choose_pair(src_c, dst_c, comp, same_node_ok: bool = False):
    """Closest snapped (source, destination) nodes that can actually reach each other.
    Distinct nodes are required unless the two points really are close together."""
    pairs = sorted(((sd + dd, s, d, sd, dd) for s, sd in src_c for d, dd in dst_c
                    if (comp is None or comp[s] == comp[d]) and (same_node_ok or s != d)))
    return pairs[0][1:] if pairs else None


def _astar(graph, s, t, weight, scale):
    def h(a, b):
        return scale * gis.haversine_m(graph.nodes[a]["y"], graph.nodes[a]["x"],
                                       graph.nodes[b]["y"], graph.nodes[b]["x"])
    try:
        return nx.astar_path(graph, s, t, heuristic=h, weight=weight)
    except nx.NetworkXNoPath:
        raise NoRouteError("no path between the given points")


def _pick_hop_edges(graph, classified, path, req, enforce, weights):
    hops = []
    for u, v in zip(path[:-1], path[1:]):
        best_k, best_cost = None, None
        for k in graph[u][v]:
            c = classified[(u, v, k)]
            if enforce and not acc.is_allowed(c, req):
                continue
            cost = acc.edge_cost(c, req, weights) if enforce else c["length"]
            if best_cost is None or cost < best_cost:
                best_k, best_cost = k, cost
        hops.append((u, v, best_k))
    return hops


def _geometry(graph, hops) -> dict:
    coords = []
    for u, v, k in hops:
        data = graph[u][v][k]
        geom = data.get("geometry")
        if geom is not None and hasattr(geom, "coords"):
            pts = [(x, y) for x, y in geom.coords]
            ux, uy = graph.nodes[u]["x"], graph.nodes[u]["y"]
            if math.hypot(pts[0][0] - ux, pts[0][1] - uy) > math.hypot(pts[-1][0] - ux, pts[-1][1] - uy):
                pts.reverse()
        else:
            pts = [(graph.nodes[u]["x"], graph.nodes[u]["y"]), (graph.nodes[v]["x"], graph.nodes[v]["y"])]
        for p in pts:
            if not coords or coords[-1] != list(p):
                coords.append([p[0], p[1]])
    return {"type": "LineString", "coordinates": coords}



def _accessibility_sections(graph, hops, classified, requirements):
    sections = []
    wheelchair_requirements = {**requirements, "wheelchair_accessible": True}
    for hop in hops:
        edge = classified[hop]
        feature = next((name for name in ("stairs", "lift", "ramp") if edge.get(name)), None)
        # Elevation estimates remain in the route summary. They are not surveyed barriers.
        tagged = {**edge, "slope_pct": None} if edge["slope_source"] == "dem" else edge
        barrier = (not acc.is_allowed(tagged, wheelchair_requirements)
                   or tagged["surface"] in acc.POOR_SURFACES
                   or tagged["smoothness"] in acc.ROUGH_SMOOTHNESS)
        status = "barrier" if barrier else "verified" if edge["verified"] else "unknown"
        coords = _geometry(graph, [hop])["coordinates"]
        if sections and sections[-1]["status"] == status and sections[-1]["feature"] == feature:
            sections[-1]["geometry"]["coordinates"].extend(coords[1:])
        else:
            sections.append({"status": status, "feature": feature,
                             "geometry": {"type": "LineString", "coordinates": coords}})
    return sections


def _summarise(graph, classified, hops, req, node_path, landmarks, speed_mps):
    cs = [classified[h] for h in hops]
    distance = sum(c["length"] for c in cs)
    unknown = sum(1 for c in cs if acc.is_unknown_segment(c, req))
    verified = sum(1 for c in cs if c["verified"])
    if unknown == 0 and cs and verified / len(cs) >= 0.5:
        status = "verified_for_profile"
    elif unknown == 0:
        status = "no_known_barriers"
    elif unknown < len(cs):
        status = "partially_verified"
    else:
        status = "unverified"
    known = [c for c in cs if c["slope_pct"] is not None]
    steepest = max(known, key=lambda c: c["slope_pct"], default=None)
    hazards = {
        "max_slope_percent": steepest["slope_pct"] if steepest else None,
        "max_slope_source": steepest["slope_source"] if steepest else None,
        "steep_m": round(sum(c["length"] for c in known if c["slope_pct"] >= acc.STEEP_NOTICE_PERCENT)),
        "rough_surface_m": round(sum(c["length"] for c in cs if c["surface"] in acc.POOR_SURFACES
                                     or c["smoothness"] in acc.ROUGH_SMOOTHNESS)),
    }
    return {
        **hazards,
        "distance_m": round(distance),
        "estimated_duration_min": max(1, round(distance / speed_mps / 60)),
        # Contract values are verified_for_profile | inaccessible | unknown; the finer level is in the detail field.
        "accessibility_status": "verified_for_profile" if status == "verified_for_profile" else "unknown",
        "accessibility_detail": status,
        "stairs_present": any(c["stairs"] for c in cs),
        "ramps_available": sum(1 for c in cs if c["ramp"]),
        "unknown_segments": unknown,
        "verified_segments": verified,
        "total_segments": len(cs),
        "geometry": _geometry(graph, hops),
        "instructions": lms.build_instructions(graph, node_path, cs, landmarks),
    }


def compute_route(graph, source: tuple, destination: tuple, req: Optional[dict] = None,
                  landmarks: Optional[list] = None, weights: Optional[dict] = None) -> dict:
    """source/destination = (lat, lon). Returns accessible route plus the plain shortest route for comparison.
    Endpoints snap only to nodes that can reach each other under the user's constraints; the snap
    distances are returned so the app can tell the user."""
    req = {**acc.default_requirements(), **(req or {})}
    weights = weights or config.WEIGHTS
    landmarks = landmarks or []
    classified = get_classified(graph)

    src_c = gis.nearest_nodes_d(graph, *source)
    dst_c = gis.nearest_nodes_d(graph, *destination)
    if not src_c or not dst_c:
        point = "origin" if not src_c else "destination"
        raise NoRouteError(f"The {point} is outside the mapped walking network",
                           f"{point}_outside_coverage")

    speed = config.WALK_SPEED_MPS["default"]
    if req.get("wheelchair_accessible"):
        speed = config.WALK_SPEED_MPS["wheelchair"]
    elif req.get("limited_walking"):
        speed = config.WALK_SPEED_MPS["limited_walking"]

    close = gis.haversine_m(*source, *destination) < 60
    pair = _choose_pair(src_c, dst_c, _components(graph, req), same_node_ok=close)
    short_w = _weight_fn(graph, classified, req, weights, False)
    if pair is None:
        # Explain the failure: does a stairs-only route exist?
        s0, d0 = src_c[0][0], dst_c[0][0]
        sp = _astar(graph, s0, d0, short_w, 1.0)
        shortest = _summarise(graph, classified, _pick_hop_edges(graph, classified, sp, req, False, weights),
                              req, sp, landmarks, speed)
        raise NoRouteError(
            f"No step-free route exists in the mapped data between these points. A {shortest['distance_m']} m route "
            f"exists only via stairs. Missing ramps or lifts may not be surveyed yet." if shortest["stairs_present"]
            else "No route satisfies the confirmed accessibility requirements within the pilot area",
            "accessibility_constraints")
    s_node, d_node, s_snap, d_snap = pair

    shortest_path = _astar(graph, s_node, d_node, short_w, 1.0)
    shortest = _summarise(graph, classified, _pick_hop_edges(graph, classified, shortest_path, req, False, weights),
                          req, shortest_path, landmarks, speed)
    path = _astar(graph, s_node, d_node, _weight_fn(graph, classified, req, weights, True), 0.8 * weights["alpha"])
    hops = _pick_hop_edges(graph, classified, path, req, True, weights)
    result = _summarise(graph, classified, hops, req, path, landmarks, speed)
    result["accessibility_sections"] = _accessibility_sections(graph, hops, classified, req)
    result["snapped"] = {"source_m": round(s_snap), "destination_m": round(d_snap)}
    result["comparison"] = {"shortest": {k: shortest[k] for k in
                            ("distance_m", "estimated_duration_min", "stairs_present", "geometry",
                             "max_slope_percent", "steep_m", "rough_surface_m")}}
    return result
