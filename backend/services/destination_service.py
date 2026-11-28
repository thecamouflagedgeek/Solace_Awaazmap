"""Resolve a spoken destination ("take me to the hospital", "Mujhe station jaana hai", "वांद्रे") to
concrete candidate places near the user, using the en/hi/mr alias file."""
import json
import re
from typing import Optional

import config
from services import facility_service, gis_service as gis, landmark_service

_ALIASES = None
FACILITY_CATEGORIES = {"hospital", "pharmacy", "toilets", "resting_point", "entrance", "lift"}


def aliases() -> dict:
    global _ALIASES
    if _ALIASES is None:
        _ALIASES = json.loads((config.BASE_DIR / "data" / "aliases.json").read_text(encoding="utf-8"))
    return _ALIASES


def _norm(text: str) -> str:
    return re.sub(r"\s+", " ", re.sub(r"[?!.,;:।]", " ", text.lower())).strip()


def _term_in(term: str, text: str) -> bool:
    term = _norm(term)
    if not term:
        return False
    if term.isascii():  # Latin terms must match whole words so "rest" does not hit "restaurant"
        return re.search(rf"(?<![a-z]){re.escape(term)}(?![a-z])", text) is not None
    return term in text


def detect_category(query: str) -> Optional[str]:
    q = _norm(query)
    best, best_len = None, 0
    for cat, terms in aliases()["categories"].items():
        for t in terms:
            if _term_in(t, q) and len(t) > best_len:
                best, best_len = cat, len(t)
    return best


def with_name_aliases(landmarks: list) -> list:
    """Attach hi/mr aliases from the alias file to landmarks whose name matches."""
    out = []
    for lm in landmarks:
        extra = []
        for key, terms in aliases().get("names", {}).items():
            if key.lower() in lm["name"].lower():
                extra += terms
        out.append(dict(lm, aliases=list(lm.get("aliases") or []) + extra) if extra else lm)
    return out


def resolve(query: str, lat: float, lon: float, facilities: list, landmarks: list,
            requirements: Optional[dict] = None, limit: int = 3) -> dict:
    category = detect_category(query)
    candidates = []
    if category in FACILITY_CATEGORIES:
        pool = [f for f in facilities if f["category"] == category]
        for f in facility_service.nearby(pool, lat, lon, requirements, radius_m=3000, limit=limit):
            candidates.append({"name": f["name"], "type": category, "latitude": f["latitude"],
                               "longitude": f["longitude"], "distance_m": f["distance_m"],
                               "accessibility_status": f["accessibility_status"]})
    elif category == "station":
        pool = [l for l in landmarks if l["category"] in ("station", "halt")]
        for l in sorted(pool, key=lambda l: gis.haversine_m(lat, lon, l["latitude"], l["longitude"]))[:limit]:
            candidates.append({"name": l["name"], "type": "station", "latitude": l["latitude"],
                               "longitude": l["longitude"],
                               "distance_m": round(gis.haversine_m(lat, lon, l["latitude"], l["longitude"])),
                               "accessibility_status": l["accessibility_status"]})
    if not candidates:  # fall back to fuzzy name / alias match
        for l in landmark_service.search_landmarks(query, with_name_aliases(landmarks), limit):
            candidates.append({"name": l["name"], "type": l["category"], "latitude": l["latitude"],
                               "longitude": l["longitude"],
                               "distance_m": round(gis.haversine_m(lat, lon, l["latitude"], l["longitude"])),
                               "accessibility_status": l["accessibility_status"], "match_score": l["score"]})
    return {"query": query, "interpreted_category": category, "candidates": candidates,
            "needs_confirmation": len(candidates) != 1}
