"""Resolve a spoken destination ("take me to the hospital", "Mujhe station jaana hai", "वांद्रे") to
concrete candidate places near the user, using the en/hi/mr alias file."""
import json
import re
from typing import Optional

import config
from services import facility_service, gis_service as gis, landmark_service

_ALIASES = None
FACILITY_CATEGORIES = {"hospital", "pharmacy", "toilets", "resting_point", "entrance", "lift"}
# spoken word -> transport stop modes
STOP_CATEGORIES = {"station": ("train", "metro", "monorail"), "metro": ("metro",), "bus_stop": ("bus",),
                   "monorail": ("monorail",), "ferry": ("ferry",)}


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


STOPWORDS = {"the", "to", "a", "an", "near", "nearest", "nearby", "me", "take", "find", "go", "at", "in",
             "of", "for", "is", "there", "show", "my", "i", "want", "need", "ke", "ka", "ko", "mujhe", "jaana",
             "hai", "paas", "mala", "la", "jaycha", "aahe", "pahije", "chahiye", "मला", "पाहिजे", "मुझे", "चाहिए",
             "जाना", "है", "को", "के", "का", "पास", "जायचं", "आहे", "ला", "जाने"}


def _remaining_words(query: str, category: str) -> list:
    """Words left once the category term (e.g. 'station') and filler words are removed:
    'bandra station' -> ['bandra']."""
    text = _norm(query)
    for term in sorted(aliases()["categories"].get(category, []), key=len, reverse=True):
        t = _norm(term)
        if term and t and _term_in(t, text):
            text = re.sub(rf"(?<![a-z]){re.escape(t)}(?![a-z])", " ", text) if t.isascii() else text.replace(t, " ")
    return [w for w in text.split() if len(w) > 1 and w not in STOPWORDS]


def _prefer_named(pool: list, words: list) -> list:
    """If the user named a place ('Bandra station'), keep only matching pool entries when any exist."""
    if not words:
        return pool
    named = [p for p in pool if all(w in p["name"].lower() for w in words)]
    # a place called exactly what was typed ('Dadar') outranks longer names ('SBI-Dadar Metro')
    named.sort(key=lambda p: 0 if p["name"].lower().strip() == " ".join(words) else 1)
    return named or pool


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
            requirements: Optional[dict] = None, limit: int = 3, stops: Optional[list] = None,
            radius_m: float = 3000, strict_stop_name: bool = False) -> dict:
    category = detect_category(query)
    candidates = []
    if category in FACILITY_CATEGORIES:
        pool = _prefer_named([f for f in facilities if f["category"] == category],
                             _remaining_words(query, category))
        for f in facility_service.nearby(pool, lat, lon, requirements, radius_m=radius_m, limit=limit):
            candidates.append({"name": f["name"], "type": category, "latitude": f["latitude"],
                               "longitude": f["longitude"], "distance_m": f["distance_m"],
                               "accessibility_status": f["accessibility_status"]})
    elif category in STOP_CATEGORIES:
        modes = STOP_CATEGORIES[category]
        if stops is not None:
            pool = [dict(st, category=category, id=st["stop_id"]) for st in stops if st.get("mode") in modes]
        else:
            pool = [dict(l, name=l["name"]) for l in landmarks if l["category"] in ("station", "halt")]
        words = _remaining_words(query, category)
        if strict_stop_name and words:
            pool = [item for item in pool if all(word in item["name"].lower() for word in words)]
        else:
            pool = _prefer_named(pool, words)
        for st in sorted(pool, key=lambda p: gis.haversine_m(lat, lon, p["latitude"], p["longitude"]))[:limit]:
            candidates.append({"name": st["name"], "type": category, "latitude": st["latitude"],
                               "longitude": st["longitude"],
                               "distance_m": round(gis.haversine_m(lat, lon, st["latitude"], st["longitude"])),
                               "accessibility_status": st.get("accessibility_status", "unknown"),
                               "stop_id": st.get("stop_id"), "mode": st.get("mode")})
    if not candidates:  # fall back to fuzzy name / alias match
        for l in landmark_service.search_landmarks(query, with_name_aliases(landmarks), limit):
            candidates.append({"name": l["name"], "type": l["category"], "latitude": l["latitude"],
                               "longitude": l["longitude"],
                               "distance_m": round(gis.haversine_m(lat, lon, l["latitude"], l["longitude"])),
                               "accessibility_status": l["accessibility_status"], "match_score": l["score"]})
    return {"query": query, "interpreted_category": category, "candidates": candidates,
            "needs_confirmation": len(candidates) != 1}
