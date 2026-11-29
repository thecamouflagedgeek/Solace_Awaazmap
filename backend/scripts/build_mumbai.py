"""Build city-wide Mumbai data from an OpenStreetMap extract.

  python scripts/build_mumbai.py             # downloads the BBBike 'Bombay' extract if missing
  python scripts/build_mumbai.py --pbf FILE  # use another extract

Produces
  data/mumbai/tiles/*.jsonl.gz   walking network, one file per ~2 km tile (loaded on demand)
  database tables                named places, facilities (lifts, entrances, toilets, ...) and
                                 transport stops (train, metro, monorail, bus, ferry) with OSM
                                 accessibility tags. Missing tags stay unknown.
Map data (c) OpenStreetMap contributors, ODbL. Extract by BBBike.
"""
import gzip
import json
import math
import shutil
import sys
import time
import urllib.request
from collections import Counter, defaultdict
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import osmium

import config
from database import SessionLocal, init_db
from models.facility import Facility
from models.landmark import Landmark
from models.transport import TransportStop
from services.elevation import Elevation, download_tiles, segment_grades
from services.graph_store import tile_of, tile_path

PBF_URL = "https://download.bbbike.org/osm/bbbike/Bombay/Bombay.osm.pbf"
BBOX = (18.83, 72.74, 19.36, 73.16)   # south, west, north, east of the extract (for elevation tiles)

# Same walkable set as OSMnx's "walk" network.
EXCLUDED_HIGHWAY = {"abandoned", "bus_guideway", "construction", "cycleway", "motorway", "motorway_link",
                    "motor", "no", "planned", "platform", "proposed", "raceway", "razed"}
EDGE_TAGS = ("name", "surface", "smoothness", "width", "incline", "ramp", "ramp:wheelchair", "wheelchair",
             "lit", "tactile_paving", "kerb", "handrail", "conveying", "bridge", "tunnel", "layer",
             "covered", "indoor", "sidewalk", "level")
STOP_TAGS = ("wheelchair", "wheelchair:description", "tactile_paving", "bench", "shelter", "lit", "covered",
             "toilets:wheelchair", "elevator", "level", "operator", "network", "ref", "name:hi", "name:mr",
             "departures_board", "passenger_information_display", "speech_output", "tactile_map", "step_count")
ALIAS_KEYS = ("name:en", "name:hi", "name:mr", "alt_name", "old_name", "int_name", "official_name", "short_name")
LANDMARK_KEYS = ("amenity", "shop", "tourism", "leisure", "railway", "public_transport", "historic", "office",
                 "healthcare", "place", "building")
SKIP_AMENITY = {"bench", "waste_basket", "parking_space", "shelter", "bicycle_parking", "motorcycle_parking",
                "vending_machine", "post_box", "recycling", "waste_disposal", "drinking_water", "atm", "toilets"}
PLACE_KEEP = {"suburb", "neighbourhood", "quarter", "village", "town", "city", "hamlet", "locality", "island"}
# Which values of each key make a useful destination. Bus platforms, rail lines and unnamed building
# types are noise; stops are stored separately in the transport_stops table.
LANDMARK_OK = {
    "place": lambda v: v in PLACE_KEEP,
    "railway": lambda v: v in ("station", "halt"),
    "public_transport": lambda v: v == "station",
    "building": lambda v: v != "yes",
}


def haversine_m(lat1, lon1, lat2, lon2):
    p1, p2 = math.radians(lat1), math.radians(lat2)
    a = (math.sin((p2 - p1) / 2) ** 2
         + math.cos(p1) * math.cos(p2) * math.sin(math.radians(lon2 - lon1) / 2) ** 2)
    return 2 * 6371000.0 * math.asin(math.sqrt(a))


def wheelchair_status(tags, key="wheelchair"):
    value = tags.get(key, "")
    return {"yes": "yes", "designated": "yes", "limited": "limited", "no": "no"}.get(value, "unknown")


def stop_mode(t):
    rw, hw, am, pt = t.get("railway"), t.get("highway"), t.get("amenity"), t.get("public_transport")
    if rw in ("station", "halt"):
        if t.get("station") in ("subway", "light_rail") or t.get("subway") == "yes" or t.get("light_rail") == "yes":
            return "metro"
        if t.get("station") == "monorail" or t.get("monorail") == "yes":
            return "monorail"
        return "train"
    if rw == "tram_stop":
        return "tram"
    if am == "ferry_terminal":
        return "ferry"
    if hw == "bus_stop" or am == "bus_station":
        return "bus"
    if pt in ("station", "stop_position", "platform") and not rw:
        for key, mode in (("train", "train"), ("subway", "metro"), ("light_rail", "metro"),
                          ("monorail", "monorail"), ("bus", "bus"), ("ferry", "ferry")):
            if t.get(key) == "yes":
                return mode
    return None


