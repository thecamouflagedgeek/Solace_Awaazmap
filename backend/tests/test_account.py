from datetime import UTC, datetime, timedelta

import jwt
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select, text
from sqlalchemy.orm import Session

import migrations
from main import app
from models.account import ConsentAudit, User
from services import auth_service

SECRET = "fictional-test-signing-key-for-awaazmap-only"
PASSWORD = "Test password 42 "


@pytest.fixture
def account_client(tmp_path, monkeypatch):
    engine = create_engine(f"sqlite:///{(tmp_path / 'phase2.db').as_posix()}")
    monkeypatch.setattr(migrations, "engine", engine)
    monkeypatch.setenv("JWT_SECRET", SECRET)
    monkeypatch.setattr(auth_service, "_attempts", {})

    def session():
        with Session(engine) as db:
            yield db

    app.dependency_overrides[auth_service.get_db] = session
    try:
        with TestClient(app) as client:
            yield client, engine
    finally:
        del app.dependency_overrides[auth_service.get_db]
        engine.dispose()


def person(name="Kiran Test", email="kiran@example.com", phone="+919800000001"):
    return {
        "full_name": name, "email": email, "phone": phone, "password": PASSWORD,
        "date_of_birth": "1996-04-12", "city": "Pune", "preferred_language": "mr",
    }


def register(client, **fields):
    response = client.post("/api/auth/register", json=person(**fields))
    assert response.status_code == 201, response.json()
    return {"Authorization": "Bearer " + response.json()["access_token"]}


def test_registration_validation_login_and_logout(account_client):
    client, engine = account_client
    invalid = client.post("/api/auth/register", json={**person(), "email": "bad", "password": "weak"})
    assert invalid.status_code == 422
    assert "weak" not in invalid.text
    headers = register(client)
    assert client.post("/api/auth/register", json=person(email="KIRAN@example.com")).status_code == 409
    with Session(engine) as db:
        user = db.scalar(select(User))
        assert user.password_hash.startswith("$argon2id$")
        assert PASSWORD not in user.password_hash
    assert client.post("/api/auth/login", json={"identifier": "kiran@example.com", "password": "wrong 12345"}).status_code == 401
    for identifier in ("KIRAN@example.com", "+919800000001"):
        response = client.post("/api/auth/login", json={"identifier": identifier, "password": PASSWORD})
        assert response.status_code == 200
        assert response.json()["user"]["full_name"] == "Kiran Test"
    assert client.post("/api/auth/logout", headers=headers).status_code == 200
    assert client.get("/api/auth/me", headers=headers).status_code == 401


def test_invalid_expired_and_unauthorised_access(account_client):
    client, _ = account_client
    assert client.get("/api/profiles/me").status_code == 401
    assert client.get("/api/medical-id/me", headers={"Authorization": "Bearer garbage"}).status_code == 401
    headers = register(client)
    claims = jwt.decode(headers["Authorization"].split()[1], SECRET, algorithms=["HS256"], issuer="awaazmap")
    now = datetime.now(UTC)
    claims.update(iat=now - timedelta(days=2), exp=now - timedelta(days=1))
    expired = jwt.encode(claims, SECRET, algorithm="HS256")
    assert client.get("/api/auth/me", headers={"Authorization": f"Bearer {expired}"}).status_code == 401


