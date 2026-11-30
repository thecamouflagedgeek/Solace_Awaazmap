from datetime import timedelta

from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session

from database import Base
from main import app
from models.account import MedicalProfile, User, utc_now
from models.emergency_contact import EmergencyContact
from models.journey import Journey, LocationUpdate
from services.auth_service import current_user, get_db


def test_journey_sharing_lifecycle(tmp_path):
    engine = create_engine(f"sqlite:///{(tmp_path / 'journey.db').as_posix()}")
    Base.metadata.create_all(engine)
    with Session(engine) as db:
        db.add_all([
            User(id=i, full_name=f"Traveller {i}", email=f"traveller{i}@example.test",
                 phone=f"+9190000000{i:02}", password_hash="unused",
                 date_of_birth="1990-01-01", city="Mumbai", preferred_language="en")
            for i in (1, 2)
        ])
        db.add(EmergencyContact(id=1, user_id=1, name="Mum", phone="+919000000099"))
        db.add(MedicalProfile(user_id=1, medical={"blood_group": "O+", "allergies": [{"allergen": "Example"}]},
                              consent={"blood_group": True, "allergies": False}))
        db.commit()

    def sessions():
        with Session(engine) as db:
            yield db

    client = TestClient(app)
    state = {"owner": 1}
    app.dependency_overrides[get_db] = sessions
    try:
        payload = {"destination": {"latitude": 19.05, "longitude": 72.83},
                   "destination_name": "Hospital", "contact_ids": [1], "medical_on_sos": True}
        payload["origin_name"] = "Bandra"
        payload["route_geometry"] = [
            {"latitude": 19.04, "longitude": 72.82},
            {"latitude": 19.05, "longitude": 72.83},
        ]
        assert client.post("/api/journeys/start", json={**payload, "sharing_consent": True}).status_code == 401

        def owner():
            with Session(engine) as db:
                return db.get(User, state["owner"])

        app.dependency_overrides[current_user] = owner
        assert client.post("/api/journeys/start", json={**payload, "sharing_consent": False}).status_code == 422
        assert client.post("/api/journeys/start", json={
            **payload, "sharing_consent": True, "contact_ids": [999],
        }).status_code == 422
        started = client.post("/api/journeys/start", json={**payload, "sharing_consent": True})
        assert started.status_code == 200, started.text
        journey = started.json()
        token = journey["share_token"]
        recovered = client.get("/api/journeys/active").json()["journey"]
        assert recovered["id"] == journey["id"] and "share_token" not in recovered
        assert recovered["route_geometry"][0]["latitude"] == 19.04
        assert client.get("/api/journeys/history").json()["journeys"][0]["destination_name"] == "Hospital"
        rotated = client.post(f"/api/journeys/{journey['id']}/link").json()
        token = rotated["share_token"]
        assert client.get(f"/api/journeys/share/{journey['share_token']}").status_code == 404
        base = f"/api/journeys/{journey['id']}"
        shared = f"/api/journeys/share/{token}"
        tracking = f"/api/journeys/track/{token}"
        assert client.get(tracking).status_code == 200
        assert "no-store" in client.get(shared).headers["cache-control"]
        assert "medical" not in client.get(shared).json()
        state["owner"] = 2
        assert client.post(f"{base}/end").status_code == 404
        assert client.post(f"{base}/location", json=payload["destination"]).status_code == 404
        state["owner"] = 1

        fix = {"latitude": 19.03, "longitude": 72.84, "progress": 60, "remaining_m": 800, "eta_minutes": 12}
        assert client.post(f"{base}/location", json=fix).status_code == 200
        assert client.post(f"{base}/location", json={**fix, "progress": 65}).status_code == 200
        view = client.get(shared).json()
        assert view["progress"] == 65 and view["current_location"]["latitude"] == 19.03
        assert "contact_ids" not in view
        assert len(view["route_geometry"]) == 2
        with Session(engine) as db:
            assert db.query(LocationUpdate).count() == 1
            assert db.get(Journey, journey["id"]).share_token_hash != token
        assert client.post(f"{base}/check-in").json()["last_check_in"]
        assert client.put(f"{base}/contacts", json={"contact_ids": [999]}).status_code == 422
        assert client.put(f"{base}/contacts", json={"contact_ids": [1]}).status_code == 200
        assert client.post(f"{base}/alert", json={"kind": "sos"}).status_code == 200
        assert client.get(shared).json()["medical"] == {"blood_group": "O+"}
        assert client.post(f"{base}/end").status_code == 200
        assert client.get(shared).status_code == 404
        assert client.get(tracking).status_code == 404
        assert client.get("/api/journeys/active").json()["journey"] is None
        assert client.get("/api/journeys/history").json()["journeys"][0]["status"] == "ended"

        newer = client.post("/api/journeys/start", json={**payload, "sharing_consent": True}).json()
        with Session(engine) as db:
            db.get(Journey, newer["id"]).share_expires_at = utc_now() - timedelta(seconds=1)
            db.commit()
        assert client.get(f"/api/journeys/share/{newer['share_token']}").status_code == 404
    finally:
        app.dependency_overrides.pop(current_user, None)
        app.dependency_overrides.pop(get_db, None)
        engine.dispose()
