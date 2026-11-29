"""Neural networks for the NLP pipeline (Run 156), in plain NumPy.

A from-scratch forward pass of BERT-style transformers, loaded from model
files already on this machine (Hugging Face cache layout: ``config.json``,
``model.safetensors``, ``tokenizer.json``). It needs only ``numpy`` and
``tokenizers``, both present in the worker's and the assist service's
environments, so there is no PyTorch, no GPU and no network at run time.

Two model shapes are supported:

``SentenceEncoder``
    Sentence embeddings (mean pooling over tokens, L2-normalised), as
    sentence-transformers computes them. Default model:
    ``paraphrase-multilingual-MiniLM-L12-v2`` (12 layers, 384 dimensions,
    50+ languages), so English examples also match Hindi or Hinglish text.

``SequenceClassifier``
    ``BertForSequenceClassification`` heads (pooler + linear), with sigmoid
    outputs for multi-label models. Default: ``minuva/MiniLMv2-toxic-jigsaw``
    (6 layers; toxic, severe_toxic, obscene, threat, insult, identity_hate).

Each block follows the BERT paper: embeddings (word + position + token
type) and LayerNorm, then per layer multi-head self-attention with a
padding mask, residual + LayerNorm, a GELU feed-forward layer, residual +
LayerNorm. ``scripts/check_neural_models.py`` compares the outputs with
the reference PyTorch implementations (they agree to about 1e-6).

Privacy: texts are never logged or stored here.
"""

from __future__ import annotations

import json
import logging
import os
import struct
import threading
from pathlib import Path
from typing import Iterable, Iterator, Sequence

import numpy as np

log = logging.getLogger("talkitout.neural")

DEFAULT_ENCODER = "sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2"
DEFAULT_TOXICITY = "minuva/MiniLMv2-toxic-jigsaw"


class ModelUnavailable(RuntimeError):
    """The model files are missing or of an unsupported kind."""


# --- Weights ------------------------------------------------------------------

_DTYPES = {"F32": np.float32, "F16": np.float16, "I64": np.int64, "I32": np.int32}


def read_safetensors(path: Path) -> dict[str, np.ndarray]:
    """Tensors from a ``.safetensors`` file, memory-mapped (not copied).

    The format is an 8-byte little-endian header length, a JSON header
    (name -> dtype, shape, byte offsets) and the raw tensor bytes.
    """
    path = Path(path)
    with path.open("rb") as handle:
        (header_len,) = struct.unpack("<Q", handle.read(8))
        header = json.loads(handle.read(header_len))
    raw = np.memmap(path, dtype=np.uint8, mode="r")
    base = 8 + header_len
    tensors: dict[str, np.ndarray] = {}
    for name, info in header.items():
        if name == "__metadata__":
            continue
        dtype = _DTYPES.get(info["dtype"])
        if dtype is None:
            continue
        start, end = info["data_offsets"]
        tensors[name] = raw[base + start : base + end].view(dtype).reshape(info["shape"])
    return tensors


def find_model(name: str) -> Path | None:
    """The local folder for a model: a path, or a Hugging Face cache entry."""
    direct = Path(name).expanduser()
    if (direct / "config.json").is_file():
        return direct
    hub = os.environ.get("HF_HUB_CACHE") or os.path.join(
        os.environ.get("HF_HOME", os.path.expanduser("~/.cache/huggingface")), "hub"
    )
    repo = Path(hub) / ("models--" + name.replace("/", "--"))
    snapshots = repo / "snapshots"
    ref = repo / "refs" / "main"
    candidates: list[Path] = []
    if ref.is_file():
        candidates.append(snapshots / ref.read_text().strip())
    if snapshots.is_dir():
        candidates.extend(sorted(p for p in snapshots.iterdir() if p.is_dir()))
    for folder in candidates:
        if (folder / "config.json").is_file() and (folder / "model.safetensors").exists():
            return folder
    return None


# --- Building blocks ------------------------------------------------------------

def layer_norm(x: np.ndarray, gamma: np.ndarray, beta: np.ndarray, eps: float) -> np.ndarray:
    mean = x.mean(-1, keepdims=True)
    centred = x - mean
    var = (centred * centred).mean(-1, keepdims=True)
    return centred / np.sqrt(var + eps) * gamma + beta


def erf(x: np.ndarray) -> np.ndarray:
    """Vectorised error function (Abramowitz and Stegun 7.1.26, |error| < 1.5e-7)."""
    sign = np.sign(x)
    a = np.abs(x)
    t = 1.0 / (1.0 + 0.3275911 * a)
    poly = ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t
    return sign * (1.0 - poly * np.exp(-a * a))


def gelu(x: np.ndarray) -> np.ndarray:
    """The exact (erf) GELU that BERT uses."""
    return 0.5 * x * (1.0 + erf(x * np.float32(0.7071067811865476)))


def softmax(x: np.ndarray, axis: int = -1) -> np.ndarray:
    shifted = x - x.max(axis=axis, keepdims=True)
    np.exp(shifted, out=shifted)
    shifted /= shifted.sum(axis=axis, keepdims=True)
    return shifted