def test_account_workflow_and_consent_revocation(account_client):
    client, engine = account_client
    owner = register(client)
    other = register(client, name="Second Test", email="second@example.com", phone="+919800000002")
    assert not client.get("/api/auth/me", headers=owner).json()["onboarding_completed"]
    response = client.post("/api/profiles/me/onboarding/progress/1", headers=owner)
    assert response.json()["onboarding_step"] == 1
    response = client.put("/api/profiles/me", headers=owner, json={
        k: v for k, v in {**person(), "city": "Mumbai"}.items() if k != "password"
    })
    assert response.json()["city"] == "Mumbai"
    assert client.put("/api/profiles/me/language", headers=owner, json={"preferred_language": "hi"}).json()["preferred_language"] == "hi"
    medical = {
        "blood_group": "O+", "medical_history": "Fictional history",
        "conditions": [{"condition_name": "Example condition"}],
        "medications": [{"medication_name": "Example medicine", "dosage": "Sample dose"}],
        "allergies": [{"allergen": "Sample allergen", "reaction": "Sample reaction"}],
    }
    assert client.put("/api/profiles/me/medical", headers=owner, json=medical).status_code == 200
    assert client.put("/api/profiles/me/accessibility", headers=owner, json={
        "disability_categories": ["mobility"], "mobility_aids": ["manual_wheelchair"],
        "functional_requirements": ["step_free", "lift_required"],
    }).status_code == 200
    contact = {"contact_name": "Test Contact", "phone_number": "+919800000003",
               "relationship": "Friend", "is_primary": True}
    created = client.post("/api/contacts", headers=owner, json=contact)
    assert created.status_code == 201
    contact_id = created.json()["id"]
    assert client.post("/api/contacts", headers=owner, json=contact).status_code == 409
    assert client.put(f"/api/contacts/{contact_id}", headers=other, json=contact).status_code == 404
    assert client.delete(f"/api/contacts/{contact_id}", headers=other).status_code == 404
    assert client.get("/api/contacts/1", headers=other).status_code == 404
    second_contact = client.post("/api/contacts", headers=owner, json={**contact, "phone_number": "+919800000004"}).json()
    listed = client.get("/api/contacts/me", headers=owner).json()["contacts"]
    assert [item["id"] for item in listed if item["is_primary"]] == [second_contact["id"]]
    assert client.put(f"/api/contacts/{contact_id}", headers=owner, json={
        **contact, "relationship": "Sibling",
    }).json()["relationship"] == "Sibling"
    assert client.post("/api/profiles/me/onboarding/complete", headers=owner).json()["onboarding_completed"]
    assert client.post("/api/medical-id/share-preview", headers=owner).status_code == 403
    assert client.put("/api/consent/me", headers=owner, json={
        "blood_group": True, "medications": True, "accessibility_requirements": True,
    }).status_code == 200
    packet = client.post("/api/medical-id/share-preview", headers=owner).json()
    assert set(packet["fields"]) == {"blood_group", "medications", "accessibility_requirements"}
    assert packet["fields"]["medications"][0]["dosage"] == "Sample dose"
    assert client.put("/api/consent/me", headers=owner, json={"blood_group": True}).status_code == 200
    assert client.post("/api/medical-id/share-preview", headers=owner).json()["fields"] == {"blood_group": "O+"}
    assert client.put("/api/consent/me", headers=owner, json={}).status_code == 200
    assert client.post("/api/medical-id/share-preview", headers=owner).status_code == 403
    assert client.get("/api/medical-id/me", headers=other).json()["medical"]["conditions"] == []
    assert client.get("/api/contacts/me", headers=other).json()["contacts"] == []
    assert client.delete(f"/api/contacts/{second_contact['id']}", headers=owner).status_code == 200
    assert client.put("/api/profiles/me/medical", headers=owner, json={
        **medical, "medical_history": "Revised fictional history", "allergies": [],
    }).status_code == 200
    login = client.post("/api/auth/login", json={"identifier": "kiran@example.com", "password": PASSWORD})
    saved = client.get("/api/medical-id/me", headers={"Authorization": "Bearer " + login.json()["access_token"]})
    assert saved.json()["medical"]["medical_history"] == "Revised fictional history"
    assert saved.json()["medical"]["allergies"] == []
    assert saved.json()["medical"]["medications"][0]["medication_name"] == "Example medicine"
    assert saved.json()["accessibility"]["functional_requirements"] == ["step_free", "lift_required"]
    assert saved.json()["contacts"][0]["id"] == contact_id
    assert saved.headers["Cache-Control"] == "no-store"
    with Session(engine) as db:
        audits = list(db.scalars(select(ConsentAudit)))
        assert any(row.consent_type == "medications" and not row.new_value for row in audits)
        assert all(row.timestamp for row in audits)


def test_existing_contacts_survive_migration(tmp_path, monkeypatch):
    engine = create_engine(f"sqlite:///{(tmp_path / 'legacy.db').as_posix()}")
    monkeypatch.setattr(migrations, "engine", engine)
    with engine.begin() as connection:
        connection.execute(text("CREATE TABLE emergency_contacts (id INTEGER PRIMARY KEY, user_id INTEGER NOT NULL, name VARCHAR NOT NULL, phone VARCHAR NOT NULL)"))
        connection.execute(text("INSERT INTO emergency_contacts VALUES (1, 90, 'Legacy test', '+919800000005')"))
    migrations.ensure_account_schema()
    migrations.ensure_account_schema()
    with engine.connect() as connection:
        assert connection.execute(text("SELECT name, is_primary, created_at FROM emergency_contacts")).one()[:2] == ("Legacy test", 0)
        assert connection.execute(text("SELECT seq FROM sqlite_sequence WHERE name = 'account_users'")).scalar_one() == 90
    engine.dispose()


def test_pre_merge_account_survives_gis_database_initialisation(account_client):
    client, engine = account_client
    headers = register(client)
    with engine.begin() as connection:
        connection.execute(text("ALTER TABLE account_users RENAME TO users"))
        connection.execute(text("ALTER TABLE account_medical_profiles RENAME TO medical_profiles"))

    migrations.ensure_account_schema()
    migrations.ensure_account_schema()

    assert client.get("/api/auth/me", headers=headers).status_code == 200
    assert client.get("/api/medical-id/me", headers=headers).status_code == 200
    with engine.connect() as connection:
        assert connection.execute(text("PRAGMA foreign_key_check")).all() == []
