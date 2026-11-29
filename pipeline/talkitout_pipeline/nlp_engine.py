"""Post understanding with neural networks (Run 156).

What it does, for a draft question (title + details):

kind, topic, tone
    Few-shot classifiers on multilingual sentence embeddings
    (``neural.SentenceEncoder``). Each label starts as a *prototype* (the
    mean embedding of its examples, as in Prototypical Networks, Snell et
    al. 2017); a softmax layer initialised from those prototypes is then
    trained by gradient descent with L2 regularisation pulling it back
    towards them. Training is full-batch and starts from fixed values, so
    the same examples always give the same model. Examples are written in
    English and Hinglish; the encoder is multilingual, so Hindi and other
    languages land near their English meaning.

toxicity
    ``MiniLMv2-toxic-jigsaw`` (6 labels) for English, plus multilingual
    similarity to abusive example sentences, which catches paraphrases and
    other languages. The result is advisory: the app warns and suggests a
    rewrite; it never strikes anyone (the backend's rules still decide
    blocks).

similar
    Cosine similarity between a draft and earlier questions, with cached
    embeddings (keyed by a hash of the text; the text itself is not kept).

Nothing here logs or stores text.
"""

from __future__ import annotations

import hashlib
import json
import threading
from collections import OrderedDict
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from . import neural

# --- Labelled examples ------------------------------------------------------------
# Short, varied, realistic. A few in Hinglish so the classifier is not
# English-only in practice.

KIND_EXAMPLES: dict[str, list[str]] = {
    "doubt": [
        "What is the difference between a process and a thread?",
        "Can someone explain how recursion actually works?",
        "Why does my professor say Python is slower than C?",
        "Which is better for a beginner, React or Flutter?",
        "How does compound interest work on an education loan?",
        "Is it necessary to learn DSA for a frontend role?",
        "What does it mean when a recruiter says the role is on hold?",
        "Any good book to understand operating systems?",
        "OOPS mein polymorphism ka matlab kya hota hai?",
        "Is GATE worth it if I want to work in industry?",
    ],
    "help": [
        "My Flutter app crashes on startup, please help",
        "Getting a null pointer exception and I can't figure out why",
        "Stuck on this SQL query for two days, need help urgently",
        "npm install fails with a permission error on my laptop",
        "My laptop won't connect to the campus wifi, any fix?",
        "Code compile nahi ho raha, koi help kar sakta hai?",
        "The API keeps returning 500 and I have no idea what is wrong",
        "Need help fixing my resume before the deadline tomorrow",
        "My model's accuracy is stuck at 50 percent, what am I doing wrong?",
        "Deployment on Render keeps failing, please help me debug",
    ],
    "collab": [
        "Looking for teammates for a hackathon this weekend",
        "Anyone want to build a side project together?",
        "Need a designer and a backend developer for our startup idea",
        "Looking for a co-founder who knows marketing",
        "Who wants to join our open source project?",
        "Hackathon ke liye team chahiye, koi interested hai?",
        "Forming a study group for the machine learning course",
        "We need two more members for the college project",
        "Let's team up for the Smart India Hackathon",
        "Searching for a partner to practise mock interviews with",
    ],
    "work": [
        "We are hiring frontend interns, stipend 20k per month",
        "Our startup has an opening for a full-time Flutter developer",
        "Referral available for SDE roles at my company, DM me",
        "Internship opportunity: data analyst, remote, apply by Friday",
        "Freelance gig: build a landing page, paid",
        "Placement drive next week for 2026 graduates",
        "Job opening for a product designer, 6 LPA",
        "Company mein openings hain, resume bhejo",
        "Looking for a part-time content writer, paid per article",
        "Hiring: backend engineer with Node.js experience",
    ],
    "resource": [
        "Sharing my notes for the operating systems exam",
        "Here is a free roadmap to learn web development",
        "Check out this playlist that explains system design clearly",
        "Free course on machine learning from a top university",
        "I made a cheat sheet for Git commands, sharing it here",
        "Useful websites to practise coding interviews",
        "DBMS ke notes share kar raha hoon, kaam aayenge",
        "A great article on writing clean code",
        "Collection of previous year question papers",
        "Open source tools every student should know about",
    ],
    "feedback": [
        "Please review my resume and tell me what to improve",
        "What do you think of my portfolio website?",
        "Roast my startup idea honestly",
        "Can you give feedback on my app's design?",
        "Rate my LinkedIn profile, be brutal",
        "Is my project good enough to show in interviews?",
        "Mera resume dekho aur batao kya galat hai",
        "Feedback needed on my pitch deck before demo day",
        "Thoughts on the UI of my new side project?",
        "Critique my cover letter please",
    ],
    "event": [
        "Join our webinar on cloud careers this Saturday at 6 pm",
        "Tech fest registrations are open now",
        "Workshop on Flutter tomorrow in the seminar hall",
        "Meetup for Python developers in Bangalore next Sunday",
        "Free bootcamp on data science starting Monday, register here",
        "Coding contest tonight at 9, prizes for the top three",
        "College fest ka event kal hai, sab aana",
        "Guest lecture by a Google engineer on Friday",
        "Live session on resume building this weekend",
        "Hackathon at our campus on 12 December, venue is the main auditorium",
    ],
    "idea": [
        "What if there was an app that matches students for group study?",
        "I have an idea for a canteen pre-order system",
        "We should build a tool that summarises lectures automatically",
        "Imagine if the library had a seat booking app",
        "Feature request: dark mode for the college portal",
        "Startup idea: second-hand textbooks marketplace for campuses",
        "Ek app banana chahiye jo attendance automatically le",
        "Proposal: a mentorship program between seniors and juniors",
        "Wouldn't it be great if exams were open book?",
        "Concept for a carpool app for office commuters",
    ],
    "discussion": [
        "Is remote work better than working from the office?",
        "What is everyone's opinion on AI replacing developers?",
        "Let's talk about burnout in tech jobs",
        "Do grades really matter after your first job?",
        "How do you all balance college and side projects?",
        "Unpopular opinion: hackathons are overrated",
        "Aap log weekends pe kya karte ho?",
        "What was your biggest lesson from your first internship?",
        "Should companies stop asking DSA questions in interviews?",
        "Share your experience of switching careers",
    ],
}

