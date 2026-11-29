"""Idempotent first-run setup, used by the Docker entrypoint (also safe to run locally).
Fills empty reference tables from data/seed/*.json (offline). Falls back to live OSM extraction only
when no seed exists. Requires a routing graph in data/processed (or downloads one)."""
import json
import os
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import config
from database import SessionLocal, init_db
from models.facility import Facility
from models.infrastructure import InfrastructureSegment
from models.landmark import Landmark
from models.transport import TransportStop

SEED_DIR = config.BASE_DIR / "data" / "seed"


def _load_seed(db, model, name, *, commit=True) -> bool:
    path = SEED_DIR / f"{name}.json"
    if not path.exists():
        return False
    db.add_all(model(**row) for row in json.loads(path.read_text(encoding="utf-8")))
    if commit:
        db.commit()
    return True



def seed_bundled_reference_data():
    """Load the offline reference data into empty tables without creating profiles."""
    with SessionLocal.begin() as db:
        if db.bind.dialect.name == "sqlite":
            db.connection().exec_driver_sql("BEGIN IMMEDIATE")
        for model, name in ((Landmark, "landmarks"), (Facility, "facilities"),
                            (TransportStop, "transport_stops"), (InfrastructureSegment, "infrastructure_segments")):
            if db.query(model).first() is None:
                _load_seed(db, model, name, commit=False)


def main():
    init_db()
    if not (config.ACCESSIBLE_GRAPH.exists() or config.RAW_GRAPH.exists()):
        print("bootstrap: no routing graph found, downloading OSM network (needs internet)...")
        from scripts import download_osm
        download_osm.main()

    db = SessionLocal()
    for model, name in ((Landmark, "landmarks"), (Facility, "facilities"),
                        (TransportStop, "transport_stops"), (InfrastructureSegment, "infrastructure_segments")):
        if db.query(model).count() == 0:
            if _load_seed(db, model, name):
                print(f"bootstrap: loaded {name} from seed")
            elif name in ("landmarks", "facilities") and (db.query(Landmark).count() == 0 or db.query(Facility).count() == 0):
                print("bootstrap: no seed, extracting POIs from OSM (needs internet)...")
                from scripts import extract_pois
                extract_pois.main()
                db = SessionLocal()
            elif name == "transport_stops":
                print("bootstrap: no seed, importing transport stops (needs internet)...")
                from scripts import import_gtfs
                import_gtfs.main()
                db = SessionLocal()
    db.close()

    if os.getenv("SEED_DEMO_USER", "1") == "1":
        from scripts import seed_database
        seed_database.main()


if __name__ == "__main__":
    main()
