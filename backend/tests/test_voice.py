import asyncio
import io
import wave
from types import SimpleNamespace

import httpx
import pytest
from fastapi import Request
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session

import migrations
from integrations import groq, sarvam
from main import app
from models.account import MedicalProfile
from services import auth_service
from services.auth_service import current_user

client = TestClient(app)

SECRET = "fictional-test-signing-key-for-awaazmap-only"


def _make_consented_session(tmp_path, monkeypatch):
    """Return (client, engine, user_id) with a profile that has voice_processing consent."""
    engine = create_engine(f"sqlite:///{(tmp_path / 'voice_test.db').as_posix()}")
    monkeypatch.setattr(migrations, "engine", engine)
    monkeypatch.setenv("JWT_SECRET", SECRET)
    monkeypatch.setattr(auth_service, "_attempts", {})

    def session():
        with Session(engine) as db:
            yield db

    app.dependency_overrides[auth_service.get_db] = session
    with engine.begin() as conn:
        from database import Base
        Base.metadata.create_all(conn)
    migrations.ensure_account_schema()

    # Register a test user with a consented profile.
    tc = TestClient(app)
    reg = tc.post("/api/auth/register", json={
        "full_name": "Voice Test", "email": "voicetest@example.com",
        "phone": "+919800009001", "password": "Test password 42 ",
        "date_of_birth": "1990-01-01", "city": "Mumbai", "preferred_language": "en",
    })
    assert reg.status_code == 201, reg.json()
    token = reg.json()["access_token"]
    user_id = reg.json()["user"]["id"]
    headers = {"Authorization": f"Bearer {token}"}
    # Set voice_processing consent on the backend profile.
    r = tc.put("/api/consent/me/voice", json={"voice_processing": True}, headers=headers)
    assert r.status_code == 200, r.json()
    return tc, engine, user_id, token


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


@pytest.mark.parametrize("command,intent,expected", [
    (
        "I am currently at Gurukul station, and I want to go to Bandra station using a wheelchair accessible route.",
        "navigate",
        {"origin": "Gurukul station", "destination": "Bandra station", "requirements": ["wheelchair_accessible"]},
    ),
    ("Share my journey with Mum until I reach Bandra station.", "share_journey", {"contact": "Mum"}),
    ("Pause navigation.", "pause_navigation", {}),
    ("Resume navigation.", "resume_navigation", {}),
    ("Are there stairs ahead?", "query_route_accessibility", {}),
    ("Who can see my location?", "get_sharing_status", {}),
    ("Send a safety check-in.", "send_check_in", {}),
    ("Tell Mum I am running late.", "report_delay", {"contact": "Mum"}),
    ("I've reached my destination.", "stop_journey_sharing", {}),
    ("Yes.", "start_navigation", {}),
    ("No.", "decline", {}),
])
def test_actionable_voice_commands(command, intent, expected):
    response = client.post(
        "/api/voice/interpret",
        json={"transcript": command, "language": "en-IN"},
    )
    assert response.status_code == 200
    body = response.json()
    assert body["intent"] == intent
    for key, value in expected.items():
        assert body[key] == value


def test_cloud_consent_limits_and_contract(monkeypatch, tmp_path):
    tc, engine, user_id, token = _make_consented_session(tmp_path, monkeypatch)
    monkeypatch.delenv("GROQ_API_KEY", raising=False)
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
    auth = {"Authorization": f"Bearer {token}"}
    # No auth header → 401.
    assert tc.post("/api/voice/transcribe", content=b"\0\x01", headers=headers).status_code == 401
    # Auth but no X-Voice-Consent header → 403.
    assert tc.post("/api/voice/transcribe", content=b"\0\x01", headers=auth).status_code == 403
    combined = {**headers, **auth}
    # Malformed PCM → 422.
    assert tc.post("/api/voice/transcribe", content=b"x", headers=combined).status_code == 422
    # Too long → 413.
    assert tc.post("/api/voice/transcribe", content=b"x" * (sarvam.MAX_PCM_BYTES + 1), headers=combined).status_code == 413
    # Synthesis consent field must be True.
    assert tc.post("/api/voice/synthesize", json={"text": "test", "language": "mr-IN", "consent": False}, headers=auth).status_code == 422
    # Silent recording → empty transcript, no provider call.
    silent = tc.post("/api/voice/transcribe", content=b"\0\0", headers=combined)
    assert silent.json() == {"transcript": "", "language_code": None}
    assert not observed
    # Valid recording → Sarvam fallback (no Groq key).
    transcript = tc.post("/api/voice/transcribe", content=b"\0\x01", headers=combined)
    assert transcript.json() == {"transcript": "test", "language_code": "mr-IN"}
    assert transcript.headers["Cache-Control"] == "no-store"
    # Synthesis.
    audio = tc.post("/api/voice/synthesize", json={"text": "test", "language": "mr-IN", "consent": True}, headers=auth)
    assert audio.status_code == 200
    assert audio.headers["Content-Type"] == "audio/wav"
    assert audio.content.startswith(b"RIFF")
    assert observed == ["speech-to-text", "text-to-speech"]
    del app.dependency_overrides[auth_service.get_db]
    engine.dispose()


