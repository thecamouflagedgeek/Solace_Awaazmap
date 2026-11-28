"""Import transport stops near the pilot.
Source 1 (preferred): a real GTFS feed unpacked in data/raw/gtfs/ (needs stops.txt).
Source 2 (fallback): OSM railway stations / bus stops, accessibility 'unknown'. No timetable is invented.
"""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pandas as pd
import config
from database import SessionLocal, init_db
from models.transport import TransportStop
from services import gis_service as gis

GTFS_DIR = config.RAW_DIR / "gtfs"
WHEELCHAIR = {1: "yes", 2: "no"}   # 0 / blank -> unknown (never assumed accessible)


def from_gtfs():
    stops = pd.read_csv(GTFS_DIR / "stops.txt", dtype={"stop_id": str})
    rows = []
    for _, r in stops.iterrows():
        if gis.haversine_m(config.PILOT_LATITUDE, config.PILOT_LONGITUDE, r.stop_lat, r.stop_lon) > 2000:
            continue
        wb = r.get("wheelchair_boarding")
        status = WHEELCHAIR.get(int(wb), "unknown") if pd.notna(wb) else "unknown"
        rows.append(TransportStop(stop_id=str(r.stop_id), name=r.stop_name, latitude=float(r.stop_lat),
                                  longitude=float(r.stop_lon), accessibility_status=status, source="gtfs"))
    return rows


def from_osm():
    import osmnx as ox
    f = ox.features_from_point((config.PILOT_LATITUDE, config.PILOT_LONGITUDE),
                               {"railway": ["station", "halt"], "highway": ["bus_stop"],
                                "public_transport": ["station"]}, dist=2000)
    rows = []
    for idx, r in f.iterrows():
        name = r.get("name")
        if not isinstance(name, str):
            continue
        p = r.geometry if r.geometry.geom_type == "Point" else r.geometry.representative_point()
        w = str(r.get("wheelchair", "")).lower()
        rows.append(TransportStop(stop_id=f"OSM_{idx[0][0]}{idx[1]}", name=name, latitude=p.y, longitude=p.x,
                                  accessibility_status=w if w in ("yes", "limited", "no") else "unknown", source="osm"))
    return rows


def main():
    init_db()
    db = SessionLocal()
    db.query(TransportStop).delete()
    rows = from_gtfs() if (GTFS_DIR / "stops.txt").exists() else from_osm()
    db.add_all(rows)
    db.commit()
    print(f"Imported {len(rows)} transport stops (source: {rows[0].source if rows else 'none'})")


if __name__ == "__main__":
    main()
