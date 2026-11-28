from fastapi import APIRouter, HTTPException
from schemas.voice import VoiceRequest, VoiceResponse

router = APIRouter(prefix="/voice", tags=["voice"])


@router.post("/interpret", response_model=VoiceResponse)
def interpret(request: VoiceRequest):
    raise HTTPException(501, "Operation unavailable in Phase 1")
