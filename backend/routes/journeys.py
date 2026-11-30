import hashlib
import logging
import secrets
from datetime import UTC, timedelta
from typing import Literal

from fastapi import APIRouter, HTTPException, Response
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field
from sqlalchemy import delete, select

from config import BACKEND_ROOT, JOURNEY_SHARE_EXPIRY_MINUTES
from models.account import MedicalProfile, User, utc_now
from models.emergency_contact import EmergencyContact
from models.journey import Journey, JourneySharingDetails, LocationUpdate, SafetyCheckIn
from schemas.emergency import Location
from services.auth_service import CurrentUser, Db

router = APIRouter(prefix="/journeys", tags=["journeys"])
PRIVATE = {"Cache-Control": "no-store", "Referrer-Policy": "no-referrer"}


class _PrivateTrackingLogs(logging.Filter):
    def filter(self, record):
        args = record.args
        return not (isinstance(args, tuple) and len(args) > 2 and
                    str(args[2]).startswith(("/api/journeys/track/", "/api/journeys/share/")))


logging.getLogger("uvicorn.access").addFilter(_PrivateTrackingLogs())


class Start(BaseModel):
    destination: Location
    sharing_consent: Literal[True]
    contact_ids: list[int] = Field(min_length=1, max_length=20)
    destination_name: str = Field(max_length=200)
    origin_name: str = Field(default="", max_length=200)
    route_geometry: list[Location] = Field(default_factory=list, max_length=5000)
    remaining_m: float | None = Field(default=None, ge=0)
    eta_minutes: int | None = Field(default=None, ge=0)
    medical_on_sos: bool = False


class Contacts(BaseModel):
    contact_ids: list[int] = Field(min_length=1, max_length=20)


class Progress(Location):
    remaining_m: float | None = Field(default=None, ge=0)
    eta_minutes: int | None = Field(default=None, ge=0)
    progress: int | None = Field(default=None, ge=0, le=100)
    barrier: bool = False


class Alert(BaseModel):
    kind: Literal["assistance", "late", "sos"]


def _digest(token):
    return hashlib.sha256(token.encode()).hexdigest()


def _active(db, id, owner, *, allow_inactive=False):
    if db.get_bind().dialect.name == "sqlite":
        db.connection().exec_driver_sql("BEGIN IMMEDIATE")
    row = db.scalar(select(Journey).where(Journey.id == id, Journey.user_id == owner).with_for_update())
    if (not row or row.share_expires_at is None or
            (not allow_inactive and (row.status != "active" or row.share_expires_at <= utc_now()))):
        raise HTTPException(404, "Journey unavailable")
    details = db.get(JourneySharingDetails, id)
    if details is None:
        raise HTTPException(404, "Journey unavailable")
    return row, details


def _view(db, row, details, *, public=False):
    fix = db.scalar(select(LocationUpdate).where(LocationUpdate.journey_id == row.id))
    data = details.data
    result = {key: data.get(key) for key in (
        "origin_name", "destination_name", "remaining_m", "eta_minutes",
        "progress", "barrier", "alert", "last_check_in", "route_geometry",
        "contact_ids", "started_at", "ended_at",
    )}
    result.update(
        destination={"latitude": row.destination_latitude, "longitude": row.destination_longitude},
        current_location=None if fix is None else {
            "latitude": fix.latitude, "longitude": fix.longitude, "accuracy_m": fix.accuracy_m,
        },
        updated_at=(fix.recorded_at if fix else row.updated_at).replace(tzinfo=UTC),
        status=row.status,
        share_expires_at=row.share_expires_at.replace(tzinfo=UTC),
    )
    if public:
        result.pop("contact_ids", None)
        traveller = db.get(User, row.user_id)
        result["phone"] = traveller.phone if traveller else None
        if data.get("alert") == "sos" and data.get("medical_on_sos"):
            profile = db.get(MedicalProfile, row.user_id)
            if profile:
                result["medical"] = {
                    field: profile.medical[field] for field in
                    ("blood_group", "conditions", "allergies", "medications")
                    if profile.consent.get(field) is True and profile.medical.get(field)
                }
    else:
        result.update(id=row.id, user_id=row.user_id, sharing_consent=row.sharing_consent)
    return result


