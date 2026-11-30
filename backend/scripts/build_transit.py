"""Build the public transport network (train, metro, bus, ferry lines) from OpenStreetMap route relations.

  python scripts/build_transit.py        # also runs at the end of build_mumbai.py

Writes data/mumbai/transit.json.gz: stations (clustered stops with their accessibility summary),
lines (ordered station lists) and short walking links between nearby stations. There are no
timetables in OpenStreetMap, so rides are estimated from distance, never from schedules.
"""
import gzip
import json
import math
import re
import sys
from collections import defaultdict
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import osmium

import config
from database import SessionLocal, init_db
from models.facility import Facility
from models.transport import TransportStop

TRANSIT_FILE = config.MUMBAI_DIR / "transit.json.gz"
ROUTE_MODE = {"train": "train", "subway": "metro", "light_rail": "metro", "monorail": "monorail",
              "bus": "bus", "ferry": "ferry", "tram": "tram"}
CLUSTER_M = {"train": 700, "metro": 400, "monorail": 400, "bus": 250, "ferry": 400, "tram": 300}
WALK_LINK_M = 400
FEATURE_RADIUS_M = 150
FEATURE_CATEGORIES = {"lift": "lift", "entrance": "entrance", "toilets": "toilets", "tactile_paving": "tactile_paving",
                      "resting_point": "resting_point"}


def haversine_m(lat1, lon1, lat2, lon2):
    p1, p2 = math.radians(lat1), math.radians(lat2)
    a = (math.sin((p2 - p1) / 2) ** 2
         + math.cos(p1) * math.cos(p2) * math.sin(math.radians(lon2 - lon1) / 2) ** 2)
    return 2 * 6371000.0 * math.asin(math.sqrt(a))


def norm_name(name: str) -> str:
    """'Dahisar (East) [Line 2]' -> 'dahisar'; 'Andheri Railway Station' -> 'andheri'."""
    text = re.sub(r"\[.*?\]|\(.*?\)", " ", name.lower())
    text = re.sub(r"\b(railway|station|stn|junction|jn|terminus|metro|bus stop|bus stn|depot)\b", " ", text)
    return re.sub(r"[^\wऀ-ॿ ]+", " ", text).split() and " ".join(re.sub(r"[^\wऀ-ॿ ]+", " ", text).split())


def display_name(name: str) -> str:
    """'Marol Naka (Line 1)' -> 'Marol Naka'; 'Dahisar (East) [Line 2]' -> 'Dahisar (East)'."""
    cleaned = re.sub(r"\s*\[.*?\]", "", name)
    cleaned = re.sub(r"\s*\((?:[^)]*\b(?:line|metro|bound)\b[^)]*)\)", "", cleaned, flags=re.I)
    return cleaned.strip() or name.strip()


def line_key(mode: str, ref, name) -> str:
    """Directions and variants of the same service share a key: 'Western Line (fast): A => B' -> 'western line (fast)'."""
    if name and ":" in name:
        return name.split(":")[0].strip().lower()
    if ref:
        return f"{mode} {str(ref).lower()}"
    return (name or mode).strip().lower()


LONG_DISTANCE = re.compile(r"express|rajdhani|duronto|mail|vande bharat|sampark kranti|superfast|shatabdi|\bspecial\b", re.I)


def is_long_distance(mode: str, ref, name) -> bool:
    """Intercity trains cannot be boarded as local services; keep suburban lines and MEMU locals."""
    if mode != "train":
        return False
    return bool(re.fullmatch(r"\d{4,5}", str(ref or ""))) or bool(LONG_DISTANCE.search(name or ""))


def read_relations(pbf: Path) -> list:
    out = []
    for r in osmium.FileProcessor(str(pbf), osmium.osm.RELATION):
        tags = {t.k: t.v for t in r.tags}
        if tags.get("type") != "route" or tags.get("route") not in ROUTE_MODE:
            continue
        members = [(m.type, m.ref, m.role) for m in r.members if m.type in ("n", "w")]
        stops = [m for m in members if m[2].startswith("stop")] or [m for m in members if m[2].startswith("platform")]
        if len(stops) < 2 or is_long_distance(ROUTE_MODE[tags["route"]], tags.get("ref"), tags.get("name")):
            continue
        out.append({"id": r.id, "mode": ROUTE_MODE[tags["route"]], "ref": tags.get("ref"), "name": tags.get("name"),
                    "operator": tags.get("operator") or tags.get("network"), "from": tags.get("from"),
                    "to": tags.get("to"), "stops": [(m[0], m[1]) for m in stops]})
    return out


