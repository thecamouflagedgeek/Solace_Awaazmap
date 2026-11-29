"""Street slope estimated from SRTM elevation tiles (30 m resolution).

SRTM measures the surface including buildings and has a few metres of noise, so a slope is only
trusted over a long stretch: elevation is smoothed along the way and the grade is measured over a
window of about 150 m. Short steep sections (a footbridge ramp, a kerb) are NOT visible here; they
come from OpenStreetMap tags and the survey. Every value is an estimate.
"""
import gzip
import math
import shutil
import urllib.request
from pathlib import Path
from typing import Optional, Sequence

import numpy as np

import config

TILE_URL = "https://elevation-tiles-prod.s3.amazonaws.com/skadi/{band}/{name}.hgt.gz"
SIZE = 3601
VOID = -32768
SPACING_M = 10.0          # resampling step along a way
SMOOTH_HALF_M = 20.0      # moving-average half width
GRADE_HALF_M = 75.0       # grade measured across ~150 m
MIN_WAY_M = 60.0          # shorter ways have no trustworthy estimate


def tile_name(lat: float, lon: float) -> str:
    ns = "N" if lat >= 0 else "S"
    ew = "E" if lon >= 0 else "W"
    return f"{ns}{abs(math.floor(lat)):02d}{ew}{abs(math.floor(lon)):03d}"


def download_tiles(bbox: tuple, folder: Optional[Path] = None) -> list:
    """bbox = (south, west, north, east). Downloads the missing .hgt tiles; returns their paths."""
    folder = folder or config.DEM_DIR
    folder.mkdir(parents=True, exist_ok=True)
    south, west, north, east = bbox
    paths = []
    for lat in range(math.floor(south), math.floor(north) + 1):
        for lon in range(math.floor(west), math.floor(east) + 1):
            name = tile_name(lat, lon)
            target = folder / f"{name}.hgt"
            if not target.exists():
                url = TILE_URL.format(band=name[:3], name=name)
                tmp = folder / f"{name}.hgt.gz"
                urllib.request.urlretrieve(url, tmp)
                with gzip.open(tmp, "rb") as src, open(target, "wb") as dst:
                    shutil.copyfileobj(src, dst)
                tmp.unlink()
            paths.append(target)
    return paths


class Elevation:
    """Bilinear elevation lookup over memory-mapped .hgt tiles."""

    def __init__(self, folder: Optional[Path] = None):
        self.folder = folder or config.DEM_DIR
        self._tiles = {}

    def _tile(self, name: str):
        if name not in self._tiles:
            path = self.folder / f"{name}.hgt"
            self._tiles[name] = np.memmap(path, dtype=">i2", mode="r", shape=(SIZE, SIZE)) if path.exists() else None
        return self._tiles[name]

    @property
    def available(self) -> bool:
        return self.folder.exists() and any(self.folder.glob("*.hgt"))

    def at(self, lat: float, lon: float) -> float:
        """Elevation in metres, or NaN where there is no data."""
        tile = self._tile(tile_name(lat, lon))
        if tile is None:
            return float("nan")
        row = (math.floor(lat) + 1 - lat) * (SIZE - 1)
        col = (lon - math.floor(lon)) * (SIZE - 1)
        r0, c0 = min(int(row), SIZE - 2), min(int(col), SIZE - 2)
        fr, fc = row - r0, col - c0
        block = np.asarray(tile[r0:r0 + 2, c0:c0 + 2], dtype=float)
        if (block == VOID).any():
            return float("nan")
        return float((block[0, 0] * (1 - fc) + block[0, 1] * fc) * (1 - fr)
                     + (block[1, 0] * (1 - fc) + block[1, 1] * fc) * fr)


def _haversine(lat1, lon1, lat2, lon2) -> float:
    p1, p2 = math.radians(lat1), math.radians(lat2)
    a = (math.sin((p2 - p1) / 2) ** 2
         + math.cos(p1) * math.cos(p2) * math.sin(math.radians(lon2 - lon1) / 2) ** 2)
    return 2 * 6371000.0 * math.asin(math.sqrt(a))


def segment_grades(points: Sequence[tuple], height) -> list:
    """Estimated grade (percent, absolute) for each segment of a way, or None when unknown.
    points: [(lat, lon), ...]; height(lat, lon) -> metres (NaN for no data)."""
    n = len(points)
    if n < 2:
        return []
    cum = [0.0]
    for (a, b), (c, d) in zip(points, points[1:]):
        cum.append(cum[-1] + _haversine(a, b, c, d))
    total = cum[-1]
    if total < MIN_WAY_M:
        return [None] * (n - 1)
    z = np.array([height(lat, lon) for lat, lon in points], dtype=float)
    if np.isnan(z).any():
        good = ~np.isnan(z)
        if good.sum() < 2:
            return [None] * (n - 1)
        z = np.interp(cum, np.array(cum)[good], z[good])
    grid = np.arange(0.0, total + SPACING_M, SPACING_M)
    zg = np.interp(grid, cum, z)
    k = max(1, int(SMOOTH_HALF_M / SPACING_M))
    padded = np.pad(zg, k, mode="edge")
    zs = np.convolve(padded, np.ones(2 * k + 1) / (2 * k + 1), mode="valid")
    w = max(1, int(GRADE_HALF_M / SPACING_M))
    out = []
    for i in range(n - 1):
        mid = (cum[i] + cum[i + 1]) / 2
        j = min(len(grid) - 1, max(0, int(round(mid / SPACING_M))))
        lo, hi = max(0, j - w), min(len(grid) - 1, j + w)
        run = (hi - lo) * SPACING_M
        out.append(None if run < MIN_WAY_M else round(abs(zs[hi] - zs[lo]) / run * 100, 1))
    return out