@router.post("/start")
def start(payload: Start, user: CurrentUser, db: Db, response: Response):
    if db.get_bind().dialect.name == "sqlite":
        db.connection().exec_driver_sql("BEGIN IMMEDIATE")
    ids = set(payload.contact_ids)
    contacts = list(db.scalars(select(EmergencyContact).where(
        EmergencyContact.user_id == user.id, EmergencyContact.id.in_(ids),
    )))
    if len(contacts) != len(ids):
        raise HTTPException(422, "Choose your saved emergency contacts")
    now = utc_now()
    for previous in db.scalars(select(Journey).where(
        Journey.user_id == user.id, Journey.status == "active",
    ).with_for_update()):
        previous.status = "ended"
        previous.share_token_hash = None
        db.execute(delete(LocationUpdate).where(LocationUpdate.journey_id == previous.id))
    token = secrets.token_urlsafe(32)
    row = Journey(user_id=user.id, destination_latitude=payload.destination.latitude,
                  destination_longitude=payload.destination.longitude, status="active",
                  updated_at=now, share_token_hash=_digest(token), sharing_consent=True,
                  share_expires_at=now + timedelta(minutes=JOURNEY_SHARE_EXPIRY_MINUTES))
    db.add(row)
    db.flush()
    details = JourneySharingDetails(journey_id=row.id, data={
        "contact_ids": sorted(ids), "origin_name": payload.origin_name,
        "destination_name": payload.destination_name, "medical_on_sos": payload.medical_on_sos,
        "started_at": now.replace(tzinfo=UTC).isoformat(),
        "route_geometry": [point.model_dump(exclude_none=True) for point in payload.route_geometry],
        "remaining_m": payload.remaining_m,
        "eta_minutes": payload.eta_minutes,
        "progress": 0 if payload.route_geometry else None,
    })
    db.add(details)
    db.commit()
    response.headers.update(PRIVATE)
    return {**_view(db, row, details), "share_token": token}


@router.get("/active")
def active(user: CurrentUser, db: Db, response: Response):
    response.headers.update(PRIVATE)
    row = db.scalar(select(Journey).where(
        Journey.user_id == user.id, Journey.status == "active",
        Journey.share_expires_at > utc_now(),
    ).order_by(Journey.id.desc()).limit(1))
    details = db.get(JourneySharingDetails, row.id) if row else None
    return {"journey": _view(db, row, details) if details else None}


@router.get("/history")
def history(user: CurrentUser, db: Db, response: Response):
    response.headers.update(PRIVATE)
    rows = db.scalars(select(Journey).where(
        Journey.user_id == user.id,
    ).order_by(Journey.id.desc()).limit(10)).all()
    items = []
    for row in rows:
        details = db.get(JourneySharingDetails, row.id)
        if details is None:
            continue
        data = details.data
        items.append({
            "id": row.id,
            "destination_name": data.get("destination_name") or "Destination",
            "status": row.status,
            "started_at": data.get("started_at") or row.updated_at.replace(tzinfo=UTC).isoformat(),
            "ended_at": data.get("ended_at"),
        })
    return {"journeys": items}


@router.put("/{id}/contacts")
def update_contacts(id: int, payload: Contacts, user: CurrentUser, db: Db, response: Response):
    row, details = _active(db, id, user.id)
    ids = set(payload.contact_ids)
    contacts = list(db.scalars(select(EmergencyContact).where(
        EmergencyContact.user_id == user.id, EmergencyContact.id.in_(ids),
    )))
    if len(contacts) != len(ids):
        raise HTTPException(422, "Choose your saved emergency contacts")
    details.data = {**details.data, "contact_ids": sorted(ids)}
    db.commit()
    response.headers.update(PRIVATE)
    return _view(db, row, details)


@router.post("/{id}/link")
def refresh_link(id: int, user: CurrentUser, db: Db, response: Response):
    row, details = _active(db, id, user.id)
    token = secrets.token_urlsafe(32)
    row.share_token_hash = _digest(token)
    db.commit()
    response.headers.update(PRIVATE)
    return {**_view(db, row, details), "share_token": token}


