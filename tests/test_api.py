"""
Unit tests — no Vertex AI / GCP calls. All external deps are mocked.

Run locally with:
    ENVIRONMENT=local GCP_PROJECT_ID=test-project VECTOR_BACKEND=chroma \
    CHROMA_PERSIST_DIR=/tmp/chroma-ci pytest tests/ -v
"""
from unittest.mock import MagicMock, patch

import pytest
from fastapi.testclient import TestClient

# Patch heavy deps before the app module is imported
@pytest.fixture(autouse=True, scope="session")
def mock_external():
    with (
        patch("langchain_google_vertexai.VertexAIEmbeddings", MagicMock()),
        patch("langchain_google_vertexai.ChatVertexAI", MagicMock()),
        patch("langchain_community.vectorstores.Chroma", MagicMock()),
    ):
        yield


@pytest.fixture(scope="session")
def client(mock_external):
    from app.main import app
    return TestClient(app)


def test_health(client):
    resp = client.get("/health")
    assert resp.status_code == 200
    body = resp.json()
    assert body["status"] == "ok"
    assert "vector_backend" in body
    assert "environment" in body


def test_ingest_text_missing_body(client):
    resp = client.post("/ingest/text", json={})
    assert resp.status_code == 422


def test_query_missing_body(client):
    resp = client.post("/query", json={})
    assert resp.status_code == 422


def test_ingest_pdf_wrong_extension(client):
    resp = client.post(
        "/ingest/pdf",
        files={"file": ("notes.txt", b"hello", "text/plain")},
    )
    assert resp.status_code == 400
    assert "pdf" in resp.json()["detail"].lower()


def test_ingest_text_calls_ingestion(client):
    with patch("app.main.ingest_text", return_value=3) as mock_ingest:
        resp = client.post(
            "/ingest/text",
            json={"text": "LangChain is great", "source_name": "demo"},
        )
    assert resp.status_code == 200
    body = resp.json()
    assert body["chunks_created"] == 3
    assert body["source_name"] == "demo"
    mock_ingest.assert_called_once()


def test_query_calls_rag_chain(client):
    mock_result = {
        "answer": "LangChain is a framework.",
        "sources": [{"content": "LangChain is great", "source": "demo"}],
    }
    with patch("app.main.answer_question", return_value=mock_result):
        resp = client.post("/query", json={"question": "What is LangChain?"})
    assert resp.status_code == 200
    body = resp.json()
    assert body["answer"] == "LangChain is a framework."
    assert len(body["sources"]) == 1
