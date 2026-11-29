import gzip
import json

import pytest

import config
from services import routing_service as rs
from services.graph_store import GraphStore, tile_of, tile_path


def write_tile(tile_dir, lines):
    by_tile = {}
    for line in lines:
        u, v, ulat, ulon, vlat, vlon = line[:6]
        by_tile.setdefault(tile_of((ulat + vlat) / 2, (ulon + vlon) / 2), []).append(line)
    for (iy, ix), rows in by_tile.items():
        with gzip.open(tile_path(iy, ix, tile_dir), "wt", encoding="utf-8") as f:
            for row in rows:
                f.write(json.dumps(row) + "\n")


@pytest.fixture
def store(tmp_path):
    # Two tiles side by side (about 2.2 km each); a footway crosses the tile border, plus stairs.
    w = config.TILE_DEG
    lat = 19.0 + w / 2
    lon_a, lon_b, lon_c = 72.80 + w * 0.2, 72.80 + w * 0.95, 72.80 + w * 1.4
    write_tile(tmp_path, [
        [1, 2, lat, lon_a, lat, lon_b, 800.0, 10, {"highway": "footway"}],
        [2, 3, lat, lon_b, lat, lon_c, 500.0, 11, {"highway": "footway"}],
        [1, 3, lat, lon_a, lat + 0.0001, lon_c, 100.0, 12, {"highway": "steps"}],
    ])
    return GraphStore(tile_dir=tmp_path, fallback=tmp_path / "none.graphml"), (lat, lon_a), (lat, lon_c)


def test_tiles_join_across_the_border_by_node_id(store):
    s, a, b = store
    assert s.mode == "tiles"
    g = s.graph_for([a, b], margin_m=100)
    assert {1, 2, 3} <= set(g.nodes)
    r = rs.compute_route(g, a, b, {"step_free": True})
    assert r["stairs_present"] is False and r["distance_m"] == 1300       # via node 2, avoiding the stairs
    assert rs.compute_route(g, a, b, {})["distance_m"] == 100              # the stairs shortcut


def test_graph_is_cached_and_far_or_missing_points_are_rejected(store):
    s, a, b = store
    assert s.graph_for([a, b], margin_m=100) is s.graph_for([a, b], margin_m=100)
    with pytest.raises(rs.NoRouteError) as sea:
        s.graph_for([(10.0, 70.0), b])
    assert sea.value.code == "origin_outside_coverage"
    with pytest.raises(rs.NoRouteError) as far:
        s.graph_for([a, b], margin_m=500_000)
    assert far.value.code == "too_far"


def test_without_tiles_falls_back_to_none(tmp_path):
    s = GraphStore(tile_dir=tmp_path / "nothing", fallback=tmp_path / "missing.graphml")
    assert s.mode == "none" and not s.ready
    with pytest.raises(rs.NoRouteError) as e:
        s.graph_for([(19.0, 72.8), (19.0, 72.81)])
    assert e.value.code == "routing_not_ready"
