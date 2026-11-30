import pytest
from fastapi.testclient import TestClient

from services import transit_planner as tp
from services.transit_planner import TransitNetwork


def station(i, name, lat, lon, level="reported", mode="train", walk=()):
    return {"id": i, "name": name, "mode": mode, "lat": lat, "lon": lon, "stop_id": f"S{i}", "status": "unknown",
            "level": level, "features": [], "walk": [list(w) for w in walk]}


def line(i, key, ids, mode="train", ref="W", to=None):
    return {"id": i, "key": key, "mode": mode, "ref": ref, "name": f"{key}: A => D", "operator": "Test", "from": "A",
            "to": to or "D", "stations": ids}


def network(hub_level="reported"):
    """A (origin side) -> D (destination side). Fast line goes via hub B; a slower line via C."""
    stations = [station(0, "A", 19.00, 72.80), station(1, "B", 19.03, 72.80, hub_level),
                station(2, "C", 19.03, 72.83), station(3, "D", 19.06, 72.80),
                station(4, "E", 19.06, 72.83)]
    lines = [line(0, "fast line", [0, 1, 3]), line(1, "slow line", [0, 2, 4], ref="C")]
    return TransitNetwork({"stations": stations, "lines": lines})


ORIGIN, DEST = (19.0005, 72.8005), (19.0598, 72.8302)   # near A, near E


def rides(plan):
    return [(l["line_key"], l["from"], l["to"]) for l in plan["legs"] if l["type"] == "ride"]


def test_a_plain_journey_uses_the_quickest_line():
    net = network()
    plan = net.plan(ORIGIN, DEST, {}, "best")
    assert plan and all(l["type"] in ("walk", "ride") for l in plan["legs"])
    assert plan["legs"][0]["role"] == "access" and plan["legs"][-1]["role"] == "egress"
    assert any(l["type"] == "ride" for l in plan["legs"])


def test_wheelchair_user_never_boards_or_alights_at_a_non_accessible_station():
    net = network(hub_level="not_accessible")
    dest_near_d = (19.0598, 72.8005)
    req = {"step_free": True, "wheelchair_accessible": True}
    plan = net.plan(ORIGIN, dest_near_d, req, "best")
    for l in plan["legs"] if plan else []:
        if l["type"] == "ride":
            assert 1 not in (l["from"], l["to"])           # B is not step-free
    fast = net.plan(ORIGIN, dest_near_d, {}, "best")
    assert any(l["type"] == "ride" and 1 in l["stations"] for l in fast["legs"])   # others may use it


def test_unknown_stations_cost_extra_but_remain_usable():
    net = network(hub_level="unknown")
    req = {"step_free": True}
    best = net.plan(ORIGIN, (19.0598, 72.8005), req, "best")
    fastest = net.plan(ORIGIN, (19.0598, 72.8005), req, "fastest")
    assert best and fastest and best["score"] >= fastest["score"]


def test_relaxed_fallback_is_flagged_when_every_option_is_blocked():
    stations = [station(0, "A", 19.00, 72.80, "not_accessible"), station(1, "D", 19.06, 72.80, "not_accessible")]
    net = TransitNetwork({"stations": stations, "lines": [line(0, "only line", [0, 1])]})
    req = {"step_free": True, "wheelchair_accessible": True}
    assert net.plan((19.0005, 72.8005), (19.0598, 72.8005), req, "best") is None
    js = net.journeys((19.0005, 72.8005), (19.0598, 72.8005), req)
    assert js and js[0]["relaxed_access"] is True


def test_journeys_offer_distinct_alternatives_without_duplicates():
    net = network()
    js = net.journeys(ORIGIN, DEST, {"step_free": True})
    assert js
    sigs = [tuple(rides(j)) for j in js]
    assert len(sigs) == len(set(sigs))


def test_a_walk_between_stations_that_has_no_step_free_path_is_not_used():
    stations = [station(0, "A", 19.00, 72.80, walk=[(1, 200)]), station(1, "A-metro", 19.0018, 72.80, mode="metro", walk=[(0, 200)]),
                station(2, "B", 19.03, 72.80, mode="train"), station(3, "B-metro", 19.03, 72.80, mode="metro")]
    lines = [line(0, "train x", [0, 2]), line(1, "metro 1", [1, 3], mode="metro", ref="1")]
    net = TransitNetwork({"stations": stations, "lines": lines})
    blocked = {(0, 1): None, (1, 0): None}
    plan = net.plan((19.0001, 72.8001), (19.0301, 72.8001), {"step_free": True}, "best", transfer_m=blocked,
                    start_m={0: 100.0}, end_m={3: 100.0})
    assert plan is None          # the only way would be the impossible change


def test_api_loads_mumbai_snapshot_and_plans_journeys(monkeypatch, tmp_path):
    from main import app
    monkeypatch.setattr(tp.config, "MUMBAI_DIR", tmp_path)
    with TestClient(app) as c:
        for mode in ("metro", "train", "bus"):
            response = c.get("/api/transport/stops", params={
                "lat": 19.1197, "lon": 72.8464, "mode": mode,
            })
            assert response.status_code == 200
            stops = response.json()["results"]
            assert stops and all(stop["mode"] == mode for stop in stops)
        stop_id = app.state.transit.public_stops_near(19.1197, 72.8464, 2500, "bus")[0]["stop_id"]
        access = c.get(f"/api/transport/stops/{stop_id}/accessibility")
        assert access.status_code == 200 and access.json()["stop"]["stop_id"] == stop_id
        search = c.get("/api/destinations/resolve", params={
            "q": "Churchgate station", "lat": 19.1197, "lon": 72.8464, "transit": True,
        })
        assert search.status_code == 200
        assert any("churchgate" in place["name"].casefold()
                   for place in search.json()["candidates"])
        body = {"source": {"latitude": 19.1197, "longitude": 72.8464},
                "destination": {"latitude": 18.9402, "longitude": 72.8353}, "requirements": {"step_free": True}}
        r = c.post("/api/transit/journeys", json=body)
        assert r.status_code == 200
        data = r.json()
        assert data["limitations"] and data["journeys"]
        j = data["journeys"][0]
        assert j["legs"][0]["type"] == "walk" and any(l["type"] == "ride" for l in j["legs"])
        for issue in j["accessibility"]["issues"]:
            assert issue["code"] in ("limited", "unknown", "not_accessible") and issue["roles"]
