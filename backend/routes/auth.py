from fastapi import APIRouter, HTTPException, Request
from sqlalchemy import or_, select
from sqlalchemy.exc import IntegrityError

from models.account import MedicalProfile, User
from schemas.account import Login, Register
from services.auth_service import CurrentSession, CurrentUser, Db, hasher, issue_token, password_matches, rate_limit, signing_key

router = APIRouter(prefix="/auth", tags=["auth"])


def identity(user):
    return {field: getattr(user, field) for field in (
        "id", "full_name", "email", "phone", "date_of_birth", "gender",
        "city", "preferred_language", "onboarding_completed", "onboarding_step",
    )}


@router.post("/register", status_code=201)
def register(payload: Register, request: Request, db: Db):
    signing_key()
    rate_limit("register:" + (request.client.host if request.client else "local"))
    fields = payload.model_dump(mode="json", exclude={"password"})
    fields["email"] = fields["email"].lower()
    user = User(**fields, password_hash=hasher.hash(payload.password))
    db.add(user)
    try:
        db.flush()
        db.add(MedicalProfile(user_id=user.id))
        token = issue_token(db, user)
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(409, "Email or mobile already registered") from None
    return {"access_token": token, "user": identity(user)}


@router.post("/login")
def login(payload: Login, request: Request, db: Db):
    signing_key()
    rate_limit("login:" + (request.client.host if request.client else "local"))
    user = db.scalar(select(User).where(or_(
        User.email == payload.identifier.lower(), User.phone == payload.identifier
    )))
    if not password_matches(payload.password, user):
        raise HTTPException(401, "Invalid credentials")
    token = issue_token(db, user)
    db.commit()
    return {"access_token": token, "user": identity(user)}


@router.get("/me")
def me(user: CurrentUser):
    return identity(user)


@router.post("/logout")
def logout(db: Db, session: CurrentSession):
    db.delete(session)
    db.commit()
    return {"ok": True}

