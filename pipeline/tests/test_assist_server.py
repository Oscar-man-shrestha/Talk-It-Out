"""The assist service's JSON routes over real HTTP (Run 156)."""

from __future__ import annotations

import json
import threading
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

import pytest

from talkitout_pipeline import assist_server, nlp_engine
from talkitout_pipeline.errors import ModelError

from .test_nlp_engine import FakeEncoder, FakeToxicity


@pytest.fixture()
def server(monkeypatch, tmp_path):
    monkeypatch.setattr(nlp_engine, "DATA_FILE", tmp_path / "none.json")
    engine = nlp_engine.Engine(FakeEncoder(), FakeToxicity())
    state = {"engine": engine}
    monkeypatch.setattr(nlp_engine, "engine", lambda: state["engine"])
    monkeypatch.setattr(assist_server._Handler, "api_key", "k-test")
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), assist_server._Handler)
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    yield f"http://127.0.0.1:{httpd.server_address[1]}", state
    httpd.shutdown()


def _post(url, path, body, key="k-test", raw=None):
    data = raw if raw is not None else json.dumps(body).encode()
    req = urllib.request.Request(url + path, data=data, headers={"X-Pipeline-Key": key, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=10) as res:
            return res.status, json.load(res)
    except urllib.error.HTTPError as err:
        return err.code, json.load(err)


def test_key_is_required(server):
    url, _ = server
    status, body = _post(url, "/analyze", {"content": "hello there"}, key="wrong")
    assert status == 401 and body["error"]["code"] == "unauthorized"


def test_analyze_answers_with_the_engine(server):
    url, _ = server
    status, body = _post(url, "/analyze", {"title": "Looking for teammates", "content": "for a hackathon"})
    assert status == 200
    assert body["engine"] == "neural"
    assert {"kind", "topic", "tone", "toxicity"} <= set(body)


def test_missing_engine_is_a_503(server):
    url, state = server
    state["engine"] = None
    status, body = _post(url, "/analyze", {"content": "anything at all"})
    assert status == 503 and body["error"]["code"] == "engine_unavailable"


def test_a_busy_model_is_a_503_not_a_crash(server, monkeypatch):
    url, _ = server

    class Busy:
        def complete(self, *a, **k):
            raise ModelError("model request timed out", code="model_timeout")

    monkeypatch.setattr(assist_server._Handler, "writer", Busy())
    status, body = _post(url, "/rephrase", {"title": "help", "content": "my code fails", "style": "clear"})
    assert status == 503 and body["error"]["code"] == "model_busy"


def test_bad_json_and_empty_bodies(server):
    url, _ = server
    status, body = _post(url, "/similar", None, raw=b"{not json")
    assert status == 422 and body["error"]["code"] == "invalid_json"
    status, body = _post(url, "/analyze", {})
    assert status == 422 and body["error"]["code"] == "empty"


def test_similar_ranks_candidates(server):
    url, _ = server
    status, body = _post(
        url,
        "/similar",
        {
            "query": "backend interview preparation",
            "candidates": [{"id": "a", "text": "backend interview preparation tips"}, {"id": "b", "text": "pizza places"}],
            "threshold": 0.3,
        },
    )
    assert status == 200 and [i["id"] for i in body["items"]] == ["a"]