@router.post("/{id}/location")
def update_location(id: int, location: Progress, user: CurrentUser, db: Db):
    row, details = _active(db, id, user.id)
    now = utc_now()
    db.execute(delete(LocationUpdate).where(LocationUpdate.journey_id == id))
    db.add(LocationUpdate(journey_id=id, latitude=location.latitude, longitude=location.longitude,
                          accuracy_m=location.accuracy_m, recorded_at=now))
    details.data = {**details.data, **location.model_dump(
        exclude_unset=True, exclude={"latitude", "longitude", "accuracy_m"},
    )}
    row.updated_at = now
    db.commit()
    return _view(db, row, details)


def _record_check_in(db: Db, user: CurrentUser, row: Journey, details: JourneySharingDetails):
    checked_at = utc_now()
    details.data = {
        **details.data,
        "last_check_in": checked_at.replace(tzinfo=UTC).isoformat(),
        "alert": None,
    }
    db.add(
        SafetyCheckIn(
            user_id=user.id,
            journey_id=row.id,
            checked_at=checked_at.replace(tzinfo=UTC),
        )
    )
    row.updated_at = checked_at
    db.commit()
    return {"recorded": True, "journey_id": row.id, "checked_at": checked_at.replace(tzinfo=UTC)}


@router.post("/check-in")
def standalone_check_in(user: CurrentUser, db: Db):
    now = utc_now()
    row = db.scalar(select(Journey).where(
        Journey.user_id == user.id,
        Journey.status == "active",
        Journey.share_expires_at > now,
    ).order_by(Journey.id.desc()).limit(1))
    details = db.get(JourneySharingDetails, row.id) if row is not None else None
    if row is not None and details is not None:
        return _record_check_in(db, user, row, details)
    db.add(
        SafetyCheckIn(
            user_id=user.id,
            journey_id=None,
            checked_at=now.replace(tzinfo=UTC),
        )
    )
    db.commit()
    return {"recorded": True, "journey_id": None, "checked_at": now.replace(tzinfo=UTC)}


@router.post("/{id}/check-in")
def check_in(id: int, user: CurrentUser, db: Db):
    row, details = _active(db, id, user.id)
    result = _record_check_in(db, user, row, details)
    return {**_view(db, row, details), **result}


@router.post("/{id}/alert")
def alert(id: int, payload: Alert, user: CurrentUser, db: Db):
    row, details = _active(db, id, user.id)
    details.data = {**details.data, "alert": payload.kind}
    db.commit()
    return _view(db, row, details)


@router.post("/{id}/end")
def end(id: int, user: CurrentUser, db: Db):
    row, details = _active(db, id, user.id, allow_inactive=True)
    row.status = "ended"
    row.share_token_hash = None
    details.data = {**details.data, "ended_at": utc_now().replace(tzinfo=UTC).isoformat()}
    db.execute(delete(LocationUpdate).where(LocationUpdate.journey_id == id))
    db.commit()
    return _view(db, row, details)


def _shared(db, token):
    row = db.scalar(select(Journey).where(
        Journey.share_token_hash == _digest(token), Journey.status == "active",
        Journey.share_expires_at > utc_now(),
    ))
    if not row:
        raise HTTPException(404, "Tracking link expired or revoked", headers=PRIVATE)
    details = db.get(JourneySharingDetails, row.id)
    if not details:
        raise HTTPException(404, "Tracking link unavailable", headers=PRIVATE)
    return row, details


@router.get("/share/{token}")
def share(token: str, db: Db, response: Response):
    row, details = _shared(db, token)
    response.headers.update(PRIVATE)
    return _view(db, row, details, public=True)


@router.get("/track/{token}", include_in_schema=False)
def track(token: str, db: Db):
    _shared(db, token)
    return HTMLResponse(
        (BACKEND_ROOT / "templates" / "journey_tracking.html").read_text(encoding="utf-8"),
        headers={
            **PRIVATE,
            "Content-Security-Policy": (
                "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
                "connect-src 'self'; frame-src https://www.openstreetmap.org; "
                "frame-ancestors 'none'; base-uri 'none'"
            ),
        },
    )
