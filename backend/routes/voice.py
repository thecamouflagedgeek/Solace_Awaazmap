import json
from typing import Literal

from fastapi import APIRouter, HTTPException, Request, Response
from pydantic import BaseModel, Field, field_validator

from integrations import sarvam
from schemas.voice import VoiceRequest, VoiceResponse
from services.auth_service import CurrentUser, rate_limit
from services.intent_service import interpret

router = APIRouter(prefix="/voice", tags=["voice"])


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
async def transcribe(request: Request, user: CurrentUser):
    if request.headers.get("x-voice-consent") != "true":
        raise HTTPException(403, "Cloud audio consent required")
    if request.headers.get("content-type") != "application/octet-stream":
        raise HTTPException(415, "Expected PCM audio")
    rate_limit(f"voice:{user.id}")
    pcm = bytearray()
    async for chunk in request.stream():
        if len(pcm) + len(chunk) > sarvam.MAX_PCM_BYTES:
            raise HTTPException(413, "Recording is too long")
        pcm.extend(chunk)
    result = await sarvam.transcribe(bytes(pcm))
    return Response(content=json.dumps(result), media_type="application/json",
                    headers={"Cache-Control": "no-store"})


@router.post("/synthesize")
async def synthesize(payload: SynthesisRequest, user: CurrentUser):
    rate_limit(f"voice:{user.id}")
    audio = await sarvam.synthesize(payload.text, payload.language)
    return Response(content=audio, media_type="audio/wav", headers={"Cache-Control": "no-store"})
