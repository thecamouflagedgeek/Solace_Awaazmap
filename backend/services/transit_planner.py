"""Public transport journey planner over train, metro, monorail, bus and ferry lines.

There are no timetables, so ride time is estimated from distance and mode (never from schedules).
Accessibility is part of the cost: for step-free or wheelchair users a station with no step-free
access is not used to board, alight or change; one with no information costs extra minutes.
"""
import gzip
import heapq
import json
import math
from pathlib import Path
from typing import Optional

import numpy as np

import config
from services import gis_service as gis

BOARD_WAIT_MIN = {"train": 6.0, "metro": 5.0, "monorail": 8.0, "bus": 10.0, "ferry": 15.0, "tram": 8.0}
RIDE_KMH = {"train": 36.0, "metro": 32.0, "monorail": 28.0, "bus": 14.0, "ferry": 14.0, "tram": 12.0}
FAST_TRAIN_KMH = 50.0
DWELL_MIN = 0.7
TRANSFER_EXTRA_MIN = 2.0
WALK_DETOUR = 1.3
ACCESS_LIMIT_M = {"train": 2500, "metro": 2500, "monorail": 2500, "ferry": 2500, "tram": 1500, "bus": 1000}
LEVEL_PENALTY_MIN = {"reported": 0.0, "limited": 6.0, "unknown": 10.0}
BLOCKED_PENALTY_MIN = 60.0
BUS_ACCESS_EXTRA_MIN = 15.0        # low-floor buses are not guaranteed
FOOT_BEFORE, FOOT_AFTER = -1, -2   # on foot before any ride / after at least one ride

VARIANTS = {
    "best": {"modes": None, "access": True, "change_penalty": 0.0},
    "fastest": {"modes": None, "access": False, "change_penalty": 0.0},
    "no_train": {"modes": {"metro", "monorail", "bus", "ferry", "tram"}, "access": True, "change_penalty": 0.0},
    "no_bus": {"modes": {"train", "metro", "monorail", "ferry", "tram"}, "access": True, "change_penalty": 0.0},
    "fewest_changes": {"modes": None, "access": True, "change_penalty": 18.0},
}


def walk_speed_m_per_min(req: dict) -> float:
    if req.get("wheelchair_accessible"):
        return config.WALK_SPEED_MPS["wheelchair"] * 60
    if req.get("limited_walking"):
        return config.WALK_SPEED_MPS["limited_walking"] * 60
    return config.WALK_SPEED_MPS["default"] * 60


def needs_step_free(req: dict) -> bool:
    return bool(req.get("step_free") or req.get("wheelchair_accessible"))


