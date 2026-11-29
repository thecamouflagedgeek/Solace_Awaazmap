import io
import wave
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

from integrations import sarvam
from main import app
from services.auth_service import current_user

client = TestClient(app)


def test_health_and_openapi():
    assert client.get("/api/health").json() == {"status": "ok", "service": "awaazmap"}
    assert client.get("/docs").status_code == 200
    assert client.get("/openapi.json").status_code == 200


@pytest.mark.parametrize("command,intent,field,value", [
    ("Take me to the nearest hospital.", "find_facility", "facility_category", "hospital"),
    ("Wheelchair accessible route dikhao.", "navigate", "requirements", ["wheelchair_accessible"]),
    ("Station pe lift hai kya?", "find_transport", "accessibility_feature", "lift"),
    ("Show my Medical ID.", "medical_id", "destination", None),
    ("Repeat the last instruction.", "repeat_instruction", "destination", None),
    ("Mujhe emergency help chahiye.", "emergency_sos", "destination", None),
    ("मुझे नज़दीकी अस्पताल ले चलो।", "find_facility", "facility_category", "hospital"),
    ("माझे वैद्यकीय ओळखपत्र दाखवा", "medical_id", "destination", None),
    ("Station वर lift आहे का?", "find_transport", "accessibility_feature", "lift"),
    ("Take me to Pune Junction.", "navigate", "destination", "Pune Junction"),
    ("Mujhe Pune Junction le chalo.", "navigate", "destination", "Pune Junction"),
    ("मला शनिवार वाडा ला घेऊन चला.", "navigate", "destination", "शनिवार वाडा"),
    ("Don't call SOS", "unknown", "clarification", "command"),
    ("Find a hospital and a pharmacy", "unknown", "clarification", "facility"),
])
def test_voice_contract(command, intent, field, value):
    response = client.post("/api/voice/interpret", json={"transcript": command, "language": "hi-IN"})
    assert response.status_code == 200
    assert response.json()["intent"] == intent
    assert response.json()[field] == value


def test_cloud_consent_limits_and_contract(monkeypatch):
    observed = []

    async def post(endpoint, **payload):
        observed.append(endpoint)
        if endpoint == "speech-to-text":
            assert payload["data"] == {"model": "saaras:v4", "mode": "codemix", "language_code": "unknown"}
            with wave.open(io.BytesIO(payload["files"]["file"][1])) as audio:
                assert (audio.getframerate(), audio.getnchannels(), audio.getsampwidth()) == (16000, 1, 2)
            return {"transcript": "test", "language_code": "mr-IN"}
        assert payload["json"]["language_code"] == "mr-IN"
        assert payload["json"]["model"] == "bulbul:v3"
        import base64
        wav = b"RIFF" + b"\0" * 4 + b"WAVE" + b"\0" * 32
        return {"audios": [base64.b64encode(wav).decode()]}

    monkeypatch.setattr(sarvam, "_request", post)
    headers = {"Content-Type": "application/octet-stream", "X-Voice-Consent": "true"}
    assert client.post("/api/voice/transcribe", content=b"\0\0", headers=headers).status_code == 401
    app.dependency_overrides[current_user] = lambda: SimpleNamespace(id=990001)
    try:
        assert client.post("/api/voice/transcribe", content=b"\0\0").status_code == 403
        assert client.post("/api/voice/transcribe", content=b"x", headers=headers).status_code == 422
        assert client.post("/api/voice/transcribe", content=b"x" * (sarvam.MAX_PCM_BYTES + 1), headers=headers).status_code == 413
        assert client.post("/api/voice/synthesize", json={"text": "test", "language": "mr-IN", "consent": False}).status_code == 422
        assert not observed
        transcript = client.post("/api/voice/transcribe", content=b"\0\0", headers=headers)
        assert transcript.json() == {"transcript": "test", "language_code": "mr-IN"}
        assert transcript.headers["Cache-Control"] == "no-store"
        audio = client.post("/api/voice/synthesize", json={"text": "test", "language": "mr-IN", "consent": True})
        assert audio.status_code == 200
        assert audio.headers["Content-Type"] == "audio/wav"
        assert audio.content.startswith(b"RIFF")
        assert observed == ["speech-to-text", "text-to-speech"]
    finally:
        del app.dependency_overrides[current_user]


def test_long_speech_returns_one_wav_with_all_sections(monkeypatch):
    import asyncio

    parts = []

    async def clip(text, language):
        assert language == "hi-IN"
        assert len(text) <= 2500
        parts.append(text)
        with io.BytesIO() as output:
            with wave.open(output, "wb") as audio:
                audio.setparams((1, 2, sarvam.SAMPLE_RATE, 0, "NONE", "not compressed"))
                audio.writeframes(bytes([len(parts), 0]) * 10)
            return output.getvalue()

    monkeypatch.setattr(sarvam, "_synthesize_clip", clip)
    text = "Accessible route. " * 210 + "This is the end."
    result = asyncio.run(sarvam.synthesize(text, "hi-IN"))
    assert " ".join(parts) == text
    with wave.open(io.BytesIO(result), "rb") as audio:
        assert audio.readframes(audio.getnframes()) == bytes([1, 0]) * 10 + bytes([2, 0]) * 10