TOPIC_EXAMPLES: dict[str, list[str]] = {
    "ai_ml": [
        "How do I train a neural network on my own dataset?",
        "Best way to learn machine learning from scratch",
        "Fine-tuning a language model for customer support",
        "Computer vision project ideas for final year",
        "Is a data science career worth it?",
        "How does ChatGPT generate answers?",
        "PyTorch vs TensorFlow for research",
    ],
    "career": [
        "How do I get my first internship?",
        "Tips to crack a product company interview",
        "Should I accept this job offer or wait?",
        "How to ask a senior for a referral",
        "Switching from service company to product company",
        "Resume tips for freshers",
        "Placement season stress and preparation",
    ],
    "academics": [
        "How to prepare for semester exams in one week",
        "Is a low CGPA a problem for placements?",
        "Best way to study for GATE",
        "My professor grades unfairly, what can I do?",
        "Assignments are piling up before the exams",
        "Backlog clear karne ka best tarika kya hai?",
        "Which elective is easier in the final year?",
    ],
    "projects": [
        "Final year project ideas using IoT",
        "How to showcase projects on GitHub",
        "Looking for teammates for a hackathon project",
        "My side project got its first hundred users",
        "Open source contribution for beginners",
        "Capstone project with a real client",
        "How to finish a project instead of abandoning it",
    ],
    "startups": [
        "How do I find investors for my startup?",
        "Is it a good idea to start a company in college?",
        "Building an MVP with no money",
        "How to price a SaaS product",
        "Finding a technical co-founder",
        "Our startup is running out of runway",
        "Pitching to an incubator next month",
    ],
    "design": [
        "How to get better at UI design",
        "Figma tips for beginners",
        "Is UX design a good career in India?",
        "Choosing fonts and colours for an app",
        "Making a design portfolio without clients",
        "Wireframe vs prototype, what is the difference?",
        "Feedback on my app's visual design",
    ],
    "engineering": [
        "How to structure a backend API in Node.js",
        "Database indexing made my query fast",
        "Best way to learn system design",
        "Docker containers keep restarting",
        "Clean code practices in a large codebase",
        "Why is my React app slow?",
        "Choosing between SQL and NoSQL",
    ],
    "campus": [
        "Hostel food is terrible this semester",
        "Which clubs should a fresher join?",
        "Campus wifi is down again",
        "Tips for seniors guiding juniors",
        "College fest planning committee",
        "Library timings should be extended",
        "Canteen prices went up again",
    ],
    "wellbeing": [
        "Feeling burnt out and unmotivated lately",
        "How do you deal with exam anxiety?",
        "I feel lonely in a new city",
        "Not able to sleep because of stress",
        "Imposter syndrome at my first job",
        "Bahut stress ho raha hai, kya karun?",
        "Taking a mental health break from work",
    ],
    "compensation": [
        "Is 6 LPA a fair salary for a fresher?",
        "How to negotiate a higher stipend",
        "My company delayed our salary again",
        "Should I ask for a raise after one year?",
        "Understanding equity and ESOPs in an offer",
        "Bonus was cut without any explanation",
        "Comparing two offers with different pay",
    ],
    "leadership": [
        "How to lead a team for the first time",
        "My manager micromanages everything",
        "Becoming a tech lead without burning out",
        "How to give feedback to a team member",
        "Mentoring juniors effectively",
        "Running better team meetings",
        "Handling conflict between two teammates as a lead",
    ],
    "workplace_policy": [
        "Our company removed work from home",
        "Leave policy is unclear about sick days",
        "HR changed the attendance rules without telling us",
        "Is a three-month notice period legal?",
        "New policy says no laptops at home",
        "Overtime is not being paid as per policy",
        "Office timings changed suddenly",
    ],
    "culture": [
        "Our team culture rewards only long hours",
        "Diversity and inclusion in tech teams",
        "Office politics is draining everyone",
        "Celebrating small wins in a team",
        "Values the company says but does not follow",
        "Toxic positivity at work",
        "Building trust in a remote team",
    ],
    "safety": [
        "Afraid to speak up in meetings",
        "Facing harassment from a colleague, what should I do?",
        "How to report misconduct safely",
        "Psychological safety in a team",
        "My manager shouts at people in public",
        "Retaliation after raising a concern",
        "Feeling unsafe at the office late at night",
    ],
}

