from fastapi.testclient import TestClient
from main import app

client = TestClient(app)


def test_sharing_requires_consent():
    payload = {"user_id": 1, "destination": {"latitude": 19.05, "longitude": 72.83}}
    for consent in (None, False):
        assert client.post("/api/journeys/start", json={
            **payload, "sharing_consent": consent,
        }).status_code == 422
    assert client.post("/api/journeys/start", json={
        **payload, "sharing_consent": True,
    }).status_code == 501
    assert client.get("/api/journeys/share/fictional").status_code == 501
    assert client.get("/api/journeys/track/fictional").status_code == 501
