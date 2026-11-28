from fastapi import APIRouter, HTTPException
from schemas.emergency import ContactRequest, ContactResponse

router = APIRouter(prefix="/contacts", tags=["contacts"])


@router.post("", response_model=ContactResponse)
def create_contact(request: ContactRequest):
    raise HTTPException(501, "Operation unavailable in Phase 1")


@router.get("/{user_id}", response_model=list[ContactResponse])
def list_contacts(user_id: int):
    raise HTTPException(501, "Operation unavailable in Phase 1")
