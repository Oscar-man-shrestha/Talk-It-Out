"""Evaluate the neural post engine (Run 156).

    pipeline/.venv-assist/bin/python pipeline/scripts/eval_nlp_engine.py

Prints leave-one-out accuracy for each classifier, the start-up time, the
time per analysis, and the engine's answer for sample drafts.
"""

from __future__ import annotations

import os
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from talkitout_pipeline import neural, nlp_engine  # noqa: E402

SAMPLES = [
    ("Looking for teammates for a hackathon this weekend", "We need a designer and a backend developer for an AI project. Anyone interested?"),
    ("My Flutter build fails on iOS", "Getting a CocoaPods error after upgrading, tried everything"),
    ("Is 4 LPA okay for a fresher in Pune?", ""),
    ("Free notes for DBMS", "Sharing my handwritten notes, hope they help"),
    ("Manager is useless", "I am so fed up, this guy cancels every 1:1 and blames us for everything"),
    ("", "Kal se exam hai aur kuch padha nahi, bahut tension ho rahi hai"),
    ("", "people like you should not be allowed to speak here"),
    ("", "tum log kisi kaam ke nahi ho, nikal jao yahan se"),
    ("Webinar on cloud careers", "Join us Saturday 6 pm, link below"),
    ("What if canteen orders were online?", "We could skip the queue completely"),
]


def main() -> int:
    encoder = neural.sentence_encoder()
    if encoder is None:
        print("encoder not available")
        return 1
    started = time.perf_counter()
    engine = nlp_engine.Engine(encoder, neural.toxicity_classifier())
    print(f"engine trained in {time.perf_counter() - started:.2f}s")
    import json

    generated = {}
    if nlp_engine.DATA_FILE.is_file():
        generated = json.loads(nlp_engine.DATA_FILE.read_text(encoding="utf-8"))["labels"]
    for name, examples in [
        ("kind", nlp_engine.KIND_EXAMPLES),
        ("topic", nlp_engine.TOPIC_EXAMPLES),
        ("tone", nlp_engine.TONE_EXAMPLES),
    ]:
        seeds_only = nlp_engine.leave_one_out_accuracy(encoder, examples)
        extra = generated.get(name)
        with_llm = nlp_engine.leave_one_out_accuracy(encoder, examples, extra) if extra else None
        n_extra = sum(map(len, extra.values())) if extra else 0
        print(
            f"{name:6s} hand-written test set ({sum(map(len, examples.values()))} examples, {len(examples)} labels): "
            f"seeds only {seeds_only:.1%}"
            + (f", with {n_extra} LLM-written examples {with_llm:.1%}" if with_llm is not None else "")
        )
    times = []
    for title, content in SAMPLES:
        t0 = time.perf_counter()
        result = engine.analyze(title, content)
        times.append(time.perf_counter() - t0)
        tox = result["toxicity"]
        print(
            f"- {(title or content)[:44]!r:48} kind={result['kind']['id']}({result['kind']['confidence']:.2f})"
            f" topic={result['topic']['id']}({result['topic']['confidence']:.2f})"
            f" tone={result['tone']['id']}({result['tone']['confidence']:.2f})"
            f" tox={tox['score']:.2f}/{tox['flag']} sem={tox['semantic']:.2f}"
        )
    print(f"analysis: {sum(times) / len(times) * 1000:.0f} ms average (first call includes warm-up)")
    sim = engine.similar(
        "How do I center a div in CSS?",
        [("a", "Aligning an element in the middle of the page with CSS"), ("b", "Best laptop for coding"), ("c", "Flexbox vs grid for layouts")],
    )
    print("similar:", sim)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
