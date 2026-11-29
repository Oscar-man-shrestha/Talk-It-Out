"""Voice typing quality (Run 154): choosing the language between close
neighbours, repeated phrases, sentence marks and the optional polish."""

from talkitout_pipeline import assist_server as a


def _scores(table):
    calls = []

    def score_for(lang):
        calls.append(lang)
        return table[lang]

    return score_for, calls


def test_unsure_guess_checks_neighbours_and_switches():
    # Kannada speech heard as Tamil (measured on a real clip).
    score_for, calls = _scores({"kn": -0.06, "te": -0.09, "ml": -0.22})
    chosen = a.choose_language("ta", -0.144, [], score_for, probability=0.47)
    assert chosen == "kn"
    assert set(calls) == {"kn", "te", "ml"}  # the guess itself is not re-run


def test_confident_guess_is_kept_without_checks():
    score_for, calls = _scores({})
    assert a.choose_language("hi", -0.04, [], score_for, probability=0.97) == "hi"
    assert calls == []


def test_guess_in_the_persons_languages_is_trusted():
    score_for, calls = _scores({})
    assert a.choose_language("ta", -0.11, ["ta", "en"], score_for, probability=0.6) == "ta"
    assert calls == []


def test_history_limits_checks_to_the_persons_languages():
    score_for, calls = _scores({"kn": -0.06, "en": -0.9})
    assert a.choose_language("ta", -0.14, ["kn", "en"], score_for, probability=0.47) == "kn"
    assert calls == ["kn", "en"]


def test_small_wins_do_not_overturn_the_guess():
    score_for, _ = _scores({"mr": -0.10, "ne": -0.30})
    assert a.choose_language("hi", -0.12, [], score_for, probability=0.5) == "hi"


def test_languages_outside_the_list_map_to_the_nearest():
    score_for, _ = _scores({"mr": -0.5, "ne": -0.5})
    assert a.choose_language("ur", -0.05, [], score_for, probability=0.9) == "hi"


def test_repeated_phrases_are_removed():
    assert a.drop_repeats("I think so. I think so.") == "I think so."
    assert (
        a.drop_repeats("it is too short for us it is too short for us we need time")
        == "it is too short for us we need time"
    )
    # Short emphasis stays.
    assert a.drop_repeats("very very good") == "very very good"


def test_hindi_and_nepali_use_the_danda():
    assert a.tidy_script("नमस्ते सभी को. कैसे हैं.", "hi") == "नमस्ते सभी को। कैसे हैं।"
    assert a.tidy_script("Hello. Bye.", "en") == "Hello. Bye."


class _Adapter:
    def __init__(self, reply):
        self.reply = reply

    def complete(self, messages, temperature=0.0, max_tokens=0):
        return self.reply


def test_polish_adds_punctuation_but_never_changes_words():
    raw = "hey everyone so I think the deadline is too short we need two more weeks"
    good = "Hey everyone, so I think the deadline is too short. We need two more weeks."
    assert a.polish(raw, "en", _Adapter(good)) == good
    reworded = "Hi all, the deadline is far too tight and we want extra time."
    assert a.polish(raw, "en", _Adapter(reworded)) == raw
    # Other languages and no model: unchanged.
    assert a.polish("नमस्ते सभी को", "hi", _Adapter(good)) == "नमस्ते सभी को"
    assert a.polish(raw, "en", None) == raw
