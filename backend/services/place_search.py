"""SQL-backed lookups over the city-wide reference tables, so a request touches only the rows near
the user instead of loading every place in Mumbai into memory."""
import math
from typing import Optional

from sqlalchemy import String, cast, func, or_
from sqlalchemy.orm import Session

from models.facility import Facility
from models.landmark import Landmark
from models.transport import TransportStop

RAIL_MODES = ("train", "metro", "monorail")


def bbox(lat: float, lon: float, radius_m: float) -> tuple:
    dlat = radius_m / 111_000
    dlon = radius_m / (111_000 * max(0.2, math.cos(math.radians(lat))))
    return lat - dlat, lat + dlat, lon - dlon, lon + dlon


def _within(model, lat, lon, radius_m):
    south, north, west, east = bbox(lat, lon, radius_m)
    return model.latitude.between(south, north) & model.longitude.between(west, east)


def landmark_dict(l: Landmark) -> dict:
    return {"landmark_id": l.landmark_id, "name": l.name, "aliases": l.aliases or [], "category": l.category,
            "latitude": l.latitude, "longitude": l.longitude, "accessibility_status": l.accessibility_status}


def facility_dict(f: Facility) -> dict:
    return {"id": f.id, "name": f.name or f.category.replace("_", " ").title(), "named": bool(f.name),
            "category": f.category, "latitude": f.latitude, "longitude": f.longitude,
            "accessibility_status": f.accessibility_status}


def stop_dict(s: TransportStop) -> dict:
    return {"stop_id": s.stop_id, "name": s.name, "latitude": s.latitude, "longitude": s.longitude,
            "accessibility_status": s.accessibility_status, "source": s.source,
            "mode": s.mode or "bus", "tags": s.tags or {}}


def landmarks_near(db: Session, lat: float, lon: float, radius_m: float = 1500, limit: int = 3000) -> list:
    rows = db.query(Landmark).filter(_within(Landmark, lat, lon, radius_m)).limit(limit).all()
    return [landmark_dict(r) for r in rows]


def landmarks_between(db: Session, a: tuple, b: tuple, margin_m: float = 800, limit: int = 6000) -> list:
    south = min(a[0], b[0]) - margin_m / 111_000
    north = max(a[0], b[0]) + margin_m / 111_000
    dlon = margin_m / (111_000 * max(0.2, math.cos(math.radians(a[0]))))
    west, east = min(a[1], b[1]) - dlon, max(a[1], b[1]) + dlon
    rows = db.query(Landmark).filter(Landmark.latitude.between(south, north),
                                     Landmark.longitude.between(west, east)).limit(limit).all()
    return [landmark_dict(r) for r in rows]


def _like(text: str) -> str:
    return "%" + text.lower().replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"


def search_candidates(db: Session, query: str, lat: float, lon: float, limit: int = 300) -> list:
    """Places whose name or alias contains the query, nearest to (lat, lon) first. Falls back to a
    wider nearby sample for fuzzy (misspelling) matching when nothing contains the text."""
    q = query.strip()
    if not q:
        return []
    like = _like(q)
    dist = (Landmark.latitude - lat) * (Landmark.latitude - lat) + (Landmark.longitude - lon) * (Landmark.longitude - lon)
    rows = (db.query(Landmark)
            .filter(or_(func.lower(Landmark.name).like(like, escape="\\"),
                        func.lower(cast(Landmark.aliases, String)).like(like, escape="\\")))
            .order_by(dist).limit(limit).all())
    if not rows:
        rows = db.query(Landmark).filter(_within(Landmark, lat, lon, 15_000)).order_by(dist).limit(3000).all()
    return [landmark_dict(r) for r in rows]


def facilities_near(db: Session, lat: float, lon: float, radius_m: float = 3000,
                    category: Optional[str] = None, limit: int = 4000) -> list:
    q = db.query(Facility).filter(_within(Facility, lat, lon, radius_m))
    if category:
        q = q.filter(Facility.category == category)
    return [facility_dict(f) for f in q.limit(limit).all()]


def stops_near(db: Session, lat: float, lon: float, radius_m: float = 2500,
               modes: Optional[tuple] = None, limit: int = 4000) -> list:
    q = db.query(TransportStop).filter(_within(TransportStop, lat, lon, radius_m))
    if modes:
        q = q.filter(TransportStop.mode.in_(modes))
    return [stop_dict(s) for s in q.limit(limit).all()]


def stop_by_id(db: Session, stop_id: str) -> Optional[dict]:
    row = db.query(TransportStop).filter(TransportStop.stop_id == stop_id).first()
    return stop_dict(row) if row else None
