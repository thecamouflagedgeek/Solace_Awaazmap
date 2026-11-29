from types import SimpleNamespace

import httpx
from fastapi.testclient import TestClient

from integrations import groq
from main import app
from services.auth_service import current_user

client = TestClient(app)


def test_chat_auth_consent_and_history(monkeypatch):
    async def answer(messages, language):
        assert messages == [{"role": "user", "content": "Where do I apply for UDID?"}]
        assert language == "hi-IN"
        return {"answer": "Use the official UDID portal.", "sources": [], "web_researched": True}

    monkeypatch.setattr(groq, "answer", answer)
    payload = {"messages": [{"role": "user", "content": "Where do I apply for UDID?"}],
               "language": "hi-IN", "consent": True}
    assert client.post("/api/assistant/chat", json=payload).status_code == 401
    app.dependency_overrides[current_user] = lambda: SimpleNamespace(id=990011)
    try:
        assert client.post("/api/assistant/chat", json={**payload, "consent": 1}).status_code == 422
        assert client.post("/api/assistant/chat", json={
            **payload, "messages": [{"role": "assistant", "content": "Bad turn"}],
        }).status_code == 422
        response = client.post("/api/assistant/chat", json=payload)
        assert response.status_code == 200
        assert response.headers["Cache-Control"] == "no-store"
        assert response.json()["answer"] == "Use the official UDID portal."
    finally:
        del app.dependency_overrides[current_user]


def test_search_failure_falls_back_with_explicit_research_status(monkeypatch):
    calls = []

    async def complete(client, key, messages, *, search):
        calls.append(search)
        if search:
            raise httpx.ReadTimeout("Search timed out")
        assert "Live search failed" in messages[0]["content"]
        return {"content": "**General guidance**", "annotations": [{"url": "https://example.org"}]}

    monkeypatch.setenv("GROQ_API_KEY", "test-key")
    monkeypatch.setattr(groq, "_complete", complete)
    import asyncio
    result = asyncio.run(groq.answer([{"role": "user", "content": "Who can apply?"}], "en-IN"))
    assert calls == [True, False]
    assert result["answer"] == "General guidance"
    assert result["web_researched"] is False
    assert result["sources"] == []


def test_sources_accept_https_citations_only():
    links = groq._source_links({"annotations": [
        {"url_citation": {"url": "https://depwd.gov.in", "title": "DEPwD"}},
        {"url": "https://depwd.gov.in"},
        {"url": "javascript:alert(1)"},
        {"url": "https://official.gov.in@invalid.example"},
    ]})
    assert links == [{"url": "https://depwd.gov.in", "title": "DEPwD"}]


def test_plain_answer_preserves_indic_letters_and_removes_special_characters():
    answer = "## UDID 🚆✈️\n\n* [Apply here](https://example.org/apply) ¹\nमराठी अर्ज ₹५०!\nहिंदी में आवेदन। 〖1〗"
    assert groq._plain_answer(answer) == "UDID\n\nApply here 1\nमराठी अर्ज ५०\nहिंदी में आवेदन"
