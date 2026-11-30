import pytest
from fastapi.testclient import TestClient

from services.intent_service import interpret

PAGE_COMMANDS = [
    # English
    ("open settings", "settings"), ("go to settings", "settings"), ("settings", "settings"),
    ("show my profile", "profile"), ("my account", "profile"),
    ("emergency contacts", "contacts"), ("add emergency contact", "contacts"), ("open my contacts", "contacts"),
    ("open journey sharing", "journeys"), ("show my journeys", "journeys"),
    ("nearby facilities", "facilities"), ("public transport", "transport"),
    ("talk to assistant", "assistant"), ("open Awaaz AI", "assistant"), ("open the chatbot", "assistant"),
    ("go to the home page", "home"), ("take me home", "home"), ("show map", "destination"), ("go back", "back"),
    # Hindi
    ("सेटिंग्स खोलो", "settings"), ("आपातकालीन संपर्क दिखाओ", "contacts"), ("मेरी प्रोफ़ाइल खोलो", "profile"),
    ("होम पेज", "home"), ("सार्वजनिक परिवहन खोलो", "transport"), ("पीछे जाओ", "back"),
    # Marathi
    ("सेटिंग्ज उघडा", "settings"), ("आपत्कालीन संपर्क उघडा", "contacts"), ("माझे प्रोफाइल उघडा", "profile"),
    ("सार्वजनिक वाहतूक उघडा", "transport"), ("मागे जा", "back"),
]


@pytest.mark.parametrize("text,page", PAGE_COMMANDS)
def test_page_commands_open_the_right_page(text, page):
    result = interpret(text)
    assert result.intent.value == "open_page" and result.page == page, (text, result)


@pytest.mark.parametrize("text,destination", [
    ("go to Contact Road", "Contact Road"),
    ("take me to Home Depot", "Home Depot"),
    ("navigate to Settings Cafe", "Settings Cafe"),
    ("take me to Profile Street", "Profile Street"),
])
def test_places_that_contain_a_page_word_are_still_destinations(text, destination):
    result = interpret(text)
    assert result.intent.value == "navigate" and result.destination == destination, (text, result)


@pytest.mark.parametrize("text,intent", [
    ("find the nearest pharmacy", "find_facility"),
    ("call my mother", "call_contact"),
    ("share my location with Asha", "share_journey"),
    ("medical id", "medical_id"),
    ("stop navigation", "stop_navigation"),
    ("sos", "emergency_sos"),
    ("blah blah nonsense", "unknown"),
])
def test_existing_commands_are_unchanged(text, intent):
    assert interpret(text).intent.value == intent


def test_interpret_endpoint_returns_the_page():
    from main import app
    with TestClient(app) as c:
        r = c.post("/api/voice/interpret", json={"transcript": "open settings", "language": "en-IN"})
        assert r.status_code == 200
        assert r.json()["intent"] == "open_page" and r.json()["page"] == "settings"
