"""The NumPy transformer (Run 156), checked without any downloaded model.

A tiny random BERT is written to a temporary folder (safetensors weights,
a word-level tokenizer) and run through ``neural``; the result is compared
with a slow, plainly written reference forward pass.
"""

from __future__ import annotations

import json
import math
import struct

import numpy as np
import pytest

from talkitout_pipeline import neural

tokenizers = pytest.importorskip("tokenizers")

HIDDEN, HEADS, LAYERS, INNER = 16, 4, 2, 32
VOCAB = ["[PAD]", "[UNK]", "[CLS]", "[SEP]", "hello", "world", "the", "deadline", "is", "short", "we", "need", "time"]


def _write_safetensors(path, tensors: dict[str, np.ndarray]) -> None:
    header, blobs, offset = {}, [], 0
    for name, array in tensors.items():
        data = np.ascontiguousarray(array, dtype=np.float32).tobytes()
        header[name] = {"dtype": "F32", "shape": list(array.shape), "data_offsets": [offset, offset + len(data)]}
        blobs.append(data)
        offset += len(data)
    raw = json.dumps(header).encode()
    raw += b" " * (-len(raw) % 8)
    with open(path, "wb") as handle:
        handle.write(struct.pack("<Q", len(raw)))
        handle.write(raw)
        for blob in blobs:
            handle.write(blob)


def _tiny_model(folder, classifier: bool = False) -> dict[str, np.ndarray]:
    rng = np.random.default_rng(7)
    w = lambda *shape: rng.normal(0, 0.3, shape).astype(np.float32)  # noqa: E731
    prefix = "bert." if classifier else ""
    t = {
        prefix + "embeddings.word_embeddings.weight": w(len(VOCAB), HIDDEN),
        prefix + "embeddings.position_embeddings.weight": w(32, HIDDEN),
        prefix + "embeddings.token_type_embeddings.weight": w(2, HIDDEN),
        prefix + "embeddings.LayerNorm.weight": 1 + w(HIDDEN),
        prefix + "embeddings.LayerNorm.bias": w(HIDDEN),
    }
    for i in range(LAYERS):
        p = f"{prefix}encoder.layer.{i}."
        for name, (o, n) in {
            "attention.self.query": (HIDDEN, HIDDEN),
            "attention.self.key": (HIDDEN, HIDDEN),
            "attention.self.value": (HIDDEN, HIDDEN),
            "attention.output.dense": (HIDDEN, HIDDEN),
            "intermediate.dense": (INNER, HIDDEN),
            "output.dense": (HIDDEN, INNER),
        }.items():
            t[p + name + ".weight"] = w(o, n)
            t[p + name + ".bias"] = w(o)
        for norm in ("attention.output.LayerNorm", "output.LayerNorm"):
            t[p + norm + ".weight"] = 1 + w(HIDDEN)
            t[p + norm + ".bias"] = w(HIDDEN)
    config = {
        "model_type": "bert", "hidden_act": "gelu", "hidden_size": HIDDEN, "num_attention_heads": HEADS,
        "num_hidden_layers": LAYERS, "intermediate_size": INNER, "layer_norm_eps": 1e-12,
        "max_position_embeddings": 32, "vocab_size": len(VOCAB),
    }
    if classifier:
        t["bert.pooler.dense.weight"] = w(HIDDEN, HIDDEN)
        t["bert.pooler.dense.bias"] = w(HIDDEN)
        t["classifier.weight"] = w(2, HIDDEN)
        t["classifier.bias"] = w(2)
        config.update({"id2label": {"0": "toxic", "1": "insult"}, "problem_type": "multi_label_classification"})
    _write_safetensors(folder / "model.safetensors", t)
    (folder / "config.json").write_text(json.dumps(config))
    from tokenizers import Tokenizer, models, pre_tokenizers, processors

    tok = Tokenizer(models.WordLevel({v: i for i, v in enumerate(VOCAB)}, unk_token="[UNK]"))
    tok.pre_tokenizer = pre_tokenizers.Whitespace()
    tok.post_processor = processors.TemplateProcessing(single="[CLS] $A [SEP]", special_tokens=[("[CLS]", 2), ("[SEP]", 3)])
    tok.save(str(folder / "tokenizer.json"))
    return t


