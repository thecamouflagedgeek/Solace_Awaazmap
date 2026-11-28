"""Extract landmarks and accessibility-relevant facilities from OSM into GeoJSON + SQLite."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import json
import osmnx as ox
import config
from database import SessionLocal, init_db
from models.landmark import Landmark
from models.facility import Facility

FACILITY_TAGS = {"amenity": ["hospital", "clinic", "doctors", "pharmacy", "toilets", "bench", "shelter"],
                 "healthcare": True, "entrance": True, "highway": ["elevator"]}
LANDMARK_TAGS = {"railway": ["station", "subway_entrance", "halt"], "amenity": True, "shop": True,
                 "public_transport": ["station"], "tourism": True,
                 "leisure": ["park"], "building": ["hospital", "school", "temple", "church", "mosque"]}


def _has(row, key) -> bool:
    return str(row.get(key, "nan")) not in ("nan", "None", "")


def _cat(row) -> str:
    if str(row.get("highway", "")) == "elevator":
        return "lift"
    if _has(row, "entrance") and not _has(row, "amenity"):
        return "entrance"
    a = str(row.get("amenity", "")); h = str(row.get("healthcare", ""))
    if a in ("hospital", "clinic", "doctors") or h not in ("nan", "None", ""):
        return "hospital"
    if a == "pharmacy":
        return "pharmacy"
    if a == "toilets":
        return "toilets"
    if a in ("bench", "shelter"):
        return "resting_point"
    return "other"


def _wheelchair(row) -> str:
    v = str(row.get("wheelchair", "")).lower()
    return v if v in ("yes", "limited", "no", "designated") else "unknown"


def _latlon(geom):
    p = geom if geom.geom_type == "Point" else geom.representative_point()
    return p.y, p.x


def main():
    init_db()
    c = (config.PILOT_LATITUDE, config.PILOT_LONGITUDE)
    fac = ox.features_from_point(c, FACILITY_TAGS, dist=config.PILOT_RADIUS_M + 300)
    lm = ox.features_from_point(c, LANDMARK_TAGS, dist=config.PILOT_RADIUS_M)
    db = SessionLocal()
    db.query(Facility).filter(Facility.source == "osm").delete()
    db.query(Landmark).filter(Landmark.source == "osm").delete()
    nf = nl = 0
    for idx, row in fac.iterrows():
        cat = _cat(row)
        if cat == "other":
            continue
        lat, lon = _latlon(row.geometry)
        db.add(Facility(name=row.get("name") if isinstance(row.get("name"), str) else None, category=cat,
                        latitude=lat, longitude=lon, accessibility_status=_wheelchair(row)))
        nf += 1
    for idx, row in lm.iterrows():
        name = row.get("name")
        if not isinstance(name, str) or not name.strip():
            continue  # unnamed features make poor spoken landmarks
        lat, lon = _latlon(row.geometry)
        osm_type, osm_id = idx
        cat = next((str(row[k]) for k in ("railway", "amenity", "shop", "tourism", "public_transport", "leisure")
                    if k in row and str(row[k]) not in ("nan", "None")), "other")
        aliases = [v for k in ("name:en", "name:hi", "name:mr", "alt_name") if isinstance((v := row.get(k)), str)]
        db.add(Landmark(landmark_id=f"OSM_{osm_type[0]}{osm_id}", name=name, aliases=aliases, category=cat,
                        latitude=lat, longitude=lon, accessibility_status=_wheelchair(row)))
        nl += 1
    db.commit()
    db.close()
    config.PROCESSED_DIR.mkdir(parents=True, exist_ok=True)
    print(f"Facilities: {nf}  Named landmarks: {nl}")


if __name__ == "__main__":
    main()
