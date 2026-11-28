import networkx as nx
import pytest

from services import routing_service as rs


def make_graph():
    """A --stairs(30m)-- B  vs  A --ramp(25m)-- C --ramp(25m)-- B ; B-D disconnected island E-F."""
    g = nx.MultiDiGraph(crs="EPSG:4326")
    coords = {"A": (19.0500, 72.8400), "B": (19.0500, 72.8403), "C": (19.0503, 72.8401),
              "E": (19.0600, 72.8500), "F": (19.0600, 72.8503)}
    for n, (lat, lon) in coords.items():
        g.add_node(n, y=lat, x=lon)

    def both(u, v, **kw):
        g.add_edge(u, v, **kw)
        g.add_edge(v, u, **kw)
    both("A", "B", highway="steps", length=30.0)
    both("A", "C", highway="footway", length=40.0, ramp="yes")
    both("C", "B", highway="footway", length=40.0, ramp="yes")
    both("E", "F", highway="footway", length=30.0)
    return g, coords


def test_step_free_avoids_stairs_shortest_uses_them():
    g, c = make_graph()
    r = rs.compute_route(g, c["A"], c["B"], {"step_free": True})
    assert r["stairs_present"] is False
    assert r["distance_m"] == 80
    assert r["comparison"]["shortest"]["distance_m"] == 30
    assert r["comparison"]["shortest"]["stairs_present"] is True
    assert len(r["geometry"]["coordinates"]) >= 3


def test_without_constraint_takes_stairs():
    g, c = make_graph()
    r = rs.compute_route(g, c["A"], c["B"], {})
    assert r["distance_m"] == 30 and r["stairs_present"] is True


def test_no_step_free_route_raises():
    g, c = make_graph()
    g.remove_edges_from([("A", "C", 0), ("C", "A", 0)])
    with pytest.raises(rs.NoRouteError, match="only via stairs"):
        rs.compute_route(g, c["A"], c["B"], {"step_free": True})


def test_disconnected_raises():
    g, c = make_graph()
    with pytest.raises(rs.NoRouteError):
        rs.compute_route(g, c["A"], c["E"], {})


def test_survey_lift_on_stairs_reopens_step_free_route():
    """A surveyed working lift on a mapped staircase is a step-free bypass; without it there is no route."""
    g, c = make_graph()
    g.remove_edges_from([("A", "C", 0), ("C", "A", 0)])
    with pytest.raises(rs.NoRouteError):
        rs.compute_route(g, c["A"], c["B"], {"step_free": True})
    g2, c2 = make_graph()
    g2.remove_edges_from([("A", "C", 0), ("C", "A", 0)])
    for u, v in (("A", "B"), ("B", "A")):
        g2[u][v][0]["survey_lift_status"] = "working"
    r = rs.compute_route(g2, c2["A"], c2["B"], {"step_free": True})
    assert r["stairs_present"] is False and r["distance_m"] == 30
    assert "lift" in r["instructions"][0]["instruction"].lower()


def test_survey_can_correct_osm_steps():
    g, c = make_graph()
    for u, v in (("A", "B"), ("B", "A")):
        g[u][v][0]["survey_stairs_present"] = "False"
    r = rs.compute_route(g, c["A"], c["B"], {"step_free": True})
    assert r["distance_m"] == 30


def test_no_zero_length_route_when_points_far_apart():
    g, c = make_graph()
    g.remove_edges_from([("A", "C", 0), ("C", "A", 0), ("C", "B", 0), ("B", "C", 0)])
    with pytest.raises(rs.NoRouteError):
        rs.compute_route(g, c["A"], c["B"], {"step_free": True})