def test_long_speech_returns_one_wav_with_all_sections(monkeypatch):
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


def test_whisper_auto_detection_and_rate_limit_fallback(monkeypatch):
    requests = []

    async def provider(request):
        requests.append(await request.aread())
        assert request.url.path == "/openai/v1/audio/transcriptions"
        assert request.headers["Authorization"] == "Bearer fake-key"
        if len(requests) == 1:
            return httpx.Response(200, json={"text": " मला lift पाहिजे ", "language": "Marathi"})
        return httpx.Response(429, headers={"Retry-After": "60"})

    real_client = httpx.AsyncClient
    monkeypatch.setattr(groq.httpx, "AsyncClient", lambda **kwargs:
                        real_client(transport=httpx.MockTransport(provider), **kwargs))
    monkeypatch.setenv("GROQ_API_KEY", "fake-key")
    monkeypatch.setattr(groq, "_stt_retry_at", 0)

    async def fallback(pcm):
        assert pcm == b"\0\x01"
        return {"transcript": "backup", "language_code": "hi-IN"}

    monkeypatch.setattr(sarvam, "transcribe", fallback)
    headers = {"Content-Type": "application/octet-stream", "X-Voice-Consent": "true"}
    # Patch consent check so this test focuses on provider-selection logic.
    import routes.voice as voice_route
    monkeypatch.setattr(voice_route, "_has_voice_consent", lambda db, user_id: True)
    app.dependency_overrides[current_user] = lambda: SimpleNamespace(id=990002)
    try:
        primary = client.post("/api/voice/transcribe", content=b"\0\x01", headers=headers)
        assert primary.json() == {"transcript": "मला lift पाहिजे", "language_code": "mr"}
        assert b"whisper-large-v3-turbo" in requests[0]
        assert b'verbose_json' in requests[0]
        assert b'name="language"' not in requests[0]
        assert b"RIFF" in requests[0]
        for _ in range(2):
            backup = client.post("/api/voice/transcribe", content=b"\0\x01", headers=headers)
            assert backup.json()["transcript"] == "backup"
        assert len(requests) == 2
    finally:
        del app.dependency_overrides[current_user]


def test_concurrent_requests_share_transcription_only_for_same_user(monkeypatch):
    calls = 0

    async def run():
        entered = asyncio.Event()
        release = asyncio.Event()

        async def primary(_wav):
            nonlocal calls
            calls += 1
            if calls == 2:
                entered.set()
            await release.wait()
            return {"transcript": "nearby hospital", "language_code": "en"}

        async def user(request: Request):
            return SimpleNamespace(id=int(request.headers["x-test-user"]))

        monkeypatch.setattr(groq, "transcribe", primary)
        import routes.voice as voice_route
        monkeypatch.setattr(voice_route, "_has_voice_consent", lambda db, user_id: True)
        app.dependency_overrides[current_user] = user
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app),
                                     base_url="http://test") as api:
            async def record(user_id):
                return await api.post("/api/voice/transcribe", content=b"\0\x01", headers={
                    "Content-Type": "application/octet-stream", "X-Voice-Consent": "true",
                    "X-Test-User": str(user_id),
                })

            pending = asyncio.gather(record(990003), record(990003), record(990004))
            try:
                await asyncio.wait_for(entered.wait(), timeout=2)
            finally:
                release.set()
            results = await pending
            assert all(result.status_code == 200 for result in results)
            assert calls == 2
            assert (await record(990003)).status_code == 200
            assert calls == 3

    try:
        asyncio.run(run())
    finally:
        app.dependency_overrides.pop(current_user, None)