class _Block:
    __slots__ = ("qkv_w", "qkv_b", "out_w", "out_b", "ln1", "up_w", "up_b", "down_w", "down_b", "ln2")


# --- The transformer ------------------------------------------------------------

class BertEncoder:
    """A BERT encoder (the shared trunk of both model shapes)."""

    def __init__(self, folder: Path):
        from tokenizers import Tokenizer  # small, compiled; present in both environments

        self.folder = Path(folder)
        config = json.loads((self.folder / "config.json").read_text())
        if config.get("model_type") != "bert":
            raise ModelUnavailable("unsupported_model")
        if config.get("hidden_act", "gelu") != "gelu":
            raise ModelUnavailable("unsupported_activation")
        if config.get("position_embedding_type", "absolute") != "absolute":
            raise ModelUnavailable("unsupported_positions")
        self.config = config
        self.hidden = int(config["hidden_size"])
        self.heads = int(config["num_attention_heads"])
        self.eps = float(config.get("layer_norm_eps", 1e-12))

        weights = read_safetensors(self.folder / "model.safetensors")
        prefix = "bert." if "bert.embeddings.word_embeddings.weight" in weights else ""
        self._weights = weights
        self._prefix = prefix

        def get(name: str) -> np.ndarray:
            for key in (prefix + name, prefix + name.replace(".weight", ".gamma").replace(".bias", ".beta")):
                if key in weights:
                    return np.asarray(weights[key], dtype=np.float32)
            raise ModelUnavailable("missing_weight")

        def linear(name: str) -> tuple[np.ndarray, np.ndarray]:
            # PyTorch stores [out, in]; keep [in, out] so x @ W works.
            return np.ascontiguousarray(get(name + ".weight").T), get(name + ".bias")

        # The word table stays memory-mapped: only the rows used are read.
        self.word = weights[prefix + "embeddings.word_embeddings.weight"]
        self.position = get("embeddings.position_embeddings.weight")
        self.token_type = get("embeddings.token_type_embeddings.weight")[0]
        self.embed_norm = (get("embeddings.LayerNorm.weight"), get("embeddings.LayerNorm.bias"))
        self.blocks: list[_Block] = []
        for i in range(int(config["num_hidden_layers"])):
            p = f"encoder.layer.{i}."
            block = _Block()
            q_w, q_b = linear(p + "attention.self.query")
            k_w, k_b = linear(p + "attention.self.key")
            v_w, v_b = linear(p + "attention.self.value")
            # One matrix multiply for queries, keys and values together.
            block.qkv_w = np.ascontiguousarray(np.concatenate([q_w, k_w, v_w], axis=1))
            block.qkv_b = np.concatenate([q_b, k_b, v_b])
            block.out_w, block.out_b = linear(p + "attention.output.dense")
            block.ln1 = (get(p + "attention.output.LayerNorm.weight"), get(p + "attention.output.LayerNorm.bias"))
            block.up_w, block.up_b = linear(p + "intermediate.dense")
            block.down_w, block.down_b = linear(p + "output.dense")
            block.ln2 = (get(p + "output.LayerNorm.weight"), get(p + "output.LayerNorm.bias"))
            self.blocks.append(block)
        self._linear = linear

        max_len = int(config.get("max_position_embeddings", 512))
        sbert = self.folder / "sentence_bert_config.json"
        if sbert.is_file():
            max_len = min(max_len, int(json.loads(sbert.read_text()).get("max_seq_length", max_len)))
        self.max_tokens = min(max_len, 256)
        self.tokenizer = Tokenizer.from_file(str(self.folder / "tokenizer.json"))
        self.tokenizer.enable_truncation(max_length=self.max_tokens)
        self.tokenizer.no_padding()

    def _batches(self, texts: Sequence[str], batch_size: int) -> Iterator[tuple[list[int], np.ndarray, np.ndarray]]:
        encodings = self.tokenizer.encode_batch([t if t.strip() else "." for t in texts])
        # Similar lengths together, so little padding is computed.
        order = sorted(range(len(encodings)), key=lambda i: len(encodings[i].ids))
        for start in range(0, len(order), batch_size):
            chunk = order[start : start + batch_size]
            width = max(len(encodings[i].ids) for i in chunk)
            ids = np.zeros((len(chunk), width), dtype=np.int64)
            mask = np.zeros((len(chunk), width), dtype=np.float32)
            for row, i in enumerate(chunk):
                tokens = encodings[i].ids
                ids[row, : len(tokens)] = tokens
                mask[row, : len(tokens)] = 1.0
            yield chunk, ids, mask

    def forward(self, ids: np.ndarray, mask: np.ndarray) -> np.ndarray:
        """Token states, shape (batch, tokens, hidden)."""
        batch, width = ids.shape
        hidden, heads = self.hidden, self.heads
        head_dim = hidden // heads
        x = np.asarray(self.word[ids.reshape(-1)], dtype=np.float32).reshape(batch, width, hidden)
        x = x + self.position[:width] + self.token_type
        x = layer_norm(x, *self.embed_norm, self.eps)
        # Padding gets a large negative score so attention ignores it.
        pad = ((1.0 - mask) * np.float32(-1e9))[:, None, None, :]
        scale = np.float32(1.0 / np.sqrt(head_dim))
        for block in self.blocks:
            qkv = x @ block.qkv_w + block.qkv_b
            q, k, v = np.split(qkv, 3, axis=-1)
            q = q.reshape(batch, width, heads, head_dim).transpose(0, 2, 1, 3)
            k = k.reshape(batch, width, heads, head_dim).transpose(0, 2, 3, 1)
            v = v.reshape(batch, width, heads, head_dim).transpose(0, 2, 1, 3)
            attention = softmax((q @ k) * scale + pad)
            context = (attention @ v).transpose(0, 2, 1, 3).reshape(batch, width, hidden)
            x = layer_norm(x + context @ block.out_w + block.out_b, *block.ln1, self.eps)
            inner = gelu(x @ block.up_w + block.up_b)
            x = layer_norm(x + inner @ block.down_w + block.down_b, *block.ln2, self.eps)
        return x


