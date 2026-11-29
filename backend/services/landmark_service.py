"""Turn-by-turn instructions built from real mapped landmarks only."""
import difflib
import math
from typing import Optional

from services import gis_service as gis

TURN_THRESHOLD_DEG = 30
LANDMARK_RADIUS_M = 40


def _turn_word(delta: float) -> str:
    d = (delta + 540) % 360 - 180  # -180..180
    if abs(d) < TURN_THRESHOLD_DEG:
        return "straight"
    if abs(d) > 150:
        return "u-turn"
    side = "right" if d > 0 else "left"
    return f"slight {side}" if abs(d) < 60 else side


def nearest_landmark(lat: float, lon: float, landmarks: list, radius_m: float = LANDMARK_RADIUS_M) -> Optional[dict]:
    best, best_d = None, radius_m
    for lm in landmarks:
        d = gis.haversine_m(lat, lon, lm["latitude"], lm["longitude"])
        if d <= best_d:
            best, best_d = lm, d
    return best


def build_instructions(graph, node_path: list, hop_edges: list, landmarks: list) -> list:
    """hop_edges: normalised edge classifications aligned with node_path hops.
    Groups hops into legs, splitting on turns >30 deg, stairs/ramp changes."""
    if len(node_path) < 2:
        return []
    pts = [(graph.nodes[n]["y"], graph.nodes[n]["x"]) for n in node_path]
    bearings = [gis.bearing_deg(*pts[i], *pts[i + 1]) for i in range(len(pts) - 1)]

    legs, cur = [], {"start": 0, "dist": 0.0, "stairs": False, "ramp": False, "lift": False}
    for i, e in enumerate(hop_edges):
        if i > 0:
            delta = bearings[i] - bearings[i - 1]
            turn = _turn_word(delta)
            feature_change = (e["stairs"] != hop_edges[i - 1]["stairs"]) or (bool(e["ramp"]) != bool(hop_edges[i - 1]["ramp"]))
            if turn != "straight" or feature_change:
                cur["end"] = i
                cur["next_turn"] = turn if turn != "straight" else None
                legs.append(cur)
                cur = {"start": i, "dist": 0.0, "stairs": False, "ramp": False, "lift": False}
        cur["dist"] += e["length"]
        cur["stairs"] |= bool(e["stairs"])
        cur["ramp"] |= bool(e["ramp"])
        cur["lift"] |= bool(e.get("lift"))
    cur["end"] = len(hop_edges)
    cur["next_turn"] = None
    legs.append(cur)

    # merge tiny legs (<8 m) into previous to avoid noisy instructions
    merged = []
    for leg in legs:
        if merged and leg["dist"] < 8 and not leg["stairs"]:
            merged[-1]["dist"] += leg["dist"]
            merged[-1]["end"] = leg["end"]
            merged[-1]["next_turn"] = leg["next_turn"]
            merged[-1]["ramp"] |= leg["ramp"]
        else:
            merged.append(leg)

    instructions = []
    for idx, leg in enumerate(merged):
        end_lat, end_lon = pts[leg["end"]]
        lm = nearest_landmark(end_lat, end_lon, landmarks)
        dist = round(leg["dist"])
        action = "walk"
        text = f"Walk {dist} metres" if idx == 0 else f"Continue {dist} metres"
        if leg["stairs"]:
            action = "stairs"
            text = f"Use the stairs for {dist} metres"
        elif leg["lift"]:
            action = "lift"
            text = f"Use the lift ({dist} metres)"
        elif leg["ramp"]:
            action = "ramp"
            text = f"Use the ramp for {dist} metres"
        turn = leg.get("next_turn")
        if turn and lm:
            text += f", then turn {turn} near {lm['name']}"
        elif turn:
            text += f", then turn {turn}"
        elif lm and leg["end"] != len(hop_edges):
            text += f" towards {lm['name']}"
        if leg["end"] == len(hop_edges):
            text += ", you have arrived" + (f" near {lm['name']}" if lm else "")
        instructions.append({"instruction": text, "distance_m": round(leg["dist"]),
                             "landmark": lm["name"] if lm else None,
                             "action": action, "maneuver": turn,
                             "leg_ends_at_destination": leg["end"] == len(hop_edges)})
    return instructions


def search_landmarks(query: str, landmarks: list, limit: int = 5) -> list:
    """Fuzzy match query against names and aliases (en/hi/mr transliterations)."""
    q = query.strip().lower()
    scored = []
    for lm in landmarks:
        names = [lm["name"]] + list(lm.get("aliases") or [])
        best = 0.0
        for n in names:
            n = n.lower()
            if q == n:
                score = 1.0
            elif q in n:                     # typing a prefix or part of a name
                score = 0.9
            elif len(n) >= 4 and len(n) >= 0.2 * len(q) and n in q:
                score = 0.85                 # a name inside a longer phrase ("take me to bandra station");
                                             # a tiny name like "W" inside gibberish must never match
            else:
                score = difflib.SequenceMatcher(None, q, n).ratio()
            best = max(best, score)
        if best >= 0.72:   # misspellings only; a loose match is worse than no match
            scored.append((best, lm))
    scored.sort(key=lambda t: -t[0])
    return [dict(lm, score=round(s, 2)) for s, lm in scored[:limit]]
