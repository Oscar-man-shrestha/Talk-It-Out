"""Tests run without the neural models (Run 156), as CI does: the scores
and checks stay the deterministic heuristics unless a test opts in."""

import pytest


@pytest.fixture(autouse=True)
def _no_neural_models(monkeypatch):
    monkeypatch.setenv("TALKITOUT_NEURAL", "0")
