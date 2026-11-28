"""Graph loading + geometry helpers."""
import math
from pathlib import Path
from typing import Optional

import numpy as np
import osmnx as ox

import config


def load_graph(path: Optional[Path] = None):
    p = path or (config.ACCESSIBLE_GRAPH if config.ACCESSIBLE_GRAPH.exists() else config.RAW_GRAPH)
    if not p.exists():
        raise FileNotFoundError(f"Graph not found at {p}. Run scripts/download_osm.py first.")
    return ox.load_graphml(p)


def haversine_m(lat1, lon1, lat2, lon2) -> float:
    r = 6371000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dphi = p2 - p1
    dl = math.radians(lon2 - lon1)
    a = math.sin(dphi / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(math.sqrt(a))


def nearest_nodes_d(graph, lat: float, lon: float, k: int = 8, slack_m: float = 30.0, max_snap_m: float = 150.0) -> list:
    """Up to k nearest node ids (haversine, no sklearn). Only nodes within slack_m of the nearest are
    returned, so a fallback can never silently move the endpoint far away. Empty if the point is
    more than max_snap_m from the network (outside the pilot area)."""
    ids = list(graph.nodes)
    ys = np.array([graph.nodes[n]["y"] for n in ids], dtype=float)
    xs = np.array([graph.nodes[n]["x"] for n in ids], dtype=float)
    dy = np.radians(ys - lat)
    dx = np.radians(xs - lon) * math.cos(math.radians(lat))
    d = np.hypot(dy, dx) * 6371000.0
    order = np.argsort(d)[:k]
    if d[order[0]] > max_snap_m:
        return []
    return [(ids[i], float(d[i])) for i in order if d[i] <= d[order[0]] + slack_m]


def nearest_nodes(graph, lat: float, lon: float, k: int = 5, slack_m: float = 30.0, max_snap_m: float = 150.0) -> list:
    return [n for n, _ in nearest_nodes_d(graph, lat, lon, k, slack_m, max_snap_m)]


def bearing_deg(lat1, lon1, lat2, lon2) -> float:
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dl = math.radians(lon2 - lon1)
    x = math.sin(dl) * math.cos(p2)
    y = math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl)
    return (math.degrees(math.atan2(x, y)) + 360) % 360
