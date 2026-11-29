"""Apply infrastructure survey rows (data/raw/infrastructure_survey.csv) onto a loaded graph.
Rows match edges by OSM way id. Blank or 'unknown' values are skipped, never assumed accessible."""
import csv

import config

SURVEY_FIELDS = {"stairs_present": "survey_stairs_present", "ramp_available": "survey_ramp_available",
                 "ramp_slope_percent": "survey_ramp_slope_percent", "pathway_width_cm": "survey_width_cm",
                 "surface_condition": "survey_surface_condition", "encroachment": "survey_encroachment",
                 "open_drain": "survey_open_drain", "waterlogging": "survey_waterlogging",
                 "lift_status": "survey_lift_status", "tactile_paving": "survey_tactile_paving",
                 "wheelchair_accessibility": "survey_wheelchair", "source": "survey_source",
                 "verified_at": "survey_verified_at", "nearest_landmark": "survey_nearest_landmark"}


def clean(value):
    value = (value or "").strip()
    return None if value.lower() in ("", "unknown", "nan", "none") else value


def load_rows() -> dict:
    rows = {}
    if config.SURVEY_CSV.exists():
        with open(config.SURVEY_CSV, newline="", encoding="utf-8") as f:
            for row in csv.DictReader(f):
                way = str(row.get("osm_way_id", "")).strip()
                if way:
                    rows.setdefault(way, []).append(row)
    return rows


def apply_survey(graph) -> int:
    rows = load_rows()
    if not rows:
        return 0
    applied = 0
    for _, _, data in graph.edges(data=True):
        for row in rows.get(str(data.get("osmid")), ()):
            for src, dst in SURVEY_FIELDS.items():
                value = clean(row.get(src))
                if value is not None:
                    data[dst] = value
            applied += 1
    return applied
