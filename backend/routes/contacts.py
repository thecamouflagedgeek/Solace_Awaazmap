from fastapi import APIRouter, HTTPException
from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError

from models.emergency_contact import EmergencyContact
from routes.account_profiles import contact_data, contacts_for
from schemas.account import Contact
from services.auth_service import CurrentUser, Db

router = APIRouter(prefix="/contacts", tags=["contacts"])


@router.get("/me")
def list_contacts(user: CurrentUser, db: Db):
    return {"contacts": [contact_data(item) for item in contacts_for(db, user.id)]}


def owned_contact(contact_id, user_id, db):
    contact = db.scalar(select(EmergencyContact).where(
        EmergencyContact.id == contact_id, EmergencyContact.user_id == user_id))
    if contact is None:
        raise HTTPException(404, "Contact not found")
    return contact


def save_contact(contact, payload, user, db):
    try:
        if payload.is_primary:
            db.execute(update(EmergencyContact)
                       .where(EmergencyContact.user_id == user.id, EmergencyContact.is_primary.is_(True))
                       .values(is_primary=False))
        contact.name = payload.contact_name
        contact.phone = payload.phone_number
        contact.relationship = payload.relationship
        contact.is_primary = payload.is_primary
        db.add(contact)
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "This phone number is already registered or the primary contact changed") from None
    return contact_data(contact)


@router.post("", status_code=201)
def create_contact(payload: Contact, user: CurrentUser, db: Db):
    return save_contact(EmergencyContact(user_id=user.id), payload, user, db)


@router.put("/{contact_id}")
def edit_contact(contact_id: int, payload: Contact, user: CurrentUser, db: Db):
    return save_contact(owned_contact(contact_id, user.id, db), payload, user, db)


@router.delete("/{contact_id}")
def delete_contact(contact_id: int, user: CurrentUser, db: Db):
    db.delete(owned_contact(contact_id, user.id, db))
    db.commit()
    return {"ok": True}


@router.get("/{user_id}")
def legacy_list_contacts(user_id: int, user: CurrentUser, db: Db):
    if user_id != user.id:
        raise HTTPException(404, "User not found")
    return [contact_data(item) for item in contacts_for(db, user.id)]
