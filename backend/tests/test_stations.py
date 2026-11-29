from fastapi.testclient import TestClient

from services import station_service as ss


def stop(status="unknown"):
    return {"stop_id": "S1", "name": "Test", "latitude": 19.05, "longitude": 72.84,
            "accessibility_status": status, "source": "osm"}


def feat(kind="lift", status="available", verified=False, demo=False, distance_m=40):
    return {"type": kind, "status": status, "verified": verified, "demo": demo, "distance_m": distance_m}


def test_compass_directions():
    assert ss.compass(19.05, 72.84, 19.06, 72.84) == "n"
    assert ss.compass(19.05, 72.84, 19.05, 72.85) == "e"
    assert ss.compass(19.05, 72.84, 19.04, 72.84) == "s"
    assert ss.compass(19.05, 72.84, 19.05, 72.83) == "w"


def test_summary_levels_never_overstate():
    assert ss._summary(stop(), [])["step_free"] == "unknown"
    assert ss._summary(stop("yes"), [])["step_free"] == "reported"          # OSM tag only
    assert ss._summary(stop(), [feat(demo=True)])["step_free"] == "demo"    # demo data only
    assert ss._summary(stop(), [feat(verified=True)])["step_free"] == "verified"
    assert ss._summary(stop("no"), [feat(demo=True)])["step_free"] == "not_accessible"
    assert ss._summary(stop("limited"), [])["step_free"] == "limited"
    assert ss._summary(stop(), [feat(status="out_of_order")])["step_free"] == "unknown"
    assert ss._summary(stop(), [feat("tactile_paving")])["step_free"] == "unknown"  # not step-free access


def test_stops_and_accessibility_endpoints():
    from main import app
    with TestClient(app) as c:
        stops = c.get("/api/transport/stops", params={"lat": 19.0544, "lon": 72.8406, "limit": 6}).json()["results"]
        assert stops and [s["distance_m"] for s in stops] == sorted(s["distance_m"] for s in stops)
        r = c.get(f"/api/transport/stops/{stops[0]['stop_id']}/accessibility",
                  params={"from_lat": 19.0563, "from_lon": 72.8440})
        assert r.status_code == 200
        body = r.json()
        assert body["summary"]["step_free"] in ("verified", "reported", "demo", "unknown", "limited", "not_accessible")
        assert body["help"]["phone"] == "139"
        for f in body["features"]:
            assert f["direction"] in ss.COMPASS and f["distance_m"] <= 300
            if f["demo"]:
                assert f["verified"] is False   # demonstration data is never "verified"
        assert c.get("/api/transport/stops/NOPE/accessibility").status_code == 404


def test_faraway_lift_does_not_make_a_station_step_free():
    assert ss._summary(stop(), [feat(distance_m=280)])["step_free"] == "unknown"
    assert ss._summary(stop(), [feat(distance_m=60)])["step_free"] == "reported"


def test_mapped_lift_is_available_unless_tagged_not_wheelchair():
    here = stop()
    lift = lambda tag: [{"id": 1, "name": None, "category": "lift", "latitude": 19.0501, "longitude": 72.8401,
                         "accessibility_status": tag}]
    assert ss._facility_features(lift("unknown"), here)[0]["status"] == "available"
    assert ss._facility_features(lift("no"), here)[0]["status"] == "not_accessible"


def test_stop_tags_become_features():
    tagged = dict(stop(), mode="bus", tags={"bench": "yes", "shelter": "yes", "tactile_paving": "yes"})
    kinds = {f["type"] for f in ss._stop_tag_features(tagged)}
    assert kinds == {"resting_point", "shelter", "tactile_paving"}
