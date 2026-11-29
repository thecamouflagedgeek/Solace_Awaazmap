import pytest
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker

from database import Base
from models.facility import Facility
from models.landmark import Landmark
from models.transport import TransportStop
from services import destination_service as ds
from services import place_search


@pytest.fixture
def db():
    engine = create_engine("sqlite://")
    Base.metadata.create_all(engine)
    s = sessionmaker(bind=engine)()
    s.add_all([
        Landmark(landmark_id="a", name="Dadar", category="station", latitude=19.018, longitude=72.843, aliases=["दादर"]),
        Landmark(landmark_id="b", name="Dadar Book House", category="shop", latitude=19.019, longitude=72.842, aliases=[]),
        Landmark(landmark_id="c", name="Borivali Fort", category="historic", latitude=19.23, longitude=72.85, aliases=[]),
        Facility(name="City Hospital", category="hospital", latitude=19.02, longitude=72.84, accessibility_status="yes"),
        Facility(name="Far Hospital", category="hospital", latitude=19.30, longitude=72.90, accessibility_status="yes"),
        TransportStop(stop_id="S1", name="Dadar", latitude=19.018, longitude=72.843, accessibility_status="unknown",
                      source="osm", mode="train", tags={}),
        TransportStop(stop_id="S2", name="Dadar Bus", latitude=19.0185, longitude=72.8435, accessibility_status="yes",
                      source="osm", mode="bus", tags={"bench": "yes"}),
    ])
    s.commit()
    yield s
    s.close()


def test_search_finds_by_name_alias_and_prefers_the_nearest(db):
    names = [p["name"] for p in place_search.search_candidates(db, "dadar", 19.0, 72.84)]
    assert names[0] in ("Dadar", "Dadar Book House") and "Borivali Fort" not in names
    assert place_search.search_candidates(db, "दादर", 19.0, 72.84)[0]["name"] == "Dadar"   # Devanagari alias
    assert place_search.search_candidates(db, "fort", 19.0, 72.84)[0]["name"] == "Borivali Fort"


def test_percent_and_underscore_are_plain_text_not_wildcards(db):
    from services import landmark_service
    for text in ("%", "_"):
        candidates = place_search.search_candidates(db, text, 19.0, 72.84)
        assert landmark_service.search_landmarks(text, candidates, 5) == [], text


def test_radius_queries_only_return_nearby_rows(db):
    near = [f["name"] for f in place_search.facilities_near(db, 19.02, 72.84, 3000)]
    assert near == ["City Hospital"]
    assert {s["mode"] for s in place_search.stops_near(db, 19.018, 72.843, 500)} == {"train", "bus"}
    assert [s["mode"] for s in place_search.stops_near(db, 19.018, 72.843, 500, modes=("bus",))] == ["bus"]


def test_destination_prefers_the_named_station_and_mode(db):
    stops = place_search.stops_near(db, 19.0, 72.84, 10_000)
    r = ds.resolve("Dadar station", 19.0, 72.84, [], [], None, 3, stops=stops)
    assert r["interpreted_category"] == "station"
    assert r["candidates"][0]["name"] == "Dadar" and r["candidates"][0]["mode"] == "train"
    bus = ds.resolve("bus stop", 19.0, 72.84, [], [], None, 3, stops=stops)
    assert {c["mode"] for c in bus["candidates"]} == {"bus"}


def test_unrelated_text_returns_no_wrong_place(db):
    lm = place_search.search_candidates(db, "hakka mama", 19.0, 72.84)
    r = ds.resolve("hakka mama", 19.0, 72.84, [], lm, None, 3)
    assert r["candidates"] == []


def test_a_tiny_name_inside_gibberish_does_not_match(db):
    """'qqxzqw' once matched a place called 'W' because the name was contained in the text."""
    from services import landmark_service
    tiny = [{"landmark_id": "w", "name": "W", "aliases": [], "category": "shop", "latitude": 19.0, "longitude": 72.8,
             "accessibility_status": "unknown"}]
    assert landmark_service.search_landmarks("qqxzqw", tiny) == []
    assert landmark_service.search_landmarks("qqxzqwzz", tiny) == []
    phrase = [{"landmark_id": "b", "name": "Bandra", "aliases": [], "category": "station", "latitude": 19.0,
               "longitude": 72.8, "accessibility_status": "unknown"}]
    assert landmark_service.search_landmarks("take me to bandra station", phrase)      # long names still match phrases
    assert landmark_service.search_landmarks("band", phrase)                           # prefixes still match
