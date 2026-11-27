/// What the safety and label pipeline says about a draft post while it is
/// being written (Run 149, `API.md` 85, `POST /posts/assist`). Nothing is
/// stored or logged.
class DraftCheck {
  const DraftCheck({
    required this.kind,
    required this.confidence,
    this.topic,
    this.blocked,
    this.message,
    this.selfHarm = false,
    this.tone,
    this.caution,
    this.engine = 'rules',
    this.topicConfidence,
  });

  /// The suggested label id (doubt, help, collab, ...).
  final String kind;

  /// 0 to 1: how sure the classifier is about [kind].
  final double confidence;

  /// A suggested topic id, or null.
  final String? topic;

  /// Why the post would be refused (hate_speech, spam, profanity, ...),
  /// or null when it may be posted.
  final String? blocked;

  /// A short message for the author.
  final String? message;

  /// The text talks about self-harm: never refused, support is shown.
  final bool selfHarm;

  /// How it reads (Run 156, neural): neutral, positive, frustrated,
  /// anxious, or null when unsure or the network is off.
  final String? tone;

  /// A gentle warning when the wording may hurt someone (neural, advisory:
  /// it never blocks), or null.
  final String? caution;

  /// Which pipeline answered: 'neural' (network and rules) or 'rules'.
  final String engine;

  /// 0 to 1: how sure the pipeline is about [topic].
  final double? topicConfidence;

  bool get byNeuralNetwork => engine == 'neural';

  factory DraftCheck.fromJson(Map<String, dynamic> json) => DraftCheck(
    kind: json['kind'] is String ? json['kind'] as String : 'discussion',
    confidence: (json['confidence'] as num?)?.toDouble() ?? 0.5,
    topic: json['topic'] as String?,
    blocked: json['blocked'] as String?,
    message: json['message'] as String?,
    selfHarm: json['self_harm'] == true,
    tone: json['tone'] as String?,
    caution: json['caution'] as String?,
    engine: json['engine'] == 'neural' ? 'neural' : 'rules',
    topicConfidence: (json['topic_confidence'] as num?)?.toDouble(),
  );
}

/// The on-device version for the demo app (`USE_MOCK`): a smaller copy of
/// the backend rules in `backend/src/nlp/postKind.ts` and `safety.ts`.
DraftCheck localDraftCheck(String? title, String content) {
  final t = (title ?? '').toLowerCase();
  final b = content.toLowerCase();
  final all = '$t\n$b';

  for (final rule in _blocks) {
    if (rule.$1.hasMatch(all)) {
      return DraftCheck(
        kind: 'discussion',
        confidence: 0.5,
        blocked: rule.$2,
        message: rule.$3,
      );
    }
  }
  final selfHarm = RegExp(
    r'\b(kill myself|end my life|suicid\w*|want to die|self[- ]harm)\b',
  ).hasMatch(all);

  double score(List<(RegExp, double)> rules) {
    var total = 0.0;
    for (final (re, w) in rules) {
      if (re.hasMatch(t)) {
        total += w * 1.5;
      } else if (re.hasMatch(b)) {
        total += w;
      }
    }
    return total;
  }

  final scored = [for (final e in _kinds.entries) (e.key, score(e.value))]
    ..sort((x, y) => y.$2.compareTo(x.$2));
  final best = scored.first;
  final second = scored.length > 1 ? scored[1].$2 : 0.0;
  final kind = best.$2 < 1.5 ? 'discussion' : best.$1;
  final confidence = best.$2 < 1.5
      ? 0.5
      : (0.4 + best.$2 / 12 + (best.$2 - second) / 10).clamp(0.35, 0.98);
  return DraftCheck(
    kind: kind,
    confidence: (confidence * 100).roundToDouble() / 100,
    selfHarm: selfHarm,
    message: selfHarm
        ? 'If you are going through a hard time, you are not alone. In India you can call Tele-MANAS at 14416 any time, or your local emergency number.'
        : null,
  );
}