class SentenceEncoder(BertEncoder):
    """Sentence embeddings: mean of the token states, L2-normalised."""

    @property
    def dimensions(self) -> int:
        return self.hidden

    def encode(self, texts: Iterable[str], batch_size: int = 32) -> np.ndarray:
        items = list(texts)
        out = np.zeros((len(items), self.hidden), dtype=np.float32)
        if not items:
            return out
        for chunk, ids, mask in self._batches(items, batch_size):
            states = self.forward(ids, mask)
            summed = (states * mask[..., None]).sum(axis=1)
            out[chunk] = summed / np.maximum(mask.sum(axis=1, keepdims=True), 1e-9)
        out /= np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-12)
        return out


class SequenceClassifier(BertEncoder):
    """A fine-tuned classification head on the [CLS] token."""

    def __init__(self, folder: Path):
        super().__init__(folder)
        labels = self.config.get("id2label") or {}
        self.labels = [labels[str(i)] for i in range(len(labels))]
        self.multi_label = self.config.get("problem_type") == "multi_label_classification"
        self.pool_w, self.pool_b = self._linear("pooler.dense")
        head_w = self._weights.get("classifier.weight")
        head_b = self._weights.get("classifier.bias")
        if head_w is None or head_b is None or head_w.shape[0] != len(self.labels):
            raise ModelUnavailable("missing_head")
        self.head_w = np.ascontiguousarray(np.asarray(head_w, dtype=np.float32).T)
        self.head_b = np.asarray(head_b, dtype=np.float32)

    def predict(self, texts: Iterable[str], batch_size: int = 16) -> list[dict[str, float]]:
        items = list(texts)
        out: list[dict[str, float]] = [{} for _ in items]
        for chunk, ids, mask in self._batches(items, batch_size):
            states = self.forward(ids, mask)
            pooled = np.tanh(states[:, 0] @ self.pool_w + self.pool_b)
            logits = pooled @ self.head_w + self.head_b
            if self.multi_label:
                probs = 1.0 / (1.0 + np.exp(-logits))
            else:
                probs = softmax(logits)
            for row, i in enumerate(chunk):
                out[i] = {label: float(probs[row, j]) for j, label in enumerate(self.labels)}
        return out


# --- Shared, lazily loaded models --------------------------------------------------

_lock = threading.Lock()
_loaded: dict[str, object] = {}
_failed: set[str] = set()


def neural_enabled() -> bool:
    return os.environ.get("TALKITOUT_NEURAL", "1") not in {"0", "false", "off"}


def _load(kind: type, name: str):
    if not neural_enabled():
        return None
    key = f"{kind.__name__}:{name}"
    with _lock:
        if key in _loaded:
            return _loaded[key]
        if key in _failed:
            return None
        folder = find_model(name)
        try:
            if folder is None:
                raise ModelUnavailable("not_downloaded")
            model = kind(folder)
        except (ModelUnavailable, OSError, ValueError, KeyError, ImportError) as exc:
            _failed.add(key)
            log.warning("neural model %s unavailable: %s", name, getattr(exc, "args", [type(exc).__name__])[0] if exc.args else type(exc).__name__)
            return None
        _loaded[key] = model
        log.info("neural model %s loaded", name)
        return model


def sentence_encoder() -> SentenceEncoder | None:
    """The shared multilingual sentence encoder, or None when it is missing."""
    return _load(SentenceEncoder, os.environ.get("TALKITOUT_ENCODER", DEFAULT_ENCODER))


def toxicity_classifier() -> SequenceClassifier | None:
    """The shared toxicity classifier, or None when it is missing."""
    return _load(SequenceClassifier, os.environ.get("TALKITOUT_TOXICITY_MODEL", DEFAULT_TOXICITY))