def read_member_places(pbf: Path, relations: list) -> dict:
    need_n = {ref for r in relations for t, ref in r["stops"] if t == "n"}
    need_w = {ref for r in relations for t, ref in r["stops"] if t == "w"}
    places = {}
    for o in osmium.FileProcessor(str(pbf), osmium.osm.NODE | osmium.osm.WAY).with_locations():
        if isinstance(o, osmium.osm.Node):
            if o.id in need_n and o.location.valid():
                tags = {t.k: t.v for t in o.tags}
                places[("n", o.id)] = (o.location.lat, o.location.lon, tags.get("name") or tags.get("name:en"), tags)
        elif o.id in need_w:
            locs = [n.location for n in o.nodes if n.location.valid()]
            if locs:
                tags = {t.k: t.v for t in o.tags}
                places[("w", o.id)] = (sum(p.lat for p in locs) / len(locs), sum(p.lon for p in locs) / len(locs),
                                       tags.get("name") or tags.get("name:en"), tags)
    return places


class Stations:
    """Greedy clustering of raw stops into stations: same mode and name, close together."""

    def __init__(self):
        self.items = []                    # {"id","name","mode","lat","lon","n"}
        self._index = defaultdict(list)    # (mode, norm) -> [station ids]

    def add(self, name: str, mode: str, lat: float, lon: float) -> int:
        key = (mode, norm_name(name) or name.lower())
        for sid in self._index[key]:
            s = self.items[sid]
            if haversine_m(lat, lon, s["lat"], s["lon"]) <= CLUSTER_M[mode]:
                s["lat"] = (s["lat"] * s["n"] + lat) / (s["n"] + 1)
                s["lon"] = (s["lon"] * s["n"] + lon) / (s["n"] + 1)
                s["n"] += 1
                return sid
        sid = len(self.items)
        self.items.append({"id": sid, "name": display_name(name), "mode": mode,
                           "lat": lat, "lon": lon, "n": 1})
        self._index[key].append(sid)
        return sid


def grid(rows, size=0.004):
    cells = defaultdict(list)
    for r in rows:
        cells[(round(r["lat"] / size), round(r["lon"] / size))].append(r)
    return cells


def nearby(cells, lat, lon, radius_m, size=0.004):
    cy, cx = round(lat / size), round(lon / size)
    out = []
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            for r in cells.get((cy + dy, cx + dx), ()):
                d = haversine_m(lat, lon, r["lat"], r["lon"])
                if d <= radius_m:
                    out.append((d, r))
    return sorted(out, key=lambda t: t[0])


def access_level(status: str, lift: bool, entrance: bool) -> str:
    if status == "no":
        return "not_accessible"
    if status == "yes" or lift or entrance:
        return "reported"
    if status == "limited":
        return "limited"
    return "unknown"


def build(pbf: Path, db_stops: list, db_facilities: list) -> dict:
    relations = read_relations(pbf)
    places = read_member_places(pbf, relations)
    stop_cells = grid(db_stops)
    st = Stations()
    member_access = defaultdict(set)
    lines, dropped = [], 0
    for rel in relations:
        seq = []
        for member in rel["stops"]:
            place = places.get(member)
            if not place:
                continue
            lat, lon, name, tags = place
            if not name:  # name it after the nearest known stop of the same mode
                near = [s for d, s in nearby(stop_cells, lat, lon, 150) if s["mode"] == rel["mode"]]
                name = near[0]["name"] if near else None
            if not name:
                dropped += 1
                continue
            sid = st.add(name, rel["mode"], lat, lon)
            wheelchair = tags.get("wheelchair")
            if wheelchair in ("yes", "no", "limited", "designated"):
                member_access[sid].add("yes" if wheelchair == "designated" else wheelchair)
            if not seq or seq[-1] != sid:
                seq.append(sid)
        if len(seq) >= 2:
            lines.append({"id": len(lines), "key": line_key(rel["mode"], rel["ref"], rel["name"]),
                          "mode": rel["mode"], "ref": rel["ref"], "name": rel["name"], "operator": rel["operator"],
                          "from": rel["from"], "to": rel["to"], "stations": seq})
    fac_cells = grid(db_facilities)
    stations = []
    for s in st.items:
        near_stops = [x for d, x in nearby(stop_cells, s["lat"], s["lon"], 300) if x["mode"] == s["mode"]]
        pick = next((x for x in near_stops if norm_name(x["name"]) == norm_name(s["name"])), near_stops[0] if near_stops else None)
        feats = {c: False for c in FEATURE_CATEGORIES}
        for d, f in nearby(fac_cells, s["lat"], s["lon"], FEATURE_RADIUS_M):
            if f["category"] in feats and not (f["category"] == "entrance" and f["accessibility_status"] not in ("yes", "designated")):
                feats[f["category"]] = True
        statuses = member_access[s["id"]]
        if pick and pick["accessibility_status"] in ("yes", "no", "limited"):
            statuses.add(pick["accessibility_status"])
        status = next(iter(statuses)) if len(statuses) == 1 else "limited" if statuses else "unknown"
        tags = (pick or {}).get("tags") or {}
        stations.append({"id": s["id"], "name": s["name"], "mode": s["mode"], "lat": round(s["lat"], 6),
                         "lon": round(s["lon"], 6), "stop_id": pick["stop_id"] if pick else None,
                         "status": status, "level": access_level(status, feats["lift"], feats["entrance"]),
                         "features": sorted(k for k, v in feats.items() if v)
                         + [k for k in ("bench", "shelter", "tactile_paving") if tags.get(k) == "yes" and k not in feats]})
    cells = grid(stations)
    for s in stations:
        s["walk"] = [[x["id"], round(d)] for d, x in nearby(cells, s["lat"], s["lon"], WALK_LINK_M)
                     if x["id"] != s["id"]][:8]
    return {"stations": stations, "lines": lines, "dropped_unnamed_stops": dropped}


