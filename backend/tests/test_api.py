from fastapi.testclient import TestClient


def client():
    from main import app
    return TestClient(app)


def test_health_and_profile_roundtrip():
    with client() as c:
        assert c.get("/api/health").json() == {"status": "ok", "service": "awaazmap"}
        assert c.get("/api/health/details").json()["graph_loaded"] is True
        body = {"name": "Test User", "language": "hi-IN", "mobility_aid": "wheelchair",
                "disability_category": "locomotor",
                "requirements": {"step_free": True, "wheelchair_accessible": True, "avoid_steep_slopes": True},
                "medical": {"allergies": ["x"], "sharing_consent": True},
                "contacts": [{"name": "A", "phone": "1", "user_id": 1}], "journey_sharing_consent": True}
        r = c.post("/api/profiles", json=body)
        assert r.status_code == 201
        uid = r.json()["id"]
        got = c.get(f"/api/profiles/{uid}").json()
        assert got["mobility_aid"] == "wheelchair" and got["language"] == "hi-IN"
        assert got["requirements"]["step_free"] is True and got["medical"]["sharing_consent"] is True
        assert got["disability_category"] == "locomotor" and got["contacts"][0]["name"] == "A"
        body["language"] = "mr-IN"
        assert c.put(f"/api/profiles/{uid}", json=body).json()["language"] == "mr-IN"
        assert c.get("/api/profiles/999999").status_code == 404


def test_route_outside_pilot_is_404_and_inside_works():
    with client() as c:
        far = {"source": {"latitude": 28.6, "longitude": 77.2}, "destination": {"latitude": 28.61, "longitude": 77.21}}
        assert c.post("/api/navigation/route", json=far).status_code == 404
        ok = {"source": {"latitude": 19.0563348, "longitude": 72.8440499},
              "destination": {"latitude": 19.0561304, "longitude": 72.840691},
              "requirements": {"step_free": True}}
        r = c.post("/api/navigation/route", json=ok)
        assert r.status_code == 200
        body = r.json()
        assert body["stairs_present"] is False
        assert body["accessibility_status"] in ("verified_for_profile", "inaccessible", "unknown")
        assert isinstance(body["route_id"], str)
        assert body["comparison"]["shortest"]["stairs_present"] is True
        assert len(body["geometry"]["coordinates"]) > 2
        assert body["instructions"]


def test_facilities_landmarks_transport_infrastructure():
    with client() as c:
        f = c.get("/api/facilities/nearby", params={"lat": 19.0544, "lon": 72.8406, "category": "pharmacy"}).json()
        assert f["results"] and all(r["distance_m"] <= 1500 for r in f["results"])
        first = f["results"][0]  # shape the Flutter Facility model parses
        assert isinstance(first["id"], str) and first["location"]["latitude"]
        assert first["accessibility_status"] in ("verified_for_profile", "inaccessible", "unknown")
        lm = c.get("/api/landmarks/search", params={"q": "bandra"}).json()["results"]
        assert lm and isinstance(lm[0]["id"], str) and "location" in lm[0]
        inf = c.get("/api/infrastructure", params={"only_barriers": True}).json()
        assert inf["type"] == "FeatureCollection" and inf["features"]
        t = c.post("/api/transport/route", json={
            "source": {"latitude": 19.0563348, "longitude": 72.8440499},
            "destination": {"latitude": 19.0544, "longitude": 72.8406}})
        assert t.status_code in (200, 404)
        if t.status_code == 200:
            assert t.json()["limitations"]  # OSM-only stops: boarding accessibility is unknown
            for leg in t.json()["legs"]:  # shape the Flutter TransportLeg model parses
                assert isinstance(leg["mode"], str) and isinstance(leg["from"], str) and isinstance(leg["to"], str)
