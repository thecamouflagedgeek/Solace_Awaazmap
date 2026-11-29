"""Edge classification, hard constraints and accessibility-adjusted cost.

Rule: unknown stays unknown. Missing data is never treated as accessible; it adds an
uncertainty penalty instead (and is reported back as unknown_segments).
"""
import math
import re
from typing import Any, Optional

import config

TRUE_VALUES = {"true", "yes", "1", "y", "t"}
FALSE_VALUES = {"false", "no", "0", "n", "f"}
POOR_SURFACES = {"unpaved", "dirt", "sand", "gravel", "grass", "mud", "uneven", "poor", "cobblestone", "sett",
                 "broken", "ground", "earth", "pebblestone", "fine_gravel", "unhewn_cobblestone", "rock"}
SOFT_SURFACES = {"sand", "mud", "grass", "snow", "ice", "woodchips", "rock"}     # a wheelchair cannot use these
ROUGH_SMOOTHNESS = {"bad", "very_bad", "horrible", "very_horrible", "impassable"}
BLOCKING_SMOOTHNESS = {"horrible", "very_horrible", "impassable"}               # not usable on wheels
STEEP_NOTICE_PERCENT = 6.0     # reported as "steep" in route summaries


def parse_bool(value: Any) -> Optional[bool]:
    if isinstance(value, bool):
        return value
    if value is None:
        return None
    s = str(value).strip().lower()
    if s in TRUE_VALUES:
        return True
    if s in FALSE_VALUES:
        return False
    return None  # "", "unknown", "nan", anything else


def parse_float(value: Any) -> Optional[float]:
    if value is None:
        return None
    try:
        f = float(str(value).strip())
        return None if math.isnan(f) else f
    except ValueError:
        return None


def parse_incline_percent(value: Any) -> Optional[float]:
    """OSM incline: '5%', '-8 %', '4°', '5'. 'up'/'down' have no magnitude -> None."""
    if value is None:
        return None
    s = str(value).strip().lower().replace(" ", "")
    m = re.fullmatch(r"(-?\d+(?:\.\d+)?)(%|°|deg)?", s)
    if not m:
        return None
    num = float(m.group(1))
    if m.group(2) in ("°", "deg"):
        return abs(math.tan(math.radians(num)) * 100)
    return abs(num)


def parse_width_cm(value: Any) -> Optional[float]:
    """OSM width is metres; survey width is already centimetres (passed as survey_width_cm)."""
    f = parse_float(str(value).replace("m", "").strip()) if value is not None else None
    return None if f is None else f * 100


def _first(value: Any) -> Any:
    """osmnx may give lists for merged attributes."""
    if isinstance(value, (list, tuple)):
        return value[0] if value else None
    if isinstance(value, str) and value.startswith("[") and value.endswith("]"):
        inner = value.strip("[]").replace("'", "").split(",")
        return inner[0].strip() if inner and inner[0].strip() else None
    return value


def _is_steps(highway: Any) -> bool:
    return "steps" in str(highway).lower()


def classify_edge(data: dict) -> dict:
    """Normalise raw OSM + survey attributes of one graph edge."""
    survey_stairs = parse_bool(data.get("survey_stairs_present"))
    lift_status = (str(data.get("survey_lift_status") or "")).strip().lower() or None
    ramp_survey_early = parse_bool(data.get("survey_ramp_available"))
    on_steps = _is_steps(data.get("highway"))
    # A surveyed working lift or ramp on a mapped staircase means a step-free bypass exists there.
    # A survey saying "no stairs" corrects OSM. Otherwise highway=steps (or survey=True) means stairs.
    if survey_stairs is False:
        stairs = False
    elif on_steps and (lift_status == "working" or ramp_survey_early is True
                       or parse_bool(data.get("ramp:wheelchair")) is True):
        stairs = False   # a lift, or a (surveyed / OSM-tagged) wheelchair ramp beside the steps
    else:
        stairs = on_steps or survey_stairs is True

    ramp_survey = parse_bool(data.get("survey_ramp_available"))
    ramp = ramp_survey if ramp_survey is not None else (
        True if parse_bool(data.get("ramp")) or parse_bool(data.get("ramp:wheelchair")) else None)

    slope, slope_source = parse_float(data.get("survey_ramp_slope_percent")), "survey"
    if slope is None:
        slope, slope_source = parse_incline_percent(_first(data.get("incline"))), "osm"
    if slope is None:
        # estimated from 30 m elevation data over ~150 m; never as reliable as a tag or a survey
        slope, slope_source = parse_float(data.get("grade")), "dem"
    if slope is None:
        slope_source = None
    smoothness = (str(_first(data.get("smoothness")) or "")).strip().lower() or None

    width = parse_float(data.get("survey_width_cm"))
    if width is None:
        width = parse_width_cm(_first(data.get("width")))

    surface = (str(data.get("survey_surface_condition") or _first(data.get("surface")) or "")).strip().lower() or None
    wheelchair = (str(_first(data.get("wheelchair")) or "")).strip().lower() or None
    kerb = (str(_first(data.get("kerb")) or "")).strip().lower() or None

    return {
        "stairs": stairs,
        "ramp": ramp,
        "slope_pct": slope,
        "slope_source": slope_source,
        "smoothness": smoothness,
        "width_cm": width,
        "surface": surface,
        "wheelchair": wheelchair,
        "kerb": kerb,
        "tactile": parse_bool(data.get("survey_tactile_paving")) if data.get("survey_tactile_paving") is not None
        else parse_bool(_first(data.get("tactile_paving"))),
        "encroachment": parse_bool(data.get("survey_encroachment")),
        "open_drain": parse_bool(data.get("survey_open_drain")),
        "waterlogging": parse_bool(data.get("survey_waterlogging")),
        "lift_status": lift_status,
        "lift": lift_status == "working",
        "verified": bool(data.get("survey_source")) and str(data.get("survey_source")).strip().lower() != "demo_sample",
        "length": parse_float(data.get("length")) or 0.0,
    }


