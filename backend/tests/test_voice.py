from fastapi.testclient import TestClient
from main import app

client = TestClient(app)


def test_health_and_openapi():
    assert client.get("/api/health").json() == {"status": "ok", "service": "awaazmap"}
    assert client.get("/docs").status_code == 200
    assert client.get("/openapi.json").status_code == 200


def test_voice_contract():
    assert client.post("/api/voice/interpret", json={}).status_code == 422
    assert client.post("/api/voice/interpret", json={
        "transcript": "Find a pharmacy", "language": "en-IN",
    }).status_code == 501
