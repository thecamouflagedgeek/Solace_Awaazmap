"""Merge the physical infrastructure survey into the OSM graph.

Usage:
  python scripts/import_survey.py --make-demo   # write a clearly-labelled demo_sample CSV from real OSM ways
  python scripts/import_survey.py               # import data/raw/infrastructure_survey.csv
Survey values override OSM. Blank/unknown values stay unknown (never assumed accessible).
"""
import csv
import json
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import osmnx as ox
import config
from database import SessionLocal, init_db
from models.infrastructure import InfrastructureSegment
from services import gis_service as gis

COLUMNS = ["segment_id", "osm_way_id", "start_lat", "start_lon", "end_lat", "end_lon", "length_m",
           "footpath_available", "stairs_present", "ramp_available", "ramp_slope_percent", "pathway_width_cm",
           "surface_condition", "encroachment", "open_drain", "waterlogging", "lift_status", "tactile_paving",
           "nearest_landmark", "wheelchair_accessibility", "image_reference", "verified_at", "source"]
SURVEY_FIELDS = {"stairs_present": "survey_stairs_present", "ramp_available": "survey_ramp_available",
                 "ramp_slope_percent": "survey_ramp_slope_percent", "pathway_width_cm": "survey_width_cm",
                 "surface_condition": "survey_surface_condition", "encroachment": "survey_encroachment",
                 "open_drain": "survey_open_drain", "waterlogging": "survey_waterlogging",
                 "lift_status": "survey_lift_status", "tactile_paving": "survey_tactile_paving",
                 "wheelchair_accessibility": "survey_wheelchair", "source": "survey_source",
                 "verified_at": "survey_verified_at", "nearest_landmark": "survey_nearest_landmark"}


CONNECTOR_WAYS = ("434887958", "427282409")   # the only stairs joining the big step-free regions (survey_priorities.csv)


def make_demo(graph, seed: int = 42):
    """DUMMY survey rows on real OSM ways, for demos and testing only.
    Every row has source=demo_sample, a blank verified_at and is never counted as verified.
    Replace the CSV with the real field survey; unknown values stay blank."""
    import random
    import config as cfg
    rnd = random.Random(seed)
    ways = {}
    for u, v, k, d in graph.edges(keys=True, data=True):
        ways.setdefault(str(d.get("osmid")), []).append((u, v, d))

    def dist(w):
        u, v, d = ways[w][0]
        return gis.haversine_m(cfg.PILOT_LATITUDE, cfg.PILOT_LONGITUDE, graph.nodes[u]["y"], graph.nodes[u]["x"])

    is_steps = lambda w: "steps" in str(ways[w][0][2].get("highway"))
    steps = sorted((w for w in ways if is_steps(w) and w not in CONNECTOR_WAYS), key=dist)
    walk = sorted((w for w in ways if str(ways[w][0][2].get("highway")) in ("footway", "pedestrian", "path", "living_street")
                   and not is_steps(w)), key=dist)

    specs = []  # (way, attribute overrides)
    # The two connector staircases: dummy bypasses so the demo network is connected
    specs.append((CONNECTOR_WAYS[0], dict(stairs_present="True", lift_status="working", ramp_available="False",
                                          nearest_landmark="Bandra Station")))
    specs.append((CONNECTOR_WAYS[1], dict(stairs_present="True", ramp_available="True", ramp_slope_percent="6",
                                          pathway_width_cm="140", nearest_landmark="Bandra Station")))
    # Other staircases: some plain stairs, a couple with a broken lift (must stay blocked)
    for i, w in enumerate(steps[:8]):
        vals = dict(stairs_present="True", ramp_available="False")
        if i in (2, 5):
            vals["lift_status"] = "out_of_order"
        specs.append((w, vals))
    # Footways / pedestrian paths with varied conditions
    for w in walk[:22]:
        width = rnd.choice([60, 70, 85, 95, 110, 130, 150, 180, 200])
        vals = dict(stairs_present="False", pathway_width_cm=str(width),
                    surface_condition=rnd.choice(["good", "good", "uneven", "broken"]),
                    ramp_available=rnd.choice(["True", "False"]), tactile_paving=rnd.choice(["True", "False"]),
                    encroachment=rnd.choice(["False", "False", "True"]), open_drain=rnd.choice(["False", "False", "False", "True"]),
                    waterlogging=rnd.choice(["False", "False", "True"]))
        if vals["ramp_available"] == "True":
            vals["ramp_slope_percent"] = str(rnd.choice([3, 5, 6, 8, 10, 12, 14]))
        specs.append((w, vals))

    rows = []
    for i, (w, vals) in enumerate(specs, 1):
        if w not in ways:
            continue
        u, v, d = ways[w][0]
        row = {c: "" for c in COLUMNS}
        row.update(segment_id=f"DEMO_{i:03d}", osm_way_id=w, footpath_available="True",
                   start_lat=graph.nodes[u]["y"], start_lon=graph.nodes[u]["x"],
                   end_lat=graph.nodes[v]["y"], end_lon=graph.nodes[v]["x"], length_m=round(d.get("length", 0), 1),
                   source="demo_sample", **vals)
        rows.append(row)
    cfg.RAW_DIR.mkdir(parents=True, exist_ok=True)
    with open(cfg.SURVEY_CSV, "w", newline="") as f:
        w_ = csv.DictWriter(f, fieldnames=COLUMNS)
        w_.writeheader()
        w_.writerows(rows)
    print(f"Wrote {len(rows)} DUMMY demo_sample rows to {cfg.SURVEY_CSV}")