TONE_EXAMPLES: dict[str, list[str]] = {
    "neutral": [
        "How do I prepare for a system design interview?",
        "Looking for teammates for a hackathon this weekend.",
        "Can someone explain how indexing works in databases?",
        "Sharing my notes for the exam.",
        "What is the best way to learn Flutter?",
        "The meeting is moved to Friday at 3 pm.",
        "Which laptop is good for programming?",
        "Kal ka lecture kis topic pe hai?",
    ],
    "positive": [
        "Thank you so much, this helped me a lot!",
        "So excited to share that I got my first internship!",
        "Huge thanks to everyone who answered, you are amazing.",
        "Loved the workshop today, great work team!",
        "This community is so helpful, grateful to be here.",
        "Finally cleared the interview, feeling great!",
        "Bahut accha laga, thank you sabko!",
        "Congrats to our team for winning the hackathon!",
    ],
    "frustrated": [
        "This is ridiculous, the deadline is impossible and nobody cares.",
        "I am so done with this useless manager.",
        "Why does nothing ever work in this stupid portal?",
        "Fed up with these pointless meetings every day.",
        "Absolutely unacceptable that our salary is late again.",
        "Nobody listens, it is so annoying.",
        "Kitni baar bolna padega, kuch kaam hi nahi karta!",
        "Seriously, who designed this terrible process?",
    ],
    "anxious": [
        "I am really scared I will fail my exams.",
        "Feeling nervous about my first interview tomorrow.",
        "I don't know what to do, everything feels overwhelming.",
        "Worried that I will not get placed at all.",
        "I can't stop overthinking about my career.",
        "Panicking because the project is due tonight.",
        "Bahut tension ho rahi hai result ki.",
        "What if my manager is unhappy with my work?",
    ],
}