def facility_category(t):
    if t.get("highway") == "elevator":
        return "lift"
    am = t.get("amenity", "")
    if am in ("hospital", "clinic", "doctors") or t.get("healthcare") in ("hospital", "clinic", "doctor"):
        return "hospital"
    if am == "pharmacy":
        return "pharmacy"
    if am == "toilets":
        return "toilets"
    if am in ("bench", "shelter"):
        return "resting_point"
    if t.get("railway") in ("subway_entrance", "train_station_entrance") or (
            t.get("entrance") and "wheelchair" in t):
        return "entrance"
    if t.get("tactile_paving") == "yes":
        return "tactile_paving"
    return None


def ensure_pbf(path: Path):
    if path.exists():
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    print(f"downloading {PBF_URL} ...")
    urllib.request.urlretrieve(PBF_URL, path)


class Collector:
    def __init__(self, raw_dir: Path, elevation: Elevation = None):
        self.raw_dir = raw_dir
        self.elevation = elevation if elevation is not None and elevation.available else None
        self.sloped = 0
        self.buf = defaultdict(list)
        self.buffered = 0
        self.edges = 0
        self.landmarks, self.facilities, self.stops = [], [], []

    def add_edge(self, line_tile, line):
        self.buf[line_tile].append(line)
        self.buffered += 1
        self.edges += 1
        if self.buffered > 150_000:
            self.flush()

    def flush(self):
        for (iy, ix), lines in self.buf.items():
            with open(self.raw_dir / f"{iy}_{ix}.jsonl", "a", encoding="utf-8") as f:
                f.write("\n".join(lines) + "\n")
        self.buf.clear()
        self.buffered = 0

    def way_edges(self, way, tags):
        highway = tags.get("highway")
        if (not highway or highway in EXCLUDED_HIGHWAY or tags.get("area") == "yes"
                or tags.get("foot") == "no" or tags.get("service") == "private"):
            return
        attrs = {"highway": highway}
        for key in EDGE_TAGS:
            if key in tags:
                attrs[key] = tags[key]
        pts = [(n.ref, n.location.lat, n.location.lon) for n in way.nodes if n.location.valid()]
        grades = None
        if self.elevation is not None and highway != "steps" and len(pts) >= 2:
            grades = segment_grades([(p[1], p[2]) for p in pts], self.elevation.at)
        for index, ((a, alat, alon), (b, blat, blon)) in enumerate(zip(pts, pts[1:])):
            if a == b:
                continue
            edge_attrs = attrs
            if grades is not None and grades[index] is not None:
                edge_attrs = {**attrs, "grade": grades[index]}   # estimated from elevation data, percent
                self.sloped += 1
            length = round(haversine_m(alat, alon, blat, blon), 1)
            tile = tile_of((alat + blat) / 2, (alon + blon) / 2)
            self.add_edge(tile, json.dumps(
                [a, b, round(alat, 6), round(alon, 6), round(blat, 6), round(blon, 6), length, way.id, edge_attrs],
                separators=(",", ":")))

    def poi(self, tags, lat, lon, osm_id):
        mode = stop_mode(tags)
        name = tags.get("name") or tags.get("name:en")
        aliases = [tags[k] for k in ALIAS_KEYS if k in tags and tags[k] != name]
        if mode and (name or tags.get("ref")):
            self.stops.append({
                "stop_id": osm_id, "name": name or f"Bus stop {tags.get('ref')}", "latitude": lat, "longitude": lon,
                "accessibility_status": wheelchair_status(tags), "source": "osm", "mode": mode,
                "tags": {k: tags[k] for k in STOP_TAGS if k in tags}})
        cat = facility_category(tags)
        if cat:
            status = wheelchair_status(tags, "toilets:wheelchair" if (cat == "toilets" and "toilets:wheelchair" in tags)
                                       else "wheelchair")
            self.facilities.append({"name": name, "category": cat, "latitude": lat, "longitude": lon,
                                    "accessibility_status": status, "source": "osm"})
        if name and tags.get("amenity") not in SKIP_AMENITY:
            kind = next((tags[k] if k != "place" else "area" for k in LANDMARK_KEYS
                         if k in tags and LANDMARK_OK.get(k, lambda v: True)(tags[k])), None)
            if kind:
                self.landmarks.append({"landmark_id": osm_id, "name": name, "aliases": aliases, "category": kind,
                                       "latitude": lat, "longitude": lon,
                                       "accessibility_status": wheelchair_status(tags), "source": "osm"})


