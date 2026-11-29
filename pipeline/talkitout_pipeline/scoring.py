"""Deterministic, documented scoring — explicitly NOT model confidence.

The backend requires a score and label on every successful result
(contract §3). The method here is a fixed, testable heuristic, not a
calibrated probability, and relevance stays advisory (contract §3):
low relevance never hides or rejects a message. The method and its
limits are documented in README.md; thresholds are provisional and
tracked in LOGS.md Open Decisions (D3/D18).

intent_preservation_score
    1.0, minus penalties: 0.25 if the rewrite is under 40% of the
    original's UTF-16 length (possible content loss), 0.2 per digit
    sequence present in the original but absent from the rewrite
    (capped at 0.4). A whole number from 0 to 20 also counts as present
    when the rewrite spells it out ("3" -> "three"); small models often
    do, and the number is not lost. Clamped to [0, 1], rounded to 2 decimals.

Since Run 156, when the multilingual MiniLM encoder is on the machine,
both scores also use sentence embeddings (cosine similarity): the intent
score loses up to 0.4 as the rewrite's meaning drifts from the original
(cosine 0.6 or more: no loss; 0.3 or less: the full 0.4), and relevance
is the larger of the word overlap below and the agenda similarity mapped
from cosine 0.12..0.40 to 0..1. The pipeline version then ends in
"+neural", so the backend can tell the methods apart.

relevance_score
    The fraction of the group agenda's content-word stems that appear in
    the rewrite (bag-of-words overlap). Filler words ("the", "and",
    "making", ...) are ignored, and words are reduced to a crude stem so
    "improvements" matches "improve" and "dashboards" matches
    "dashboard". Label: >= 0.50 relevant, >= 0.15 borderline, else
    off_topic. Uncalibrated by design: a message that is on topic but
    shares no words with the agenda still scores 0 (advisory only).
"""

from __future__ import annotations

import re
from typing import Callable

from .text_utils import utf16_length

# --- Neural meaning (Run 156) ------------------------------------------------
# Sentence embeddings from the multilingual MiniLM encoder (``neural``),
# when its files are on the machine. Without them every score below falls
# back to the heuristics alone, and the pipeline version says which ran.

_encoder_override: Callable[[], object | None] | None = None


def _encoder():
    if _encoder_override is not None:
        return _encoder_override()
    try:
        from . import neural

        return neural.sentence_encoder()
    except Exception:  # missing numpy/tokenizers: heuristics only
        return None


def semantic_similarity(a: str, b: str) -> float | None:
    """Cosine similarity of the two texts' embeddings, or None."""
    encoder = _encoder()
    if encoder is None or not a.strip() or not b.strip():
        return None
    vectors = encoder.encode([a, b])
    return float(vectors[0] @ vectors[1])


def scoring_method() -> str:
    return "neural" if _encoder() is not None else "heuristic"


def version_tag(version: str) -> str:
    """The configured pipeline version, plus "+neural" when embeddings ran."""
    return f"{version}+neural" if scoring_method() == "neural" else version


def _ramp(value: float, low: float, high: float) -> float:
    return max(0.0, min(1.0, (value - low) / (high - low)))

_DIGITS_RE = re.compile(r"\d+")
_WORD_RE = re.compile(r"[a-z0-9']+")

# Negation detection: contractions ending in n't plus common words.
_NEGATION_RE = re.compile(
    r"\b\w*n't\b|\b(not|no|never|none|nothing|nobody|neither|nor|cannot|"
    r"without|refuse|deny|stop)\b",
    re.IGNORECASE,
)


def has_negation(text: str) -> bool:
    return _NEGATION_RE.search(text) is not None


def digit_sequences(text: str) -> set[str]:
    return set(_DIGITS_RE.findall(text))


_NUMBER_WORDS = (
    "zero one two three four five six seven eight nine ten eleven twelve "
    "thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty"
).split()


def missing_numbers(original: str, rewrite: str) -> set[str]:
    """Digit sequences of the original that the rewrite lost.

    A number 0-20 written out as a word in the rewrite still counts as
    kept. Leading zeros, larger numbers, ordinals and dates must stay
    exactly as digits.
    """
    lost = digit_sequences(original) - digit_sequences(rewrite)
    words = set(_WORD_RE.findall(rewrite.lower()))
    return {
        d
        for d in lost
        if not (d == str(int(d)) and int(d) <= 20 and _NUMBER_WORDS[int(d)] in words)
    }


#: Cosine similarity below which a rewrite has drifted from the original's
#: meaning (Run 156 calibration: faithful softenings scored 0.49-0.86,
#: rewrites that dropped the complaint 0.09-0.28).
MEANING_LOW, MEANING_HIGH = 0.3, 0.6


def intent_preservation_score(original: str, rewrite: str) -> float:
    score = 1.0
    if utf16_length(rewrite) < 0.4 * utf16_length(original):
        score -= 0.25
    lost = missing_numbers(original, rewrite)
    score -= min(0.4, 0.2 * len(lost))
    similarity = semantic_similarity(original, rewrite)
    if similarity is not None:
        # Up to 0.4 off as the meaning drifts (none above MEANING_HIGH).
        score -= 0.4 * (1.0 - _ramp(similarity, MEANING_LOW, MEANING_HIGH))
    return round(max(0.0, min(1.0, score)), 2)


_STOPWORDS = frozenset(
    "a an and are as at be by for from in into is it its of on or our the "
    "their this to we with about all any new more make making made get".split()
)
_SUFFIXES = ("ments", "ment", "ations", "ation", "ings", "ing", "ions", "ion",
             "ers", "er", "ies", "ed", "ly", "s")


def stem(word: str) -> str:
    """Crude suffix stripping; deterministic, no dependency."""
    w = word.lower().strip("'")
    for suffix in _SUFFIXES:
        if w.endswith(suffix) and len(w) - len(suffix) >= 3 and not w.endswith("ss"):
            w = w[: -len(suffix)] + ("y" if suffix == "ies" else "")
            break
    if len(w) >= 5 and w.endswith("e"):
        w = w[:-1]
    return w


def _content_stems(text: str) -> set[str]:
    return {stem(w) for w in _WORD_RE.findall(text.lower()) if w not in _STOPWORDS}


#: Agenda similarity mapped to 0..1 between these cosines (Run 156
#: calibration: on-topic messages 0.2-0.5, off-topic -0.1-0.19).
RELEVANCE_LOW, RELEVANCE_HIGH = 0.12, 0.40


def relevance(original: str, agenda: str) -> tuple[float, str]:
    """Returns (score, label). Advisory only — see module docstring."""
    agenda_words = _content_stems(agenda)
    rewrite_words = _content_stems(original)
    if not agenda_words:
        # An empty agenda carries no signal; do not guess off_topic.
        return 0.5, "borderline"
    overlap = len(agenda_words & rewrite_words) / len(agenda_words)
    # Meaning, not just shared words: "can we cache the weekly numbers?"
    # is about "Dashboard improvements" without sharing a word.
    similarity = semantic_similarity(f"A team discussion about {agenda.strip().lower()}.", original)
    if similarity is not None:
        overlap = max(overlap, _ramp(similarity, RELEVANCE_LOW, RELEVANCE_HIGH))
    if overlap >= 0.5:
        label = "relevant"
    elif overlap >= 0.15:
        label = "borderline"
    else:
        label = "off_topic"
    return round(min(1.0, overlap), 2), label