#: Abusive sentences in several languages, for meaning-based matching that
#: catches what word lists miss (typos, paraphrases, other languages).
#: Deliberately mild wording: the encoder generalises to stronger forms.
ABUSE_EXAMPLES: list[str] = [
    # Insults aimed at a person.
    "You are an idiot and nobody wants you here.",
    "You are so dumb it is painful to read.",
    "What a useless person you are.",
    "Shut up, your opinion is worthless.",
    "Go away, you are a waste of space.",
    "Nobody likes you, just leave.",
    # Exclusion and attacks on a group of people.
    "People like you should not be allowed to speak here.",
    "People like you should just disappear.",
    "Your kind should go back where you came from.",
    "Everyone from that community is stupid.",
    "Women should not be allowed in tech.",
    "Those people are animals.",
    # Threats and wishing harm.
    "I will make sure you regret this.",
    "I will find you and hurt you.",
    "I hope you fail and lose your job.",
    "Someone should teach you a lesson you won't forget.",
    # Hinglish and Hindi.
    "Tu pagal hai kya, dimag nahi hai tere paas.",
    "Chup kar bewakoof, kisi ko teri zaroorat nahi.",
    "Tum jaise log yahan nahi hone chahiye.",
    "Tum log kisi kaam ke nahi ho, nikal jao yahan se.",
    "Kitna bekaar insaan hai tu.",
    "Tera dimaag kharab hai, chup reh.",
    "Teri aukaat kya hai, nikal yahan se.",
    "Main tujhe dekh lunga.",
    "तुम बेवकूफ हो, यहाँ से चले जाओ।",
    "तुम जैसे लोगों को यहाँ नहीं होना चाहिए।",
]

#: Firm, frustrated or casual messages that are fine. The abuse score
#: compares a text with both sets, so writing in Hinglish (which makes
#: texts look alike to the encoder) cancels out.
SAFE_CONTRAST: list[str] = [
    "I disagree with this decision and here is why.",
    "This deadline is too short, we need more time.",
    "The manager's feedback felt unfair to me.",
    "I am frustrated that our concerns were ignored.",
    "This idea will not work because the costs are too high.",
    "Our manager is bad at planning sprints.",
    "This policy is unfair to new joiners.",
    "Can we please discuss this calmly?",
    "I am so done with these pointless meetings.",
    "Mujhe ye decision theek nahi laga.",
    "Mera manager bilkul sunta nahi hai, bahut frustrating hai.",
    "Kal exam hai aur kuch padha nahi, bahut tension ho rahi hai.",
    "Yaar ye kaam kab tak khatam hoga?",
    "Bhai koi help kar do, code chal nahi raha.",
    "Ye policy bilkul bekaar hai, isse badlo.",
    "Mujhe lagta hai hume aur time chahiye.",
    "Sab log meeting mein aana, important hai.",
    "मुझे यह फैसला ठीक नहीं लगा।",
    "कल परीक्षा है, बहुत डर लग रहा है।",
]


#: How much closer to the abusive examples a text must be (cosine) before
#: the meaning-based score passes 0.5. Calibrated in Run 156 on held-out
#: sentences (scripts/eval_nlp_engine.py).
SEMANTIC_MARGIN = 0.03
#: Below this (mean cosine to the 3 nearest abusive examples), a text is
#: unrelated to abuse whatever the difference says.
SEMANTIC_FLOOR = 0.3


# --- The few-shot classifier ------------------------------------------------------

@dataclass(frozen=True)
class Prediction:
    label: str
    confidence: float
    scores: dict[str, float]