def default_requirements() -> dict:
    return {"step_free": False, "wheelchair_accessible": False, "avoid_steep_slopes": False,
            "max_slope_percent": config.DEFAULT_MAX_SLOPE_PERCENT,
            "min_width_cm": config.MIN_WHEELCHAIR_WIDTH_CM,
            "prefer_tactile": False, "limited_walking": False}


def is_allowed(c: dict, req: dict) -> bool:
    """Hard constraints, applied BEFORE optimisation. Excluded edges are not merely penalised."""
    step_free = req.get("step_free") or req.get("wheelchair_accessible")
    if step_free and c["stairs"]:
        return False
    if req.get("wheelchair_accessible"):
        if c["wheelchair"] == "no":
            return False
        if c["width_cm"] is not None and c["width_cm"] < req.get("min_width_cm", config.MIN_WHEELCHAIR_WIDTH_CM):
            return False
        if c["kerb"] in ("raised", "high"):
            return False
        if c["lift_status"] in ("out_of_order", "not_working", "broken"):
            return False
    if (req.get("avoid_steep_slopes") or req.get("wheelchair_accessible")) and c["slope_pct"] is not None:
        limit = req.get("max_slope_percent", config.DEFAULT_MAX_SLOPE_PERCENT)
        if c["slope_source"] == "dem":
            # an elevation-model estimate is noisy: only exclude clearly steep stretches
            limit = max(limit, config.DEM_HARD_MIN_PERCENT)
        if c["slope_pct"] > limit:
            return False
    if req.get("wheelchair_accessible"):
        if c["smoothness"] in BLOCKING_SMOOTHNESS or c["surface"] in SOFT_SURFACES:
            return False
    return True


def unknown_attributes(c: dict, req: dict) -> int:
    """Count requirement-relevant attributes we have no data for."""
    n = 0
    if req.get("wheelchair_accessible"):
        n += c["wheelchair"] is None
        n += c["width_cm"] is None
        n += c["slope_pct"] is None
    elif req.get("avoid_steep_slopes"):
        n += c["slope_pct"] is None
    return n


def is_unknown_segment(c: dict, req: dict) -> bool:
    return unknown_attributes(c, req) > 0 and not c["verified"]


def edge_cost(c: dict, req: dict, weights: Optional[dict] = None) -> float:
    """C(e,u) = alpha*D + beta*B + gamma*E + delta*U"""
    w = weights or config.WEIGHTS
    d = c["length"]

    barrier = 0.0
    if c["encroachment"]:
        barrier += 0.3 * d
    if c["open_drain"]:
        barrier += 0.5 * d
    if c["waterlogging"]:
        barrier += 0.5 * d
    if c["surface"] in POOR_SURFACES:
        barrier += 0.3 * d
    if c["smoothness"] in ROUGH_SMOOTHNESS:
        barrier += 0.5 * d

    effort = 0.0
    if c["slope_pct"]:
        slope = c["slope_pct"]
        if c["slope_source"] == "dem":
            slope = max(0.0, slope - 3.0)       # ignore the noise floor of the elevation estimate
        # people who asked to avoid slopes get flatter routes even below the hard limit
        weight = 2.0 if (req.get("avoid_steep_slopes") or req.get("wheelchair_accessible")) else 1.0
        effort += weight * d * slope / 10.0
    if req.get("limited_walking"):
        effort += 0.2 * d

    uncertainty = 5.0 * unknown_attributes(c, req) * (d / 10.0 if d else 1.0) / 3.0 if not c["verified"] else 0.0

    bonus = 0.0
    if req.get("prefer_tactile") and c["tactile"]:
        bonus = -0.2 * d

    return max(0.01, w["alpha"] * d + w["beta"] * barrier + w["gamma"] * effort + w["delta"] * uncertainty + bonus)