def extract(pbf: Path, raw_dir: Path) -> Collector:
    elevation = Elevation()
    if not elevation.available:
        print("downloading SRTM elevation tiles (about 30 MB) ...")
        download_tiles(BBOX)
    c = Collector(raw_dir, Elevation())
    fp = osmium.FileProcessor(str(pbf), osmium.osm.NODE | osmium.osm.WAY).with_locations()
    seen = 0
    for obj in fp:
        seen += 1
        if not obj.tags:
            continue
        tags = {t.k: t.v for t in obj.tags}
        if isinstance(obj, osmium.osm.Way):
            c.way_edges(obj, tags)
            locs = [n.location for n in obj.nodes if n.location.valid()]
            if locs and any(k in tags for k in LANDMARK_KEYS + ("highway",)) and not (
                    tags.get("highway") and not tags.get("highway") == "bus_stop"):
                c.poi(tags, sum(p.lat for p in locs) / len(locs), sum(p.lon for p in locs) / len(locs), f"OSM_w{obj.id}")
        else:
            loc = obj.location
            if loc.valid():
                c.poi(tags, loc.lat, loc.lon, f"OSM_n{obj.id}")
    c.flush()
    print(f"parsed {seen:,} objects, {c.edges:,} walking segments, {c.sloped:,} with an estimated slope")
    return c


def dedupe(rows, key):
    seen, out = set(), []
    for r in rows:
        k = key(r)
        if k not in seen:
            seen.add(k)
            out.append(r)
    return out


def near_any_stop(stops):
    cells = defaultdict(list)
    for s in stops:
        cells[(round(s["latitude"] / 0.003), round(s["longitude"] / 0.003))].append(s)

    def check(lat, lon, radius=250):
        cy, cx = round(lat / 0.003), round(lon / 0.003)
        return any(haversine_m(lat, lon, s["latitude"], s["longitude"]) <= radius
                   for dy in (-1, 0, 1) for dx in (-1, 0, 1) for s in cells.get((cy + dy, cx + dx), ()))
    return check


def write_tiles(raw_dir: Path):
    config.TILE_DIR.mkdir(parents=True, exist_ok=True)
    for old in config.TILE_DIR.glob("*.jsonl.gz"):
        old.unlink()
    total = 0
    for raw in sorted(raw_dir.glob("*.jsonl")):
        iy, ix = (int(p) for p in raw.stem.split("_"))
        with open(raw, "rb") as src, gzip.open(tile_path(iy, ix), "wb", compresslevel=6) as dst:
            shutil.copyfileobj(src, dst)
        total += 1
    shutil.rmtree(raw_dir)
    size = sum(f.stat().st_size for f in config.TILE_DIR.glob("*.jsonl.gz"))
    print(f"wrote {total} tiles, {size / 1e6:.1f} MB")


def write_database(c: Collector):
    init_db()
    stops = dedupe(c.stops, lambda s: (s["mode"], s["name"].lower(), round(s["latitude"], 4), round(s["longitude"], 4)))
    near = near_any_stop(stops)
    facilities = [f for f in c.facilities if f["category"] != "tactile_paving" or near(f["latitude"], f["longitude"])]
    facilities = dedupe(facilities, lambda f: (f["category"], round(f["latitude"], 5), round(f["longitude"], 5)))
    landmarks = dedupe(c.landmarks, lambda r: (r["name"].lower(), r["category"], round(r["latitude"], 4), round(r["longitude"], 4)))
    db = SessionLocal()
    for model in (Landmark, Facility, TransportStop):
        db.query(model).filter(model.source == "osm").delete()
    db.commit()
    db.bulk_insert_mappings(Landmark, landmarks)
    db.bulk_insert_mappings(Facility, facilities)
    db.bulk_insert_mappings(TransportStop, stops)
    db.commit()
    db.close()
    print(f"database: {len(landmarks):,} places, {len(facilities):,} facilities, {len(stops):,} stops")
    print("stops by mode:", dict(Counter(s["mode"] for s in stops)))
    for mode in sorted({s["mode"] for s in stops}):
        group = [s for s in stops if s["mode"] == mode]
        print(f"  {mode:9} wheelchair tag: {dict(Counter(s['accessibility_status'] for s in group))}")
    print("facilities:", dict(Counter(f["category"] for f in facilities)))


def main():
    args = sys.argv[1:]
    pbf = Path(args[args.index("--pbf") + 1]) if "--pbf" in args else config.MUMBAI_PBF
    ensure_pbf(pbf)
    raw_dir = config.MUMBAI_DIR / "_raw"
    if raw_dir.exists():
        shutil.rmtree(raw_dir)
    raw_dir.mkdir(parents=True)
    start = time.time()
    collected = extract(pbf, raw_dir)
    write_tiles(raw_dir)
    write_database(collected)
    from scripts import build_transit
    build_transit.main(pbf)
    print(f"done in {time.time() - start:.0f} s")


if __name__ == "__main__":
    main()
