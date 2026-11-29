"""Write training examples for the post classifiers with the local LLM (Run 156).

Knowledge distillation: the large, slow model (qwen2.5:3b through Ollama)
writes many varied examples per label once; the small, fast classifier in
``nlp_engine`` learns from them and answers in milliseconds.

    pipeline/.venv-assist/bin/python pipeline/scripts/generate_training_data.py

Writes ``talkitout_pipeline/data/post_labels.json``. Cleaning:
  - exact and near duplicates are removed (cosine >= 0.92);
  - an example is dropped when its embedding sits clearly closer to another
    label's hand-written prototype than to its own (likely mislabelled).
The hand-written examples in ``nlp_engine`` are never part of this file,
so they stay an honest test set.
"""

from __future__ import annotations

import json
import os
import sys
import time
import urllib.request

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

import numpy as np  # noqa: E402

from talkitout_pipeline import neural, nlp_engine  # noqa: E402

ENDPOINT = os.environ.get("MODEL_ENDPOINT", "http://127.0.0.1:11434/v1/chat/completions")
MODEL = os.environ.get("MODEL_ID", "qwen2.5:3b")
OUT = os.path.join(os.path.dirname(__file__), "..", "talkitout_pipeline", "data", "post_labels.json")

DESCRIPTIONS = {
    "kind": {
        "doubt": "a conceptual question asking to understand or choose something (how, why, which is better, what is the difference)",
        "help": "asking for help with a concrete problem that is broken or stuck right now (an error, a crash, a failing setup, an urgent fix)",
        "collab": "looking for people to team up with: teammates, co-founders, study partners, project members",
        "work": "a job, internship, referral, freelance gig or hiring post",
        "resource": "sharing something useful: notes, links, courses, tools, roadmaps, articles",
        "feedback": "asking others to review or critique the author's own work: resume, portfolio, app, idea, pitch",
        "event": "announcing an event with a time or place: webinar, workshop, meetup, fest, contest, session",
        "idea": "proposing a new idea, feature or product concept (what if, we should build, startup idea)",
        "discussion": "an open opinion question or conversation starter for everyone, not a specific problem",
    },
    "topic": {
        "ai_ml": "artificial intelligence, machine learning, deep learning, data science, LLMs",
        "career": "jobs, internships, interviews, resumes, placements, career choices",
        "academics": "exams, grades, CGPA, professors, assignments, semesters, entrance exams",
        "projects": "personal or college projects, hackathons, GitHub, open source, portfolios of work",
        "startups": "starting a company, founders, funding, investors, MVPs, pricing",
        "design": "UI, UX, Figma, visual design, typography, design careers",
        "engineering": "programming, backend, frontend, databases, system design, DevOps, debugging code",
        "campus": "college life: hostels, canteen, clubs, fests, seniors and juniors, campus facilities",
        "wellbeing": "stress, anxiety, burnout, motivation, loneliness, sleep, mental health",
        "compensation": "salary, stipend, pay, raises, bonuses, equity, offers compared by money",
        "leadership": "managing or leading people, managers, mentoring, team leads",
        "workplace_policy": "company rules and HR policies: leave, work from home, notice period, attendance, office timings",
        "culture": "team or company culture, values, politics, inclusion, trust",
        "safety": "harassment, speaking up, retaliation, misconduct, feeling unsafe at work or college",
    },
    "tone": {
        "neutral": "calm and matter-of-fact",
        "positive": "happy, grateful, excited or celebrating",
        "frustrated": "annoyed, angry or fed up (but not abusive)",
        "anxious": "worried, scared, nervous or overwhelmed",
    },
}

PROMPT = """Write {n} different short posts that students or young professionals in India might write on a community app.
Every post must clearly be: {label} = {description}.
Vary them: different subjects, lengths (5 to 30 words), questions and statements, formal and casual.
About one in five should be in Hinglish (Hindi words in Latin letters). Do not number them.
Return JSON: {{"posts": ["...", "..."]}}"""


def ask(prompt: str, temperature: float) -> list[str]:
    body = json.dumps({
        "model": MODEL,
        "messages": [{"role": "user", "content": prompt}],
        "temperature": temperature,
        "max_tokens": 1400,
        "response_format": {"type": "json_object"},
    }).encode()
    request = urllib.request.Request(ENDPOINT, data=body, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=180) as response:
        content = json.load(response)["choices"][0]["message"]["content"]
    try:
        posts = json.loads(content).get("posts", [])
    except (json.JSONDecodeError, AttributeError):
        return []
    return [p.strip() for p in posts if isinstance(p, str) and 3 <= len(p.split()) <= 45]


def main() -> int:
    encoder = neural.sentence_encoder()
    if encoder is None:
        print("encoder missing")
        return 1
    seeds = {"kind": nlp_engine.KIND_EXAMPLES, "topic": nlp_engine.TOPIC_EXAMPLES, "tone": nlp_engine.TONE_EXAMPLES}
    out: dict[str, dict[str, list[str]]] = {}
    for task, labels in DESCRIPTIONS.items():
        names = list(labels)
        protos = np.stack([encoder.encode(seeds[task][n]).mean(0) for n in names])
        protos /= np.linalg.norm(protos, axis=1, keepdims=True)
        out[task] = {}
        for i, name in enumerate(names):
            started = time.time()
            raw: list[str] = []
            for temperature in (0.8, 1.0):
                try:
                    raw += ask(PROMPT.format(n=25, label=name, description=labels[name]), temperature)
                except Exception as exc:  # keep going; report the count
                    print(f"  {task}/{name}: {type(exc).__name__}")
            raw = list(dict.fromkeys(raw))
            if not raw:
                out[task][name] = []
                continue
            vectors = encoder.encode(raw)
            kept: list[int] = []
            dropped_label = 0
            for j, v in enumerate(vectors):
                sims = protos @ v
                if sims.argmax() != i and sims.max() - sims[i] > 0.08:
                    dropped_label += 1
                    continue
                if any(float(vectors[k] @ v) >= 0.92 for k in kept):
                    continue
                kept.append(j)
            out[task][name] = [raw[j] for j in kept]
            print(f"{task}/{name}: {len(raw)} written, {len(kept)} kept ({dropped_label} looked mislabelled) in {time.time() - started:.0f}s", flush=True)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8") as handle:
        json.dump({"generated_by": MODEL, "note": "Run 156: written by the local LLM, cleaned by scripts/generate_training_data.py", "labels": out}, handle, ensure_ascii=False, indent=1)
    print("wrote", os.path.relpath(OUT))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
