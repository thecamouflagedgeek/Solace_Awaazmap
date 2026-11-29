"""Live OpenStreetMap points of interest from a bounded Overpass query."""
import math
import os
from collections import OrderedDict
from time import monotonic

import httpx

SELECTORS = {
    "hospital": ('["amenity"="hospital"]', '["healthcare"="hospital"]'),
    "pharmacy": ('["amenity"="pharmacy"]',),
    "toilets": ('["amenity"="toilets"]',),
    "resting_point": ('["amenity"="bench"]', '["highway"="rest_area"]'),
    "station": ('["railway"~"^(station|halt|tram_stop)$"]', '["public_transport"="station"]'),
    "entrance": ('["entrance"]["wheelchair"~"^(yes|designated|limited)$"]',),
    "lift": ('["highway"="elevator"]',),
}
_CACHE = OrderedDict()
_CACHE_SECONDS = 120
_CACHE_LIMIT = 64


class OverpassUnavailable(Exception):
    pass


def _category(tags):
    amenity = tags.get("amenity")
    if amenity in {"hospital", "pharmacy", "toilets"}:
        return amenity
    if tags.get("healthcare") == "hospital":
        return "hospital"
    if tags.get("railway") in {"station", "halt", "tram_stop"} or tags.get("public_transport") == "station":
        return "station"
    if amenity == "bench" or tags.get("highway") == "rest_area":
        return "resting_point"
    if tags.get("highway") == "elevator":
        return "lift"
    if "entrance" in tags:
        return "entrance"
    return None


def _parse(element):
    if not isinstance(element, dict):
        return None
    tags = element.get("tags")
    if not isinstance(tags, dict):
        return None
    kind, osm_id = element.get("type"), element.get("id")
    if kind not in {"node", "way", "relation"} or type(osm_id) is not int:
        return None
    coords = element.get("center", element)
    if not isinstance(coords, dict):
        return None
    lat, lon = coords.get("lat"), coords.get("lon")
    if not all(isinstance(value, (int, float)) and math.isfinite(value) for value in (lat, lon)):
        return None
    category = _category(tags)
    if category is None:
        return None
    access = tags.get("wheelchair", "unknown")
    if access not in {"yes", "designated", "no", "limited"}:
        access = "unknown"
    name = tags.get("name") or tags.get("name:en") or tags.get("brand") or tags.get("operator")
    return {
        "id": f"{kind}-{osm_id}", "name": name if isinstance(name, str) else "",
        "category": category, "latitude": lat, "longitude": lon,
        "accessibility_status": access,
        "osm_url": f"https://www.openstreetmap.org/{kind}/{osm_id}",
        "features": [
            feature for feature, present in (
                ("ramp", tags.get("ramp") == "yes" or tags.get("ramp:wheelchair") == "yes"),
                ("lift", category == "lift" or tags.get("elevator") == "yes"),
            ) if present
        ],
    }


async def facilities(lat: float, lon: float, radius: int):
    # Approximate the query center to avoid sending unnecessary GPS precision.
    # The caller still ranks and filters by the original position.
    lat, lon = round(lat, 4), round(lon, 4)
    key = lat, lon, radius
    if key in _CACHE:
        expires, results = _CACHE[key]
        if expires > monotonic():
            _CACHE.move_to_end(key)
            return results
        del _CACHE[key]
    nearby = f"(around:{radius + 12},{lat},{lon})"
    selectors = "".join(f"nwr{selector}{nearby};" for group in SELECTORS.values() for selector in group)
    query = f"[out:json][timeout:10];({selectors});out center;"
    url = os.getenv("OSM_OVERPASS_URL", "https://ovp.dresel.systems/api-as/interpreter")
    try:
        async with httpx.AsyncClient(timeout=14) as client:
            response = await client.get(url, params={"data": query},
                                        headers={"User-Agent": "AwaazMap facilities"})
            response.raise_for_status()
            payload = response.json()
        if not isinstance(payload, dict) or payload.get("remark") or not isinstance(payload.get("elements"), list):
            raise ValueError("Incomplete Overpass response")
    except (httpx.HTTPError, ValueError) as error:
        raise OverpassUnavailable from error
    results = [facility for element in payload["elements"] if (facility := _parse(element))]
    _CACHE[key] = monotonic() + _CACHE_SECONDS, results
    if len(_CACHE) > _CACHE_LIMIT:
        _CACHE.popitem(last=False)
    return results
