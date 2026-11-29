from fastapi import APIRouter, HTTPException
from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError

from models.account import ConsentAudit, MedicalProfile, utc_now
from models.emergency_contact import EmergencyContact
from routes.auth import identity
from schemas.account import Accessibility, Consent, Input, LanguagePreference, Medical, ProfileInput
from services.auth_service import CurrentUser, Db

router = APIRouter(tags=["medical identity"])


def profile(db, user):
    data = db.get(MedicalProfile, user.id)
    if data is None:
        raise HTTPException(404, "Profile unavailable")
    return data


def contact_data(contact):
    return {key: value for key, value in {
        "id": contact.id, "contact_name": contact.name, "relationship": contact.relationship,
        "phone_number": contact.phone, "is_primary": contact.is_primary,
    }.items()}


def contacts_for(db, user_id):
    return db.scalars(select(EmergencyContact).where(EmergencyContact.user_id == user_id)
                      .order_by(EmergencyContact.is_primary.desc(), EmergencyContact.id)).all()


@router.get("/profiles/me")
def read_personal(user: CurrentUser):
    return identity(user)


@router.put("/profiles/me")
def edit_personal(payload: ProfileInput, user: CurrentUser, db: Db):
    values = payload.model_dump(mode="json")
    values["email"] = values["email"].lower()
    for key, value in values.items():
        setattr(user, key, value)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "Email or mobile already registered") from None
    return identity(user)


@router.put("/profiles/me/language")
def edit_language(payload: LanguagePreference, user: CurrentUser, db: Db):
    user.preferred_language = payload.preferred_language
    db.commit()
    return identity(user)


@router.get("/profiles/me/medical")
def read_medical(user: CurrentUser, db: Db) -> Medical:
    return Medical.model_validate(profile(db, user).medical)


@router.put("/profiles/me/medical")
def edit_medical(payload: Medical, user: CurrentUser, db: Db) -> Medical:
    profile(db, user).medical = payload.model_dump(mode="json")
    db.commit()
    return payload


@router.get("/profiles/me/accessibility")
def read_accessibility(user: CurrentUser, db: Db) -> Accessibility:
    return Accessibility.model_validate(profile(db, user).accessibility)


@router.put("/profiles/me/accessibility")
def edit_accessibility(payload: Accessibility, user: CurrentUser, db: Db) -> Accessibility:
    profile(db, user).accessibility = payload.model_dump(mode="json")
    db.commit()
    return payload


@router.post("/profiles/me/onboarding/progress/{step}")
def onboarding_progress(step: int, user: CurrentUser, db: Db):
    if step not in (1, 2):
        raise HTTPException(422, "Invalid onboarding step")
    user.onboarding_step = max(user.onboarding_step, step)
    db.commit()
    return identity(user)


@router.post("/profiles/me/onboarding/complete")
def complete_onboarding(user: CurrentUser, db: Db):
    user.onboarding_completed = True
    db.commit()
    return identity(user)


@router.get("/consent/me")
def read_consent(user: CurrentUser, db: Db) -> Consent:
    return Consent.model_validate(profile(db, user).consent)


@router.put("/consent/me")
def edit_consent(payload: Consent, user: CurrentUser, db: Db) -> Consent:
    data = profile(db, user)
    current = Consent.model_validate(data.consent).model_dump()
    new = payload.model_dump()
    changes = [key for key in new if current[key] != new[key]]
    if not changes:
        return payload
    result = db.execute(update(MedicalProfile)
        .where(MedicalProfile.user_id == user.id, MedicalProfile.consent_version == data.consent_version)
        .values(consent=new, consent_version=data.consent_version + 1, consent_updated_at=utc_now()))
    if result.rowcount != 1:
        raise HTTPException(409, "Consent changed. Reload and try again")
    db.add_all(ConsentAudit(user_id=user.id, consent_type=key,
                           previous_value=current[key], new_value=new[key]) for key in changes)
    db.commit()
    return payload


@router.get("/medical-id/me")
def read_card(user: CurrentUser, db: Db):
    data = profile(db, user)
    return {"user": identity(user), "medical": Medical.model_validate(data.medical),
            "accessibility": Accessibility.model_validate(data.accessibility),
            "contacts": [contact_data(item) for item in contacts_for(db, user.id)],
            "consent": Consent.model_validate(data.consent), "self_reported": True}


@router.post("/medical-id/share-preview")
def share_preview(user: CurrentUser, db: Db):
    data = profile(db, user)
    consent = Consent.model_validate(data.consent)
    medical = Medical.model_validate(data.medical).model_dump()
    fields = {}
    for key in ("blood_group", "conditions", "medical_history", "medications", "allergies"):
        if getattr(consent, key) and medical[key]:
            fields[key] = medical[key]
    if consent.accessibility_requirements:
        requirements = Accessibility.model_validate(data.accessibility).functional_requirements
        if requirements:
            fields["accessibility_requirements"] = requirements
    if consent.emergency_contacts:
        contacts = [contact_data(item) for item in contacts_for(db, user.id)]
        if contacts:
            fields["emergency_contacts"] = [{k: v for k, v in item.items() if k != "id"} for item in contacts]
    if not fields:
        raise HTTPException(403, "No information is authorised for sharing")
    return {"self_reported": True, "full_name": user.full_name, "fields": fields}



class _VoiceConsentUpdate(Input):
    voice_processing: bool


@router.put("/consent/me/voice")
def edit_voice_consent(payload: _VoiceConsentUpdate, user: CurrentUser, db: Db):
    """Update voice_processing consent without touching other consent fields."""
    data = profile(db, user)
    current = data.consent or {}
    if bool(current.get("voice_processing")) == payload.voice_processing:
        return {"voice_processing": payload.voice_processing}
    new = {**current, "voice_processing": payload.voice_processing}
    result = db.execute(
        update(MedicalProfile)
        .where(MedicalProfile.user_id == user.id, MedicalProfile.consent_version == data.consent_version)
        .values(consent=new, consent_version=data.consent_version + 1, consent_updated_at=utc_now())
    )
    if result.rowcount != 1:
        raise HTTPException(409, "Consent changed. Reload and try again")
    db.add(ConsentAudit(user_id=user.id, consent_type="voice_processing",
                        previous_value=bool(current.get("voice_processing")),
                        new_value=payload.voice_processing))
    db.commit()
    return {"voice_processing": payload.voice_processing}
