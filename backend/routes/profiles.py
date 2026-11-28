from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from database import get_db
from models.medical_profile import MedicalProfile
from models.user import User
from schemas.profile import ProfileIn, ProfileOut

router = APIRouter(prefix="/api/profiles", tags=["profiles"])


def _apply(u: User, m: MedicalProfile, p: ProfileIn) -> None:
    u.name = p.name
    u.preferred_language = p.language
    m.mobility_aid = p.mobility_aid
    m.functional_constraints = p.requirements.model_dump() if p.requirements else {}
    med = p.medical
    m.medical_details = ({"conditions": med.conditions, "allergies": med.allergies, "medications": med.medications}
                         if med else {})
    m.consent_medical_sharing = bool(med and med.sharing_consent)
    m.consent_journey_tracking = p.journey_sharing_consent
    m.extras = {"disability_category": p.disability_category, "contacts": p.contacts}


def _out(u: User, m: MedicalProfile) -> dict:
    md, extras = m.medical_details or {}, m.extras or {}
    return {"id": u.id, "name": u.name, "language": u.preferred_language,
            "disability_category": extras.get("disability_category"), "mobility_aid": m.mobility_aid,
            "requirements": {"step_free": False, "wheelchair_accessible": False, "avoid_steep_slopes": False,
                             **(m.functional_constraints or {})},
            "medical": {"conditions": md.get("conditions"), "allergies": md.get("allergies"),
                        "medications": md.get("medications"), "sharing_consent": m.consent_medical_sharing},
            "contacts": extras.get("contacts"), "journey_sharing_consent": m.consent_journey_tracking}


def _get(db: Session, user_id: int):
    u = db.get(User, user_id)
    m = db.query(MedicalProfile).filter_by(user_id=user_id).first()
    if not u or not m:
        raise HTTPException(404, "Profile not found")
    return u, m


@router.post("", response_model=ProfileOut, status_code=201)
def create_profile(p: ProfileIn, db: Session = Depends(get_db)):
    u = User(name=p.name)
    db.add(u)
    db.flush()
    m = MedicalProfile(user_id=u.id)
    _apply(u, m, p)
    db.add(m)
    db.commit()
    return _out(u, m)


@router.get("/{user_id}", response_model=ProfileOut)
def get_profile(user_id: int, db: Session = Depends(get_db)):
    return _out(*_get(db, user_id))


@router.put("/{user_id}", response_model=ProfileOut)
def update_profile(user_id: int, p: ProfileIn, db: Session = Depends(get_db)):
    u, m = _get(db, user_id)
    _apply(u, m, p)
    db.commit()
    return _out(u, m)