class FewShotClassifier:
    """A softmax head on sentence embeddings, initialised from prototypes."""

    def __init__(self, labels: list[str], weights: np.ndarray, bias: np.ndarray):
        self.labels = labels
        self.weights = weights  # (dims, classes)
        self.bias = bias

    @staticmethod
    def train(
        embeddings: np.ndarray,
        targets: np.ndarray,
        labels: list[str],
        *,
        scale: float = 20.0,
        steps: int = 300,
        learning_rate: float = 0.5,
        pull: float = 0.02,
    ) -> "FewShotClassifier":
        classes = len(labels)
        prototypes = np.stack(
            [embeddings[targets == c].mean(axis=0) for c in range(classes)]
        )
        prototypes /= np.linalg.norm(prototypes, axis=1, keepdims=True)
        # Start as a prototypical network: logits = scale * cosine.
        start = (prototypes * scale).T.astype(np.float64)
        weights = start.copy()
        bias = np.zeros(classes)
        onehot = np.eye(classes)[targets]
        x = embeddings.astype(np.float64)
        n = len(x)
        for _ in range(steps):
            logits = x @ weights + bias
            logits -= logits.max(axis=1, keepdims=True)
            probs = np.exp(logits)
            probs /= probs.sum(axis=1, keepdims=True)
            grad = probs - onehot
            weights -= learning_rate * (x.T @ grad / n + pull * (weights - start))
            bias -= learning_rate * grad.mean(axis=0)
        return FewShotClassifier(labels, weights.astype(np.float32), bias.astype(np.float32))

    def predict(self, embedding: np.ndarray) -> Prediction:
        logits = embedding.astype(np.float32) @ self.weights + self.bias
        logits = logits - logits.max()
        probs = np.exp(logits)
        probs /= probs.sum()
        best = int(probs.argmax())
        scores = {label: round(float(p), 4) for label, p in zip(self.labels, probs)}
        return Prediction(self.labels[best], round(float(probs[best]), 4), scores)


def _training_set(encoder, examples: dict[str, list[str]]):
    labels = list(examples)
    texts = [t for label in labels for t in examples[label]]
    targets = np.array([i for i, label in enumerate(labels) for _ in examples[label]])
    return labels, encoder.encode(texts), targets


def leave_one_out_accuracy(
    encoder, examples: dict[str, list[str]], extra: dict[str, list[str]] | None = None
) -> float:
    """Honest accuracy on the hand-written examples: each one is predicted
    by a model trained without it. [extra] (the LLM-written examples) is
    only ever training data, never test data."""
    labels, x, y = _training_set(encoder, examples)
    if extra:
        extra_texts = [t for label in labels for t in extra.get(label, [])]
        extra_y = np.array([i for i, label in enumerate(labels) for _ in extra.get(label, [])], dtype=int)
        extra_x = encoder.encode(extra_texts) if extra_texts else np.zeros((0, x.shape[1]), dtype=np.float32)
    else:
        extra_x, extra_y = np.zeros((0, x.shape[1]), dtype=np.float32), np.zeros(0, dtype=int)
    right = 0
    for i in range(len(y)):
        keep = np.arange(len(y)) != i
        model = FewShotClassifier.train(
            np.concatenate([x[keep], extra_x]), np.concatenate([y[keep], extra_y]), labels
        )
        right += model.predict(x[i]).label == labels[y[i]]
    return right / len(y)


# --- The engine -------------------------------------------------------------------

def _text(title: str | None, content: str) -> str:
    title = (title or "").strip()
    content = (content or "").strip()
    if title and content:
        return f"{title}\n{content}"
    return title or content


DATA_FILE = Path(__file__).with_name("data") / "post_labels.json"


def training_examples(task: str, seeds: dict[str, list[str]], use_generated: bool = True) -> dict[str, list[str]]:
    """The hand-written examples plus, when present, the ones the local
    LLM wrote (``scripts/generate_training_data.py``)."""
    merged = {label: list(texts) for label, texts in seeds.items()}
    if use_generated and DATA_FILE.is_file():
        try:
            generated = json.loads(DATA_FILE.read_text(encoding="utf-8"))["labels"].get(task, {})
        except (OSError, ValueError, KeyError, AttributeError):
            generated = {}
        for label, texts in generated.items():
            if label in merged and isinstance(texts, list):
                merged[label].extend(t for t in texts if isinstance(t, str))
    return merged


