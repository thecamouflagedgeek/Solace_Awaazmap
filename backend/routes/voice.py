import asyncio
import hashlib
from typing import Literal

from fastapi import APIRouter, HTTPException, Request, Response
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field, field_validator

from integrations import groq, sarvam
from models.account import MedicalProfile
from schemas.voice import VoiceRequest, VoiceResponse
from services.auth_service import CurrentUser, Db, rate_limit
from services.intent_service import interpret

router = APIRouter(prefix="/voice", tags=["voice"])
_inflight: dict[tuple[int, bytes], asyncio.Task] = {}


def _has_voice_consent(db: Db, user_id: int) -> bool:
    """Return True when the account's stored consent includes voice_processing."""
    profile = db.get(MedicalProfile, user_id)
    if profile is None:
        return False
    consent = profile.consent or {}
    return bool(consent.get("voice_processing", False))


async def _transcribe(pcm: bytes, key: tuple[int, bytes]) -> dict:
    try:
        try:
            return await groq.transcribe(sarvam.pcm_wav(pcm))
        except HTTPException as primary:
            try:
                return await sarvam.transcribe(pcm)
            except HTTPException:
                if primary.status_code == 429:
                    raise HTTPException(429, "Cloud transcription temporarily busy") from None
                raise HTTPException(503, "Cloud transcription unavailable") from None
    finally:
        _inflight.pop(key, None)


class SynthesisRequest(BaseModel):
    text: str = Field(min_length=1, max_length=4500)
    language: Literal["en-IN", "hi-IN", "mr-IN"]
    consent: Literal[True]

    @field_validator("consent", mode="before")
    @classmethod
    def explicit_consent(cls, value):
        if value is not True:
            raise ValueError("Explicit cloud speech consent required")
        return value


@router.post("/interpret", response_model=VoiceResponse)
def interpret_voice(request: VoiceRequest):
    return interpret(request.transcript)


@router.post("/transcribe")
async def transcribe(request: Request, user: CurrentUser, db: Db):
    if request.headers.get("x-voice-consent") != "true":
        raise HTTPException(403, "Cloud audio consent required")
    if not _has_voice_consent(db, user.id):
        raise HTTPException(403, "Voice processing consent not recorded for this account")
    if request.headers.get("content-type") != "application/octet-stream":
        raise HTTPException(415, "Expected PCM audio")
    pcm = bytearray()
    async for chunk in request.stream():
        if len(pcm) + len(chunk) > sarvam.MAX_PCM_BYTES:
            raise HTTPException(413, "Recording is too long")
        pcm.extend(chunk)
    if not pcm or len(pcm) % 2:
        raise HTTPException(422, "Expected 16-bit mono PCM audio")
    if not any(pcm):
        return JSONResponse(
            {"transcript": "", "language_code": None},
            headers={"Cache-Control": "no-store"},
        )
    key = (user.id, hashlib.sha256(pcm).digest())
    task = _inflight.get(key)
    if task is None:
        rate_limit(f"voice:{user.id}")
        task = _inflight[key] = asyncio.create_task(_transcribe(bytes(pcm), key))
        # A disconnected client may leave the shared task without a waiter.
        task.add_done_callback(lambda completed: None if completed.cancelled() else completed.exception())
    result = await asyncio.shield(task)
    return JSONResponse(result, headers={"Cache-Control": "no-store"})


@router.post("/synthesize")
async def synthesize(payload: SynthesisRequest, user: CurrentUser, db: Db):
    if not _has_voice_consent(db, user.id):
        raise HTTPException(403, "Voice processing consent not recorded for this account")
    rate_limit(f"voice:{user.id}")
    audio = await sarvam.synthesize(payload.text, payload.language)
    return Response(content=audio, media_type="audio/wav", headers={"Cache-Control": "no-store"})
