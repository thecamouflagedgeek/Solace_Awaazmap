"""Maps USER-CONFIRMED functional constraints to deterministic routing requirements.
Diagnoses are never used to infer abilities."""
from typing import Optional

from services import accessibility_service as acc


def profile_to_requirements(mobility_aid: Optional[str], constraints: Optional[dict], explicit: Optional[dict] = None) -> dict:
    req = acc.default_requirements()
    c = constraints or {}
    mobility_aid = (mobility_aid or "").strip().lower()
    if c.get("step_free"):
        req["step_free"] = True
    if c.get("wheelchair_accessible"):
        req["wheelchair_accessible"] = req["step_free"] = req["avoid_steep_slopes"] = True
    if c.get("avoid_steep_slopes"):
        req["avoid_steep_slopes"] = True
    if mobility_aid == "wheelchair":
        req["wheelchair_accessible"] = True
        req["step_free"] = True
        req["avoid_steep_slopes"] = True
    elif mobility_aid == "walking_aid":
        req["avoid_steep_slopes"] = True
    if c.get("cannot_use_stairs"):
        req["step_free"] = True
    if c.get("cannot_traverse_steep_slopes"):
        req["avoid_steep_slopes"] = True
    if c.get("max_slope_percent") is not None:
        req["avoid_steep_slopes"] = True
        req["max_slope_percent"] = float(c["max_slope_percent"])
    if c.get("min_pathway_width_cm") is not None:
        req["min_width_cm"] = float(c["min_pathway_width_cm"])
    if c.get("limited_walking_capacity"):
        req["limited_walking"] = True
    if c.get("visual_impairment"):
        req["prefer_tactile"] = True
    for key, val in (explicit or {}).items():
        if isinstance(val, bool):
            req[key] = req.get(key, False) or val   # explicit request can only add constraints
        elif val is not None:
            req[key] = val
    return req