def db_rows():
    init_db()
    db = SessionLocal()
    stops = [{"stop_id": s.stop_id, "name": s.name, "lat": s.latitude, "lon": s.longitude, "mode": s.mode or "bus",
              "accessibility_status": s.accessibility_status, "tags": s.tags or {}} for s in db.query(TransportStop)]
    facs = [{"category": f.category, "lat": f.latitude, "lon": f.longitude, "accessibility_status": f.accessibility_status}
            for f in db.query(Facility) if f.category in FEATURE_CATEGORIES]
    db.close()
    return stops, facs


def _public_rows(pbf: Path):
    from scripts.build_mumbai import Collector
    collector = Collector(config.MUMBAI_DIR)
    for obj in osmium.FileProcessor(str(pbf), osmium.osm.NODE | osmium.osm.WAY).with_locations():
        tags = {tag.k: tag.v for tag in obj.tags}
        if not tags.keys() & {"railway", "public_transport", "highway", "entrance", "amenity", "tactile_paving"}:
            continue
        if isinstance(obj, osmium.osm.Node):
            if obj.location.valid():
                collector.poi(tags, obj.location.lat, obj.location.lon, f"OSM_n{obj.id}")
        else:
            points = [node.location for node in obj.nodes if node.location.valid()]
            if points:
                collector.poi(tags, sum(p.lat for p in points) / len(points),
                              sum(p.lon for p in points) / len(points), f"OSM_w{obj.id}")
    stops = [dict(row, lat=row["latitude"], lon=row["longitude"]) for row in collector.stops]
    facilities = [dict(row, lat=row["latitude"], lon=row["longitude"])
                  for row in collector.facilities if row["category"] in FEATURE_CATEGORIES]
    return stops, facilities


def main(pbf: Path = None, *, bundle: bool = False):
    pbf = pbf or config.MUMBAI_PBF
    stops, facs = _public_rows(pbf) if bundle else db_rows()
    data = build(pbf, stops, facs)
    target = config.BASE_DIR / "data" / "seed" / "transit.json.gz" if bundle else TRANSIT_FILE
    target.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(target, "wt", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
    by_mode = defaultdict(int)
    for s in data["stations"]:
        by_mode[s["mode"]] += 1
    lines_by_mode = defaultdict(int)
    for ln in data["lines"]:
        lines_by_mode[ln["mode"]] += 1
    print(f"transit: {len(data['stations']):,} stations {dict(by_mode)}, {len(data['lines'])} lines {dict(lines_by_mode)}, "
          f"{target.stat().st_size / 1e3:.0f} KB, {data['dropped_unnamed_stops']} unnamed stops skipped")
    lv = defaultdict(int)
    for s in data["stations"]:
        if s["mode"] in ("train", "metro"):
            lv[(s["mode"], s["level"])] += 1
    print("rail/metro station access levels:", dict(lv))


if __name__ == "__main__":
    main(bundle="--bundle" in sys.argv)