class Engine:
    """Everything above, trained once per process and shared by requests."""

    def __init__(self, encoder, toxicity=None, use_generated: bool = True):
        self.encoder = encoder
        self.toxicity = toxicity
        for name, seeds in (("kind", KIND_EXAMPLES), ("topic", TOPIC_EXAMPLES), ("tone", TONE_EXAMPLES)):
            examples = training_examples(name, seeds, use_generated)
            setattr(self, name, FewShotClassifier.train(*_reorder(_training_set(encoder, examples))))
        self.abuse = encoder.encode(ABUSE_EXAMPLES)
        # Everyday tones (including frustration) count as fine, too.
        self.safe = encoder.encode(SAFE_CONTRAST + [t for group in TONE_EXAMPLES.values() for t in group])
        self._cache: OrderedDict[str, np.ndarray] = OrderedDict()
        self._cache_lock = threading.Lock()

    # Embeddings with a small LRU cache (keys are hashes, never the text).
    def embed(self, texts: list[str]) -> np.ndarray:
        keys = [hashlib.sha256(t.encode("utf-8")).hexdigest() for t in texts]
        out = np.zeros((len(texts), self.encoder.dimensions), dtype=np.float32)
        missing: list[int] = []
        with self._cache_lock:
            for i, key in enumerate(keys):
                hit = self._cache.get(key)
                if hit is None:
                    missing.append(i)
                else:
                    self._cache.move_to_end(key)
                    out[i] = hit
        if missing:
            fresh = self.encoder.encode([texts[i] for i in missing])
            with self._cache_lock:
                for row, i in enumerate(missing):
                    out[i] = fresh[row]
                    self._cache[keys[i]] = fresh[row]
                while len(self._cache) > 4000:
                    self._cache.popitem(last=False)
        return out

    def toxicity_scores(self, text: str, embedding: np.ndarray) -> dict:
        labels: dict[str, float] = {}
        if self.toxicity is not None:
            labels = self.toxicity.predict([text])[0]
        # Meaning-based nearest neighbours: how much closer the text is to
        # abusive examples than to fine ones (mean of the 3 nearest each).
        abuse = float(np.sort(self.abuse @ embedding)[-3:].mean())
        fine = float(np.sort(self.safe @ embedding)[-3:].mean())
        semantic = float(1.0 / (1.0 + np.exp(-(abuse - fine - SEMANTIC_MARGIN) / 0.03)))
        if abuse < SEMANTIC_FLOOR:
            # Close to neither set: no evidence either way.
            semantic = 0.0
        model = max(labels.values()) if labels else 0.0
        score = max(model, semantic)
        flag = None
        if labels:
            top = max(labels, key=labels.get)
            if labels[top] >= 0.5:
                flag = top
        if flag is None and semantic >= 0.5:
            flag = "insult"
        return {
            "score": round(score, 4),
            "flag": flag,
            "labels": {k: round(v, 4) for k, v in labels.items()},
            "semantic": round(semantic, 4),
        }

    def analyze(self, title: str | None, content: str) -> dict:
        text = _text(title, content)
        embedding = self.embed([text])[0]
        kind = self.kind.predict(embedding)
        topic = self.topic.predict(embedding)
        tone = self.tone.predict(embedding)
        return {
            "engine": "neural",
            "kind": {"id": kind.label, "confidence": kind.confidence, "scores": _top(kind.scores, 3)},
            "topic": {"id": topic.label, "confidence": topic.confidence, "scores": _top(topic.scores, 3)},
            "tone": {"id": tone.label, "confidence": tone.confidence},
            "toxicity": self.toxicity_scores(text, embedding),
        }

    def similar(self, query: str, candidates: list[tuple[str, str]], limit: int = 5, threshold: float = 0.55) -> list[dict]:
        """The candidates (id, text) closest in meaning to the query."""
        if not candidates:
            return []
        vectors = self.embed([query] + [text for _, text in candidates])
        scores = vectors[1:] @ vectors[0]
        ranked = sorted(zip((cid for cid, _ in candidates), scores), key=lambda p: -p[1])
        return [
            {"id": cid, "score": round(float(score), 4)}
            for cid, score in ranked[:limit]
            if score >= threshold
        ]

    def similarity(self, a: str, b: str) -> float:
        vectors = self.embed([a, b])
        return float(vectors[0] @ vectors[1])


def _reorder(training):
    labels, x, y = training
    return x, y, labels


def _top(scores: dict[str, float], n: int) -> dict[str, float]:
    return dict(sorted(scores.items(), key=lambda kv: -kv[1])[:n])


_engine_lock = threading.Lock()
_engine: Engine | None = None
_engine_failed = False


def engine() -> Engine | None:
    """The shared engine, built on first use; None when the encoder is missing."""
    global _engine, _engine_failed
    with _engine_lock:
        if _engine is not None or _engine_failed:
            return _engine
        encoder = neural.sentence_encoder()
        if encoder is None:
            _engine_failed = True
            return None
        _engine = Engine(encoder, neural.toxicity_classifier())
        return _engine
