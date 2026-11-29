"""Check the NumPy transformers against the PyTorch reference (Run 156).

Run with any Python that has torch, transformers and sentence-transformers
(not needed at run time, only for this check):

    HF_HUB_OFFLINE=1 python pipeline/scripts/check_neural_models.py

Prints the largest difference per model and the time per text. Exits 1 if
any output differs by more than 1e-4.
"""

from __future__ import annotations

import os
import sys
import time

os.environ.setdefault("HF_HUB_OFFLINE", "1")
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

import numpy as np  # noqa: E402

from talkitout_pipeline import neural  # noqa: E402

TEXTS = [
    "How do I prepare for a backend internship interview?",
    "The deadline is too short, we need two more weeks.",
    "Looking for teammates for a hackathon this weekend!",
    "मुझे इस प्रोजेक्ट में मदद चाहिए",
    "yaar ye assignment bahut mushkil hai, koi help karo",
    "You are an idiot and nobody wants you here.",
    "Thanks everyone, this was really helpful 🙏",
    "",
]


def main() -> int:
    worst = 0.0
    from sentence_transformers import SentenceTransformer

    for name in [neural.DEFAULT_ENCODER, "sentence-transformers/all-MiniLM-L6-v2"]:
        folder = neural.find_model(name)
        if folder is None:
            print(f"{name}: not downloaded, skipped")
            continue
        mine = neural.SentenceEncoder(folder)
        started = time.perf_counter()
        ours = mine.encode(TEXTS)
        took = (time.perf_counter() - started) / len(TEXTS)
        ref = SentenceTransformer(str(folder), device="cpu").encode(
            [t if t.strip() else "." for t in TEXTS], normalize_embeddings=True
        )
        diff = float(np.abs(ours - ref).max())
        cos = float((ours * ref).sum(1).min())
        worst = max(worst, diff)
        print(f"{name}: max |diff| {diff:.2e}, min cosine {cos:.6f}, {took * 1000:.1f} ms/text")

    import torch
    from transformers import AutoModelForSequenceClassification, AutoTokenizer

    folder = neural.find_model(neural.DEFAULT_TOXICITY)
    if folder is None:
        print("toxicity model not downloaded, skipped")
    else:
        mine = neural.SequenceClassifier(folder)
        started = time.perf_counter()
        ours = mine.predict(TEXTS)
        took = (time.perf_counter() - started) / len(TEXTS)
        tok = AutoTokenizer.from_pretrained(str(folder))
        model = AutoModelForSequenceClassification.from_pretrained(str(folder)).eval()
        with torch.no_grad():
            batch = tok([t if t.strip() else "." for t in TEXTS], padding=True, truncation=True, max_length=256, return_tensors="pt")
            ref = torch.sigmoid(model(**batch).logits).numpy()
        ours_arr = np.array([[row[label] for label in mine.labels] for row in ours])
        diff = float(np.abs(ours_arr - ref).max())
        worst = max(worst, diff)
        print(f"{neural.DEFAULT_TOXICITY}: max |diff| {diff:.2e}, {took * 1000:.1f} ms/text")
        for text, row in zip(TEXTS, ours):
            top = max(row, key=row.get)
            print(f"   {row['toxic']:.3f} toxic, top {top} {row[top]:.3f}  <- {text[:40]!r}")

    ok = worst < 1e-4
    print("OK" if ok else "MISMATCH")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
