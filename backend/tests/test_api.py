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
        failure = c.post("/api/navigation/route", json=far)
        assert failure.status_code == 404
        assert failure.json()["detail"]["code"] == "origin_outside_coverage"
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
        assert all(step["action"] in {"walk", "stairs", "ramp", "lift"} for step in body["instructions"])
        assert body["instructions"][-1]["leg_ends_at_destination"] is True
        sections = body["accessibility_sections"]
        assert sections[0]["geometry"]["coordinates"][0] == body["geometry"]["coordinates"][0]
        assert sections[-1]["geometry"]["coordinates"][-1] == body["geometry"]["coordinates"][-1]
        assert all(section["status"] in {"barrier", "verified", "unknown", "mapped"} for section in sections)
        far_destination = {**ok, "destination": far["destination"]}
        failure = c.post("/api/navigation/route", json=far_destination)
        assert failure.status_code == 404
        assert failure.json()["detail"]["code"] == "destination_outside_coverage"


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

def test_live_facilities_use_configured_location_and_rank_nearest(monkeypatch):
    import config
    from integrations import overpass

    calls = []

    async def lookup(lat, lon, radius):
        calls.append((lat, lon, radius))
        def point(osm_id, offset, access):
            return overpass._parse({
                "type": "way", "id": osm_id,
                "center": {"lat": lat + offset, "lon": lon},
                "tags": {"amenity": "pharmacy", "wheelchair": access, "ramp": "yes"},
            })
        return [point(1, .004, "yes"), point(2, .002, "unknown"), point(3, .003, "designated")]

    monkeypatch.setattr(overpass, "facilities", lookup)
    with client() as c:
        result = c.get("/api/facilities/live-nearby", params={"category":"pharmacy"}).json()
        assert result["location_source"] == "configured"
        assert result["source"] == "openstreetmap"
        assert calls[-1] == (config.PILOT_LATITUDE, config.PILOT_LONGITUDE, 1500)
        assert [row["id"] for row in result["results"]] == ["F-way-2", "F-way-3", "F-way-1"]
        assert result["results"][0]["osm_url"] == "https://www.openstreetmap.org/way/2"
        assert result["results"][0]["features"] == ["ramp"]
        grouped = c.get("/api/facilities/live-nearby", params={"per_category": 1}).json()
        assert [row["id"] for row in grouped["results"]] == ["F-way-2"]
        params = {"lat": 18.5, "lon": 73.8, "category": "pharmacy", "step_free": True}
        filtered = c.get("/api/facilities/live-nearby", params=params).json()
        assert filtered["location_source"] == "device"
        assert calls[-1] == (18.5, 73.8, 1500)
        assert [row["id"] for row in filtered["results"]] == ["F-way-3", "F-way-1"]
        assert c.get("/api/facilities/live-nearby?lat=18").status_code == 422


def test_live_facility_outage_does_not_return_seed_data(monkeypatch):
    from integrations import overpass

    async def fail(*args):
        raise overpass.OverpassUnavailable

    monkeypatch.setattr(overpass, "facilities", fail)
    with client() as c:
        assert c.get("/api/facilities/live-nearby").status_code == 503
