"""Dump the pilot reference tables to data/seed/*.json so a fresh container/clone starts offline.
Run after extract_pois.py / import_gtfs.py / import_survey.py. Users and profiles are never exported."""
import json
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import config
from database import SessionLocal, init_db
from models.facility import Facility
from models.infrastructure import InfrastructureSegment
from models.landmark import Landmark
from models.transport import TransportStop

TABLES = {"landmarks": Landmark, "facilities": Facility, "transport_stops": TransportStop,
          "infrastructure_segments": InfrastructureSegment}
SEED_DIR = config.BASE_DIR / "data" / "seed"


def near_pilot(row) -> bool:
    """The committed seed covers the Bandra pilot only; the city data is built by build_mumbai.py."""
    from services.gis_service import haversine_m
    if "latitude" not in row:
        return True
    return haversine_m(config.PILOT_LATITUDE, config.PILOT_LONGITUDE, row["latitude"], row["longitude"]) <= (
        config.PILOT_RADIUS_M + 800)


def main():
    init_db()
    SEED_DIR.mkdir(parents=True, exist_ok=True)
    db = SessionLocal()
    for name, model in TABLES.items():
        cols = [c.name for c in model.__table__.columns if c.name != "id"]
        rows = [row for row in ({c: getattr(r, c) for c in cols} for r in db.query(model).order_by(model.id))
                if near_pilot(row)]
        (SEED_DIR / f"{name}.json").write_text(json.dumps(rows, ensure_ascii=False, indent=0), encoding="utf-8")
        print(f"{name}: {len(rows)} rows")
    db.close()


if __name__ == "__main__":
    main()
