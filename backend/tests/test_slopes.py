import math

import networkx as nx
import pytest

from services import accessibility_service as acc
from services import routing_service as rs
from services.elevation import segment_grades, tile_name


def edge(**kw):
    base = {"highway": "footway", "length": 30.0}
    base.update(kw)
    return acc.classify_edge(base)


# ---- elevation maths -------------------------------------------------------------------
def way(n, step_m=10):
    return [(19.0 + i * step_m / 111000, 72.8) for i in range(n)]


def metres_north(lat):
    return (lat - 19.0) * 111000


def test_flat_ground_has_no_slope():
    assert max(g for g in segment_grades(way(40), lambda la, lo: 5.0) if g is not None) == 0.0


def test_a_real_hill_is_measured():
    grades = segment_grades(way(40), lambda la, lo: metres_north(la) * 0.12)
    assert 11.5 <= grades[len(grades) // 2] <= 12.5


def test_elevation_noise_stays_under_the_hard_limit():
    wiggle = segment_grades(way(40), lambda la, lo: 5.0 + 3.0 * math.sin(metres_north(la) / 15))
    assert max(g for g in wiggle if g is not None) < 5.0      # far below the 10% exclusion line


def test_short_ways_are_unknown_not_guessed():
    assert segment_grades(way(4), lambda la, lo: metres_north(la) * 0.3) == [None, None, None]


def test_missing_elevation_gives_unknown():
    assert segment_grades(way(40), lambda la, lo: float("nan")) == [None] * 39


def test_tile_names_match_the_srtm_convention():
    assert tile_name(19.05, 72.84) == "N19E072" and tile_name(18.95, 73.1) == "N18E073"


# ---- how slope source changes the rules --------------------------------------------------
def test_estimated_slopes_are_only_excluded_when_clearly_steep():
    req = {"avoid_steep_slopes": True}
    assert acc.is_allowed(edge(grade="9.5"), req)           # an estimate this size could be noise
    assert not acc.is_allowed(edge(grade="12"), req)
    assert not acc.is_allowed(edge(incline="9%"), req)      # a mapped incline is trusted: limit is 8.33
    assert edge(grade="9.5")["slope_source"] == "dem" and edge(incline="9%")["slope_source"] == "osm"


def test_survey_and_osm_slopes_win_over_the_estimate():
    c = edge(grade="12", incline="2%")
    assert c["slope_pct"] == 2.0 and c["slope_source"] == "osm"
    s = edge(grade="12", incline="2%", survey_ramp_slope_percent="5")
    assert s["slope_pct"] == 5.0 and s["slope_source"] == "survey"


def test_noise_floor_does_not_make_flat_streets_costlier():
    flat, dem_small, mapped = edge(), edge(grade="2.5"), edge(incline="2.5%")
    assert acc.edge_cost(flat, {}) == acc.edge_cost(dem_small, {})
    assert acc.edge_cost(mapped, {}) > acc.edge_cost(flat, {})


def test_people_avoiding_slopes_pay_more_for_a_climb():
    climb = edge(incline="6%")
    assert acc.edge_cost(climb, {"avoid_steep_slopes": True}) > acc.edge_cost(climb, {})


def test_rough_surfaces_for_wheels():
    chair = {"wheelchair_accessible": True}
    assert not acc.is_allowed(edge(smoothness="very_horrible"), chair)
    assert not acc.is_allowed(edge(surface="sand"), chair)
    assert acc.is_allowed(edge(smoothness="bad"), chair)              # allowed, but costs more
    assert acc.edge_cost(edge(smoothness="bad"), chair) > acc.edge_cost(edge(), chair)
    assert acc.is_allowed(edge(smoothness="very_horrible"), {})       # walkers are not blocked


# ---- routing around a hill ---------------------------------------------------------------
def hill_graph(steep_attrs):
    g = nx.MultiDiGraph(crs="EPSG:4326")
    for n, (la, lo) in {"A": (19.0500, 72.8400), "B": (19.0500, 72.8403), "C": (19.0503, 72.8401)}.items():
        g.add_node(n, y=la, x=lo)

    def both(u, v, **kw):
        g.add_edge(u, v, **kw); g.add_edge(v, u, **kw)
    both("A", "B", highway="footway", length=30.0, **steep_attrs)       # short but steep
    both("A", "C", highway="footway", length=40.0)
    both("C", "B", highway="footway", length=40.0)
    return g


A, B = (19.0500, 72.8400), (19.0500, 72.8403)


def test_route_goes_around_a_mapped_hill_when_asked():
    g = hill_graph({"incline": "14%"})
    around = rs.compute_route(g, A, B, {"avoid_steep_slopes": True})
    assert around["distance_m"] == 80                      # a mapped 14% climb is above the 8.33% limit
    assert rs.compute_route(g, A, B, {})["distance_m"] in (30, 80)     # may still go around: a 14% climb is costly


def test_estimated_hill_is_avoided_only_when_clearly_steep():
    clear = rs.compute_route(hill_graph({"grade": 14.0}), A, B, {"avoid_steep_slopes": True})
    assert clear["distance_m"] == 80                                    # excluded: estimate over 10%
    mild = rs.compute_route(hill_graph({"grade": 9.0}), A, B, {"avoid_steep_slopes": True})
    assert mild["distance_m"] == 30                                     # kept: could be elevation noise
    assert mild["max_slope_percent"] == 9.0 and mild["max_slope_source"] == "dem"


def test_summary_reports_slope_and_what_the_shortest_route_would_climb():
    r = rs.compute_route(hill_graph({"incline": "14%"}), A, B, {"avoid_steep_slopes": True})
    assert r["comparison"]["shortest"]["max_slope_percent"] == 14.0
    assert r["comparison"]["shortest"]["steep_m"] == 30