def _clean(v):
    v = (v or "").strip()
    return None if v.lower() in ("", "unknown", "nan", "none") else v


def import_survey(graph):
    init_db()
    db = SessionLocal()
    db.query(InfrastructureSegment).delete()
    way_edges = {}
    for u, v, k, d in graph.edges(keys=True, data=True):
        way_edges.setdefault(str(d.get("osmid")), []).append((u, v, k))
    applied = unmatched = 0
    with open(config.SURVEY_CSV, newline="") as f:
        for row in csv.DictReader(f):
            targets = way_edges.get(str(row.get("osm_way_id", "")).strip(), [])
            if not targets and row.get("start_lat") and row.get("end_lat"):
                mid_lat = (float(row["start_lat"]) + float(row["end_lat"])) / 2
                mid_lon = (float(row["start_lon"]) + float(row["end_lon"])) / 2
                n = gis.nearest_nodes(graph, mid_lat, mid_lon, k=1)
                if n:
                    targets = [(a, b, k) for a, b, k in graph.edges(n[0], keys=True)]
            if not targets:
                unmatched += 1
                print("UNMATCHED:", row.get("segment_id"))
                continue
            for u, v, k in targets:
                for src, dst in SURVEY_FIELDS.items():
                    val = _clean(row.get(src))
                    if val is not None:
                        graph[u][v][k][dst] = val
            applied += 1
            db.add(InfrastructureSegment(
                segment_id=row["segment_id"], osm_way_id=row.get("osm_way_id"),
                length_m=float(row["length_m"]) if _clean(row.get("length_m")) else None,
                geometry={"type": "LineString", "coordinates": [[float(row["start_lon"]), float(row["start_lat"])],
                                                                 [float(row["end_lon"]), float(row["end_lat"])]]} if _clean(row.get("start_lat")) and _clean(row.get("end_lat")) else None,
                stairs=(_clean(row.get("stairs_present")) or "unknown").lower(),
                ramp=(_clean(row.get("ramp_available")) or "unknown").lower(),
                ramp_slope_percent=float(row["ramp_slope_percent"]) if _clean(row.get("ramp_slope_percent")) else None,
                width_cm=float(row["pathway_width_cm"]) if _clean(row.get("pathway_width_cm")) else None,
                surface=_clean(row.get("surface_condition")),
                barriers={k: _clean(row.get(k)) for k in ("encroachment", "open_drain", "waterlogging", "lift_status", "tactile_paving")},
                nearest_landmark=_clean(row.get("nearest_landmark")),
                source=_clean(row.get("source")), verified_at=_clean(row.get("verified_at"))))
    db.commit()
    db.close()
    config.PROCESSED_DIR.mkdir(parents=True, exist_ok=True)
    ox.save_graphml(graph, config.ACCESSIBLE_GRAPH)
    print(f"Applied {applied} survey rows, {unmatched} unmatched. Saved {config.ACCESSIBLE_GRAPH}")


if __name__ == "__main__":
    g = ox.load_graphml(config.RAW_GRAPH)
    if "--make-demo" in sys.argv:
        make_demo(g)
    import_survey(g)