def _reference(t: dict[str, np.ndarray], ids: list[int], prefix: str = "") -> np.ndarray:
    """Token by token, the way the BERT paper describes it."""
    g = lambda k: t[prefix + k].astype(np.float64)  # noqa: E731

    def norm(x, name):
        mu, var = x.mean(), x.var()
        return (x - mu) / math.sqrt(var + 1e-12) * g(name + ".weight") + g(name + ".bias")

    def gelu(x):
        return np.array([0.5 * v * (1 + math.erf(v / math.sqrt(2))) for v in x])

    states = [norm(g("embeddings.word_embeddings.weight")[tid] + g("embeddings.position_embeddings.weight")[pos]
                   + g("embeddings.token_type_embeddings.weight")[0], "embeddings.LayerNorm")
              for pos, tid in enumerate(ids)]
    head = HIDDEN // HEADS
    for i in range(LAYERS):
        p = f"encoder.layer.{i}."
        lin = lambda x, n: g(p + n + ".weight") @ x + g(p + n + ".bias")  # noqa: E731
        q = [lin(s, "attention.self.query") for s in states]
        k = [lin(s, "attention.self.key") for s in states]
        v = [lin(s, "attention.self.value") for s in states]
        out = []
        for a in range(len(states)):
            ctx = np.zeros(HIDDEN)
            for h in range(HEADS):
                sl = slice(h * head, (h + 1) * head)
                scores = np.array([q[a][sl] @ k[b][sl] / math.sqrt(head) for b in range(len(states))])
                weights = np.exp(scores - scores.max())
                weights /= weights.sum()
                ctx[sl] = sum(weights[b] * v[b][sl] for b in range(len(states)))
            x = norm(states[a] + lin(ctx, "attention.output.dense"), p + "attention.output.LayerNorm")
            y = norm(x + lin(gelu(lin(x, "intermediate.dense")), "output.dense"), p + "output.LayerNorm")
            out.append(y)
        states = out
    return np.array(states)


def test_erf_and_gelu_match_the_exact_functions():
    xs = np.linspace(-5, 5, 201).astype(np.float32)
    assert np.abs(neural.erf(xs) - np.array([math.erf(x) for x in xs])).max() < 5e-7  # float32
    assert np.abs(neural.gelu(xs) - np.array([0.5 * x * (1 + math.erf(x / math.sqrt(2))) for x in xs])).max() < 1e-6


def test_safetensors_round_trip(tmp_path):
    arrays = {"a": np.arange(6, dtype=np.float32).reshape(2, 3), "b": np.ones(4, dtype=np.float32)}
    _write_safetensors(tmp_path / "x.safetensors", arrays)
    back = neural.read_safetensors(tmp_path / "x.safetensors")
    assert np.array_equal(back["a"], arrays["a"]) and np.array_equal(back["b"], arrays["b"])


def test_encoder_matches_the_reference_forward_pass(tmp_path):
    weights = _tiny_model(tmp_path)
    model = neural.SentenceEncoder(tmp_path)
    texts = ["the deadline is short", "we need time", "hello world"]
    ours = model.encode(texts)
    for text, row in zip(texts, ours):
        ids = model.tokenizer.encode(text).ids
        ref = _reference(weights, ids).mean(axis=0)
        ref /= np.linalg.norm(ref)
        assert np.abs(row - ref).max() < 1e-5
    # Padding in a batch changes nothing.
    alone = model.encode(["hello world"])[0]
    assert np.abs(alone - ours[2]).max() < 1e-5


def test_classifier_head_uses_cls_pooler_and_sigmoid(tmp_path):
    weights = _tiny_model(tmp_path, classifier=True)
    model = neural.SequenceClassifier(tmp_path)
    assert model.labels == ["toxic", "insult"] and model.multi_label
    out = model.predict(["the deadline is short"])[0]
    ids = model.tokenizer.encode("the deadline is short").ids
    cls = _reference(weights, ids, prefix="bert.")[0]
    pooled = np.tanh(weights["bert.pooler.dense.weight"] @ cls + weights["bert.pooler.dense.bias"])
    logits = weights["classifier.weight"] @ pooled + weights["classifier.bias"]
    expected = 1 / (1 + np.exp(-logits))
    assert abs(out["toxic"] - expected[0]) < 1e-5 and abs(out["insult"] - expected[1]) < 1e-5


def test_missing_models_are_reported_not_raised(monkeypatch, tmp_path):
    monkeypatch.setenv("HF_HUB_CACHE", str(tmp_path))
    monkeypatch.setenv("TALKITOUT_ENCODER", "nobody/missing-model")
    neural._loaded.clear()
    neural._failed.clear()
    assert neural.sentence_encoder() is None
    monkeypatch.setenv("TALKITOUT_NEURAL", "0")
    assert neural.toxicity_classifier() is None