class TransitNetwork:
    def __init__(self, data: dict):
        self.stations = data["stations"]
        self.lines = data["lines"]
        self._linked_stops = {
            station["stop_id"]: station for station in self.stations if station.get("stop_id")
        }
        n = len(self.stations)
        self.lat = np.array([s["lat"] for s in self.stations])
        self.lon = np.array([s["lon"] for s in self.stations])
        self.key_ids, self.key_names = {}, []
        for ln in self.lines:
            if ln["key"] not in self.key_ids:
                self.key_ids[ln["key"]] = len(self.key_names)
                self.key_names.append(ln["key"])
            ln["kid"] = self.key_ids[ln["key"]]
        self.key_mode = {ln["kid"]: ln["mode"] for ln in self.lines}
        self.rides = [[] for _ in range(n)]        # station -> [(neighbour, kid, minutes)]
        self.lines_at = [set() for _ in range(n)]  # station -> {kid}
        best = {}
        for ln in self.lines:
            fast = "fast" in ln["key"] and ln["mode"] == "train"
            speed = FAST_TRAIN_KMH if fast else RIDE_KMH[ln["mode"]]
            seq = ln["stations"]
            for a, b in zip(seq, seq[1:]):
                dist = gis.haversine_m(self.lat[a], self.lon[a], self.lat[b], self.lon[b]) * 1.1
                minutes = max(1.0, dist / 1000 / speed * 60)
                for u, v in ((a, b), (b, a)):
                    k = (u, v, ln["kid"])
                    if k not in best or minutes < best[k]:
                        best[k] = minutes
            for s in seq:
                self.lines_at[s].add(ln["kid"])
        for (u, v, kid), minutes in best.items():
            self.rides[u].append((v, kid, minutes))

    @classmethod
    def load(cls, path: Optional[Path] = None) -> Optional["TransitNetwork"]:
        if path is None:
            local = config.MUMBAI_DIR / "transit.json.gz"
            path = local if local.exists() else config.BASE_DIR / "data" / "seed" / "transit.json.gz"
        path = Path(path)
        if not path.exists():
            return None
        with gzip.open(path, "rt", encoding="utf-8") as f:
            return cls(json.load(f))

    @staticmethod
    def _public_stop(station: dict) -> dict:
        return {
            "stop_id": f"osm-transit-{station['id']}", "name": station["name"],
            "latitude": station["lat"], "longitude": station["lon"],
            "mode": station["mode"], "source": "osm",
            "accessibility_status": station["status"],
            "tags": {"elevator": "yes"} if "lift" in station["features"] else {},
        }

    def public_stop_by_id(self, stop_id: str) -> Optional[dict]:
        if not stop_id.startswith("osm-transit-"):
            station = self._linked_stops.get(stop_id)
            return self._public_stop(station) if station is not None else None
        index = stop_id.removeprefix("osm-transit-")
        if not index.isdecimal() or len(index) > 8:
            return None
        index = int(index)
        return self._public_stop(self.stations[index]) if index < len(self.stations) else None

    def public_stops_near(self, lat: float, lon: float, radius_m: float, mode=None) -> list:
        distances = self.distance_m(lat, lon)
        return [self._public_stop(self.stations[index])
                for index in np.flatnonzero(distances <= radius_m)
                if mode is None or self.stations[index]["mode"] == mode]

    # ---- helpers -----------------------------------------------------------------------
    def distance_m(self, lat: float, lon: float) -> np.ndarray:
        dy = np.radians(self.lat - lat)
        dx = np.radians(self.lon - lon) * math.cos(math.radians(lat))
        return np.hypot(dy, dx) * 6371000.0

    def candidates(self, lat: float, lon: float, modes, per_mode: int = 5) -> list:
        """Nearest stations of each mode within walking range: [(station_id, metres)]."""
        d = self.distance_m(lat, lon)
        out = []
        for mode, limit in ACCESS_LIMIT_M.items():
            if modes is not None and mode not in modes:
                continue
            idx = [i for i in np.argsort(d) if self.stations[i]["mode"] == mode and d[i] <= limit]
            out += [(int(i), float(d[i])) for i in idx[:per_mode]]
        return out

    def station_cost(self, sid: int, req: dict, variant: dict, allow_blocked: bool):
        """(extra minutes, blocked) for using a station to board, alight or change."""
        if not variant["access"] or not needs_step_free(req):
            return 0.0, False
        st = self.stations[sid]
        level = st["level"]
        extra = BUS_ACCESS_EXTRA_MIN if (st["mode"] == "bus" and req.get("wheelchair_accessible")) else 0.0
        if level == "not_accessible":
            return (BLOCKED_PENALTY_MIN + extra, False) if allow_blocked else (0.0, True)
        return LEVEL_PENALTY_MIN.get(level, 10.0) + extra, False

    # ---- search --------------------------------------------------------------------------
    def plan(self, origin: tuple, destination: tuple, req: dict, variant_id: str = "best",
             allow_blocked: bool = False, start_m: Optional[dict] = None, end_m: Optional[dict] = None,
             transfer_m: Optional[dict] = None) -> Optional[dict]:
        """start_m / end_m: real walking metres to/from stations (station -> metres); transfer_m: real
        metres between nearby stations ((a, b) -> metres, or None when there is no usable walk)."""
        variant = VARIANTS[variant_id]
        modes = variant["modes"]
        speed = walk_speed_m_per_min(req)
        transfer_m = transfer_m or {}
        if start_m is None:
            starts = self.candidates(*origin, modes)
        else:
            starts = [(sid, d) for sid, d in start_m.items() if modes is None or self.stations[sid]["mode"] in modes]
        if end_m is None:
            ends = {sid: d for sid, d in self.candidates(*destination, modes)}
        else:
            ends = {sid: d for sid, d in end_m.items() if modes is None or self.stations[sid]["mode"] in modes}
        if not starts or not ends:
            return None
        walk_min = lambda m: m * WALK_DETOUR / speed
        INF = float("inf")
        dist = {}
        prev = {}
        heap = []
        counter = 0
        for sid, d in starts:
            state = (sid, FOOT_BEFORE)
            c = walk_min(d)
            if c < dist.get(state, INF):
                dist[state] = c
                prev[state] = ("start", d)
                heapq.heappush(heap, (c, counter, state))
                counter += 1
        best_end, best_cost = None, INF
        while heap:
            cost, _, state = heapq.heappop(heap)
            if cost > dist.get(state, INF) or cost >= best_cost:
                continue
            sid, kind = state
            if kind == FOOT_AFTER and sid in ends:
                total = cost + walk_min(ends[sid])
                if total < best_cost:
                    best_cost, best_end = total, (state, ends[sid])
            if kind in (FOOT_BEFORE, FOOT_AFTER):
                extra, blocked = self.station_cost(sid, req, variant, allow_blocked)
                if not blocked:
                    for kid in self.lines_at[sid]:
                        if modes is not None and self.key_mode[kid] not in modes:
                            continue
                        mode = self.key_mode[kid]
                        c = cost + BOARD_WAIT_MIN[mode] + extra + variant["change_penalty"]
                        ns = (sid, kid)
                        if c < dist.get(ns, INF):
                            dist[ns] = c
                            prev[ns] = ("board", state)
                            heapq.heappush(heap, (c, counter, ns)); counter += 1
                for nid, d in self.stations[sid]["walk"]:
                    if modes is not None and self.stations[nid]["mode"] not in modes:
                        continue
                    d = transfer_m.get((sid, nid), d)
                    if d is None:
                        continue
                    c = cost + walk_min(d) + TRANSFER_EXTRA_MIN
                    ns = (nid, kind)
                    if c < dist.get(ns, INF):
                        dist[ns] = c
                        prev[ns] = ("walk", state, d)
                        heapq.heappush(heap, (c, counter, ns)); counter += 1
            else:
                for nid, kid, minutes in self.rides[sid]:
                    if kid != kind:
                        continue
                    c = cost + minutes + DWELL_MIN
                    ns = (nid, kid)
                    if c < dist.get(ns, INF):
                        dist[ns] = c
                        prev[ns] = ("ride", state, minutes)
                        heapq.heappush(heap, (c, counter, ns)); counter += 1
                extra, blocked = self.station_cost(sid, req, variant, allow_blocked)
                if not blocked:
                    ns = (sid, FOOT_AFTER)
                    c = cost + extra
                    if c < dist.get(ns, INF):
                        dist[ns] = c
                        prev[ns] = ("alight", state)
                        heapq.heappush(heap, (c, counter, ns)); counter += 1
        if best_end is None:
            return None
        return self._legs(prev, best_end, best_cost, variant_id, origin, destination, speed)

    def _legs(self, prev, best_end, score, variant_id, origin, destination, speed) -> dict:
        end_state, end_walk_m = best_end
        chain = []
        state = end_state
        while True:
            chain.append(state)
            step = prev[state]
            if step[0] == "start":
                start_walk_m = step[1]
                break
            state = step[1]
        chain.reverse()
        legs = [{"type": "walk", "role": "access", "to": chain[0][0], "meters": round(start_walk_m)}]
        ride = None
        for state in chain[1:]:
            step = prev[state]
            sid, kind = state
            if step[0] in ("board", "ride"):
                if step[0] == "board":
                    ride = {"type": "ride", "kid": kind, "mode": self.key_mode[kind], "stations": [sid], "minutes": 0.0}
                else:
                    ride["stations"].append(sid)
                    ride["minutes"] += step[2] + DWELL_MIN
            elif step[0] == "alight" and ride:
                ride["minutes"] += 0.0
                legs.append(self._finish_ride(ride))
                ride = None
            elif step[0] == "walk":
                legs.append({"type": "walk", "role": "transfer", "from": step[1][0], "to": sid, "meters": round(step[2])})
        legs.append({"type": "walk", "role": "egress", "from": chain[-1][0], "meters": round(end_walk_m)})
        # real (unpenalised) minutes
        total = 0.0
        for leg in legs:
            if leg["type"] == "walk":
                leg["minutes"] = round(leg["meters"] * WALK_DETOUR / speed, 1)
                if leg["role"] == "transfer":
                    leg["minutes"] = round(leg["minutes"] + TRANSFER_EXTRA_MIN, 1)
            else:
                leg["minutes"] = round(leg["minutes"], 1)
            total += leg["minutes"]
        return {"variant": variant_id, "score": round(score, 1), "minutes": round(total, 1), "legs": legs}

    def _finish_ride(self, ride) -> dict:
        kid = ride["kid"]
        ride["wait_minutes"] = BOARD_WAIT_MIN[ride["mode"]]
        ride["minutes"] += BOARD_WAIT_MIN[ride["mode"]]
        first, last = ride["stations"][0], ride["stations"][-1]
        ride["from"], ride["to"] = first, last
        ride["line_key"] = self.key_names[kid]
        ride["towards"] = None
        for ln in self.lines:
            if ln["kid"] != kid:
                continue
            seq = ln["stations"]
            if first in seq and last in seq and seq.index(first) < seq.index(last):
                ride["towards"] = ln["to"] or self.stations[seq[-1]]["name"]
                ride["line_name"] = (ln["name"] or ln["key"]).split(":")[0].strip()
                ride["ref"] = ln["ref"]
                ride["operator"] = ln["operator"]
                break
        if ride["towards"] is None:       # same service listed only in the opposite direction
            for ln in self.lines:
                if ln["kid"] == kid:
                    ride["line_name"] = (ln["name"] or ln["key"]).split(":")[0].strip()
                    ride["ref"], ride["operator"] = ln["ref"], ln["operator"]
                    ride["towards"] = self.stations[last]["name"]
                    break
        return ride

    def journeys(self, origin: tuple, destination: tuple, req: dict, limit: int = 4,
                 start_m: Optional[dict] = None, end_m: Optional[dict] = None, transfer_check=None) -> list:
        """Several distinct journeys, each labelled with why it is offered.
        transfer_check(a, b) -> real walking metres between two stations or None; planning repeats
        until every change it relies on has been checked."""
        found, seen = [], set()
        needs = needs_step_free(req)
        transfer_m = {}

        def solve(vid, allow_blocked=False):
            plan = None
            for _ in range(4):
                plan = self.plan(origin, destination, req, vid, allow_blocked, start_m, end_m, transfer_m)
                if plan is None or transfer_check is None:
                    break
                fresh = [(leg["from"], leg["to"]) for leg in plan["legs"]
                         if leg["type"] == "walk" and leg["role"] == "transfer" and (leg["from"], leg["to"]) not in transfer_m]
                if not fresh:
                    break
                for a, b in fresh:
                    transfer_m[(a, b)] = transfer_m[(b, a)] = transfer_check(a, b)
            return plan

        for vid in ("best", "fastest", "no_train", "no_bus", "fewest_changes"):
            if vid == "fastest" and not needs:
                continue    # identical to "best" when nothing is constrained
            plan = solve(vid)
            relaxed = False
            if plan is None and needs and VARIANTS[vid]["access"]:
                plan = solve(vid, allow_blocked=True)   # last resort, flagged
                relaxed = plan is not None
            if plan is None:
                continue
            rides = [leg for leg in plan["legs"] if leg["type"] == "ride"]
            signature = tuple((leg["line_key"], leg["from"], leg["to"]) for leg in rides)
            if not rides or signature in seen:
                continue
            seen.add(signature)
            plan["relaxed_access"] = relaxed
            found.append(plan)
            if len(found) >= limit:
                break
        return found
