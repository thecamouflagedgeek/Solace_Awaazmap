from fastapi.testclient import TestClient
from main import app
from services import emergency_service

client = TestClient(app)


def test_simulation(monkeypatch):
    monkeypatch.setattr(emergency_service, "EMERGENCY_TEST_MODE", True)
    response = client.post("/api/emergency/sos", json={"user_id": 1})
    assert response.status_code == 200
    incident = response.json()
    assert incident["test_mode"] is True
    assert incident["notification_status"] == "simulated"
    assert client.get(f"/api/emergency/{incident['id']}").json() == incident
    assert client.get(f"/api/emergency/{incident['id']}/rescue-packet").status_code == 501


def test_real_mode_is_unavailable(monkeypatch):
    monkeypatch.setattr(emergency_service, "EMERGENCY_TEST_MODE", False)
    assert client.post("/api/emergency/sos", json={"user_id": 1}).status_code == 501