final _kinds = <String, List<(RegExp, double)>>{
  'work': [
    (RegExp(r"\b(we('| a)re hiring|hiring)\b"), 4),
    (RegExp(r'\b(internships?|job (opening|offer|role)s?|vacanc(y|ies))\b'), 3),
    (RegExp(r'\b(apply (now|by|before)|stipend|lpa|salary|ctc)\b'), 2.5),
    (RegExp(r'\b(referrals?|openings?|freelance|placements?)\b'), 2),
  ],
  'collab': [
    (
      RegExp(
        r'\b(looking for (a |an |some(one|body)|people|partners?|teammates?)|team ?up|join (my|our) (team|project))\b',
      ),
      4,
    ),
    (RegExp(r'\b(collab\w*|co-?founders?|teammates?)\b'), 3),
    (RegExp(r'\b(hackathons?|side project|open source)\b'), 2),
  ],
  'help': [
    (
      RegExp(
        r"\b(please help|need help|help me|stuck (on|with)|can'?t figure out)\b",
      ),
      4,
    ),
    (RegExp(r"\b(not working|doesn'?t work|bug|exception|failed to)\b"), 3),
    (RegExp(r'\b(errors?|failing|fails|broken|crash\w*)\b'), 3),
    (RegExp(r'\b(urgent|asap|need (advice|guidance))\b'), 2),
  ],
  'doubt': [
    (
      RegExp(
        r'^\s*(how|what|why|when|which|where|who|is|are|does|do|can|could|should)\b[^.!\n]{3,}\?',
        multiLine: true,
      ),
      3,
    ),
    (
      RegExp(
        r"\b(doubt|confused|difference between|explain|i don'?t understand)\b",
      ),
      3,
    ),
    (
      RegExp(
        r'\b(best|recommend\w*|suggest\w*|which (one )?is better|any (good )?(course|book|resource|tutorial)s?)\b[^.!\n]*\?',
      ),
      3,
    ),
    (RegExp(r'\?'), 1.5),
  ],
  'resource': [
    (
      RegExp(
        r'\b(sharing|check out|free (course|resources?|notes)|cheat ?sheet|roadmap|study material)\b',
      ),
      3,
    ),
    (RegExp(r'\b(github\.com|youtube|playlist|tutorial|course)\b'), 1.5),
  ],
  'feedback': [
    (RegExp(r'\b(review my|feedback on|rate my|roast my|thoughts on my)\b'), 4),
  ],
  'event': [
    (
      RegExp(
        r'\b(webinar|workshop|meetup|conference|fest|seminar|bootcamp|tech talk)\b',
      ),
      3,
    ),
    (RegExp(r'\b(register (now|here)|rsvp|venue|tickets?)\b'), 2.5),
  ],
  'idea': [
    (
      RegExp(
        r"\b(what if|i have an idea|idea:|feature request|we should (build|have|make))\b",
      ),
      3.5,
    ),
    (RegExp(r'\b(startup idea|app idea)\b'), 3),
  ],
};

final _blocks = <(RegExp, String, String)>[
  (
    RegExp(
      r"\b(i('| wi)ll|gonna|i am going to)\s+(kill|hurt|beat|stab|shoot)\s+(you|him|her|them)\b",
    ),
    'threat',
    'This looks like a threat. Threats are never allowed.',
  ),
  (
    RegExp(
      r'\b(all|those|these)\s+(women|men|muslims|hindus|christians|gays|immigrants)\b[^.!?\n]{0,40}\b(are|is)\s+(stupid|dirty|criminals?|animals?|terrorists?|inferior|trash)\b',
    ),
    'hate_speech',
    'This looks like hate speech. Talk It Out does not allow attacks on people for who they are.',
  ),
  (
    RegExp(
      r'\b(share|send)\b[^.!?\n]{0,25}\b(otp|upi pin|cvv)\b|\b(registration|processing) fee\b',
    ),
    'scam',
    'This looks like a scam (asking for money, codes or fees).',
  ),
  (
    RegExp(
      r'\b(buy|sell|available|dm)\b[^.!?\n]{0,30}\b(weed|ganja|cocaine|mdma|drugs|guns?)\b',
    ),
    'harmful_promotion',
    'Promoting drugs, weapons, betting, leaks, fake documents or hacking is not allowed.',
  ),
  (
    RegExp(r'\b(fuck\w*|shit|bitch|asshole|bastard|chutiya|madarchod)\b'),
    'profanity',
    'Please remove the bad words and try again.',
  ),
];
