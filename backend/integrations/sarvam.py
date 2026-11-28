import base64
import binascii
import io
import os
import wave

import httpx
from fastapi import HTTPException

STT_MODEL = "saaras:v4"
TTS_MODEL = "bulbul:v3"
SAMPLE_RATE = 16000
MAX_PCM_BYTES = SAMPLE_RATE * 2 * 25


async def _request(endpoint, **payload):
    key = os.getenv("SARVAM_API_KEY")
    if not key:
        raise HTTPException(503, "Cloud voice unavailable")
    try:
        async with httpx.AsyncClient(timeout=18) as client:
            response = await client.post(
                f"https://api.sarvam.ai/{endpoint}",
                headers={"api-subscription-key": key},
                **payload,
            )
            response.raise_for_status()
            data = response.json()
            if not isinstance(data, dict):
                raise ValueError("Unexpected provider response")
            return data
    except (httpx.HTTPError, ValueError):
        raise HTTPException(502, "Cloud voice request failed") from None


async def transcribe(pcm: bytes) -> dict:
    if not pcm or len(pcm) % 2:
        raise HTTPException(422, "Expected 16-bit mono PCM audio")
    if len(pcm) > MAX_PCM_BYTES:
        raise HTTPException(413, "Recording is too long")
    with io.BytesIO() as buffer:
        with wave.open(buffer, "wb") as audio:
            audio.setparams((1, 2, SAMPLE_RATE, 0, "NONE", "not compressed"))
            audio.writeframes(pcm)
        payload = await _request(
            "speech-to-text",
            files={"file": ("command.wav", buffer.getvalue(), "audio/wav")},
            data={"model": STT_MODEL, "mode": "codemix", "language_code": "unknown"},
        )
    transcript = payload.get("transcript")
    if not isinstance(transcript, str):
        raise HTTPException(502, "Invalid cloud voice response")
    language = payload.get("language_code")
    return {"transcript": transcript.strip(), "language_code": language if isinstance(language, str) else None}


async def synthesize(text: str, language: str) -> bytes:
    result = await _request("text-to-speech", json={
        "text": text, "language_code": language, "model": TTS_MODEL,
        "speaker": "shubh", "output_audio_codec": "wav", "speech_sample_rate": SAMPLE_RATE,
    })
    try:
        audio = base64.b64decode(result["audios"][0], validate=True)
        if len(audio) < 44 or audio[:4] != b"RIFF" or audio[8:12] != b"WAVE":
            raise ValueError
        return audio
    except (ValueError, TypeError, KeyError, IndexError, binascii.Error):
        raise HTTPException(502, "Invalid cloud audio response") from None
