"""Neural meaning in the group rewrite pipeline (Run 156), with a fake
encoder (texts sharing words are close), so no model is needed."""

from __future__ import annotations

import re
import zlib

import numpy as np
import pytest

from talkitout_pipeline import scoring
from talkitout_pipeline.errors import OutputValidationError

from .test_rewrite import make_service


class WordEncoder:
    def encode(self, texts):
        texts = list(texts)
        out = np.zeros((len(texts), 4096), dtype=np.float32)
        for i, text in enumerate(texts):
            for word in re.findall(r"[a-z0-9]+", text.lower()):
                if len(word) > 2:
                    out[i, zlib.crc32(word.encode()) % 4096] += 1.0
            out[i, 0] += 1e-3
        return out / np.linalg.norm(out, axis=1, keepdims=True)


@pytest.fixture()
def neural(monkeypatch):
    encoder = WordEncoder()
    monkeypatch.setattr(scoring, "_encoder_override", lambda: encoder)
    return encoder


def test_without_the_encoder_scores_are_the_heuristics():
    assert scoring.scoring_method() == "heuristic"
    assert scoring.version_tag("talkitout-pipeline 0.7.0") == "talkitout-pipeline 0.7.0"
    assert scoring.relevance("can we cache the weekly numbers", "Dashboard improvements") == (0.0, "off_topic")


def test_version_says_when_embeddings_ran(neural):
    assert scoring.version_tag("talkitout-pipeline 0.7.0") == "talkitout-pipeline 0.7.0+neural"


def test_intent_score_drops_as_meaning_drifts(neural):
    kept = scoring.intent_preservation_score(
        "the deadline for the release is too short for the team",
        "I am worried the deadline for the release is too short for the team",
    )
    drifted = scoring.intent_preservation_score(
        "bob keeps taking credit for my work on the release",
        "team communication could be improved going forward",
    )
    assert kept == 1.0
    assert drifted <= 0.6


def test_relevance_uses_meaning_as_well_as_words(neural):
    score, label = scoring.relevance(
        "team discussion about dashboard charts loading slowly", "Dashboard improvements"
    )
    assert label == "relevant" and score >= 0.5


def test_a_rewrite_that_drops_the_complaint_gets_one_correction(neural):
    original = "Bob keeps taking credit for my work in every review meeting"
    erased = "Team communication could be improved."
    faithful = "I feel Bob keeps taking credit for my work in review meetings."
    service, adapter = make_service([erased, faithful])
    outcome = service.rewrite(original, "Sprint retro")
    assert outcome.rewritten_text == faithful
    assert len(adapter.calls) == 2
    correction = adapter.calls[1]["messages"][-1]["content"]
    assert "complaint" in correction


def test_a_rewrite_that_keeps_drifting_is_an_honest_error(neural):
    service, _ = make_service(["Team communication could be improved."])
    with pytest.raises(OutputValidationError) as err:
        service.rewrite("Bob keeps taking credit for my work in every review meeting", "Sprint retro")
    assert err.value.code == "intent_not_preserved"


def test_short_originals_are_exempt(neural):
    # Four words: a calm rewrite may share none of them.
    service, _ = make_service(["Could someone please look into this issue?"])
    outcome = service.rewrite("fix the bug now!!!", "Sprint retro")
    assert outcome.rewritten_text == "Could someone please look into this issue?"
