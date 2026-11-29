"""Loads the walking network on demand.

Preferred: city tiles written by scripts/build_mumbai.py. Only the tiles a route needs are
read and merged (edges join by OSM node id), so memory stays small however big the city is.
Fallback: the single Bandra pilot graph (data/processed/accessible_network.graphml).
"""
import gzip
import json
import math
import threading
from collections import OrderedDict
from pathlib import Path
from typing import Optional

import networkx as nx

import config
from services import gis_service
from services.routing_service import NoRouteError


def tile_of(lat: float, lon: float) -> tuple:
    return math.floor(lat / config.TILE_DEG), math.floor(lon / config.TILE_DEG)


def tile_path(iy: int, ix: int, tile_dir: Optional[Path] = None) -> Path:
    return (tile_dir or config.TILE_DIR) / f"{iy}_{ix}.jsonl.gz"


class GraphStore:
    def __init__(self, tile_dir: Optional[Path] = None, fallback: Optional[Path] = None,
                 cache_size: int = 8):
        self.tile_dir = tile_dir or config.TILE_DIR
        self.fallback = fallback if fallback is not None else (
            config.ACCESSIBLE_GRAPH if config.ACCESSIBLE_GRAPH.exists() else config.RAW_GRAPH)
        self.cache_size = cache_size
        self._cache: OrderedDict = OrderedDict()
        self._lock = threading.Lock()
        self._legacy = None
        self._available = self._scan()

    def _scan(self) -> set:
        found = set()
        if self.tile_dir.exists():
            for f in self.tile_dir.glob("*.jsonl.gz"):
                iy, ix = f.name.split(".")[0].split("_")
                found.add((int(iy), int(ix)))
        return found

    @property
    def mode(self) -> str:
        if self._available:
            return "tiles"
        return "legacy" if Path(self.fallback).exists() else "none"

    @property
    def ready(self) -> bool:
        return self.mode != "none"

    def graph_for(self, points: list, margin_m: float = 1500, max_tiles: int = 36):
        """Graph covering the given (lat, lon) points plus a margin. Raises NoRouteError if the
        points are not covered or are too far apart to walk."""
        if self.mode == "legacy":
            with self._lock:
                if self._legacy is None:
                    self._legacy = gis_service.load_graph(Path(self.fallback))
                return self._legacy
        if self.mode == "none":
            raise NoRouteError("The walking network is not built yet", code="routing_not_ready")
        for index, (lat, lon) in enumerate(points[:2]):
            if tile_of(lat, lon) not in self._available:
                raise NoRouteError(
                    f"The {'start' if index == 0 else 'destination'} is outside the mapped walking network",
                    code="origin_outside_coverage" if index == 0 else "destination_outside_coverage")
        lats = [p[0] for p in points]
        lons = [p[1] for p in points]
        dlat = margin_m / 111_000
        dlon = margin_m / (111_000 * math.cos(math.radians(sum(lats) / len(lats))))
        y0, x0 = tile_of(min(lats) - dlat, min(lons) - dlon)
        y1, x1 = tile_of(max(lats) + dlat, max(lons) + dlon)
        if (y1 - y0 + 1) * (x1 - x0 + 1) > max_tiles:
            raise NoRouteError("These points are too far apart to walk. Use public transport for part of the journey.",
                               code="too_far")
        tiles = frozenset((y, x) for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)
                          if (y, x) in self._available)
        with self._lock:
            if tiles in self._cache:
                self._cache.move_to_end(tiles)
                return self._cache[tiles]
            graph = self._build(tiles)
            self._cache[tiles] = graph
            while len(self._cache) > self.cache_size:
                self._cache.popitem(last=False)
            return graph

    def _build(self, tiles) -> nx.MultiDiGraph:
        g = nx.MultiDiGraph(crs="EPSG:4326")
        for iy, ix in sorted(tiles):
            with gzip.open(tile_path(iy, ix, self.tile_dir), "rt", encoding="utf-8") as f:
                for line in f:
                    u, v, ulat, ulon, vlat, vlon, length, way, attrs = json.loads(line)
                    g.add_node(u, y=ulat, x=ulon)
                    g.add_node(v, y=vlat, x=vlon)
                    g.add_edge(u, v, osmid=way, length=length, **attrs)
                    g.add_edge(v, u, osmid=way, length=length, **attrs)
        from services.survey_overlay import apply_survey
        apply_survey(g)
        return g
