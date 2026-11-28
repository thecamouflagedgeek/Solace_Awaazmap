import pytest
from services import destination_service as ds

FACS = [
    {"id": 1, "name": "Near Hospital", "category": "hospital", "latitude": 19.0550, "longitude": 72.8410, "accessibility_status": "unknown"},
    {"id": 2, "name": "Inaccessible Hospital", "category": "hospital", "latitude": 19.0545, "longitude": 72.8407, "accessibility_status": "no"},
    {"id": 3, "name": "Chemist", "category": "pharmacy", "latitude": 19.0546, "longitude": 72.8408, "accessibility_status": "yes"},
]
LMS = [{"landmark_id": "x", "name": "Bandra", "aliases": [], "category": "station", "latitude": 19.0544, "longitude": 72.8406, "accessibility_status": "unknown"},
       {"landmark_id": "y", "name": "New Riyaz Restaurant", "aliases": [], "category": "restaurant", "latitude": 19.0540, "longitude": 72.8400, "accessibility_status": "unknown"}]


@pytest.mark.parametrize("text,cat", [
    ("Take me to the hospital", "hospital"),
    ("Mujhe hospital jaana hai", "hospital"),
    ("मुझे अस्पताल जाना है", "hospital"),
    ("मला रुग्णालयात जायचं आहे", "hospital"),
    ("Find the nearest pharmacy", "pharmacy"),
    ("नजदीकी मेडिकल स्टोर कहाँ है", "pharmacy"),
    ("Mala station la jaycha aahe", "station"),
    ("मला स्थानक पाहिजे", "station"),
    ("Station ke paas wheelchair accessible ramp hai kya", "station"),
])
def test_category_detection(text, cat):
    assert ds.detect_category(text) == cat


def test_restaurant_is_not_a_rest_point():
    assert ds.detect_category("New Riyaz Restaurant") != "resting_point"


def test_wheelchair_user_never_sent_to_inaccessible_hospital():
    r = ds.resolve("take me to the hospital", 19.0544, 72.8406, FACS, LMS, {"wheelchair_accessible": True})
    names = [c["name"] for c in r["candidates"]]
    assert "Inaccessible Hospital" not in names and "Near Hospital" in names


def test_without_constraint_nearest_first():
    r = ds.resolve("hospital", 19.0544, 72.8406, FACS, LMS, None)
    assert r["candidates"][0]["name"] == "Inaccessible Hospital"


def test_station_and_name_alias_in_devanagari():
    assert ds.resolve("station", 19.05, 72.84, FACS, LMS)["candidates"][0]["name"] == "Bandra"
    r = ds.resolve("वांद्रे", 19.05, 72.84, FACS, [dict(l, category="other") for l in LMS])
    assert r["candidates"] and r["candidates"][0]["name"] == "Bandra"
