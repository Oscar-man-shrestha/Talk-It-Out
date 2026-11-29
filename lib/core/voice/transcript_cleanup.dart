/// Tidies what voice typing wrote down (Run 149), on the device:
///
///   - spoken punctuation: "comma", "full stop" / "period", "question
///     mark", "exclamation mark", "new line" / "next line";
///   - filler sounds dropped: "um", "uh", "uhh", "hmm", "erm";
///   - a word said twice by accident ("the the") kept once;
///   - "i" as a word becomes "I"; each sentence starts with a capital;
///   - ends with a full stop when it ends without punctuation.
///
/// It never changes the meaning: no words are added and only fillers and
/// accidental repeats are removed.
String cleanTranscript(String raw) {
  var t = ' ${raw.trim()} ';
  if (t.trim().isEmpty) return '';

  // Spoken punctuation (English), most specific first.
  final spoken = <(RegExp, String)>[
    (RegExp(r'\s+(new|next) (line|paragraph)\s+', caseSensitive: false), '\n'),
    (RegExp(r'\s+question mark\b', caseSensitive: false), '?'),
    (RegExp(r'\s+exclamation (mark|point)\b', caseSensitive: false), '!'),
    (RegExp(r'\s+full stop\b', caseSensitive: false), '.'),
    (RegExp(r'\s+period\b(?=\s*$)', caseSensitive: false), '.'),
    (RegExp(r'\s+comma\b', caseSensitive: false), ','),
    (RegExp(r'\s+colon\b', caseSensitive: false), ':'),
  ];
  for (final (re, mark) in spoken) {
    t = t.replaceAll(re, mark == '\n' ? '\n' : '$mark ');
  }

  // Fillers.
  t = t.replaceAll(
    RegExp(
      r'(?<=^|[\s,])(u+m+|u+h+|e+r+m+|h+m+)[,.]?(?=\s|$)',
      caseSensitive: false,
    ),
    ' ',
  );

  // Accidental repeats: "the the" -> "the" (not "very very": kept when
  // said three or more times is rare; we only fold exact pairs).
  t = t.replaceAllMapped(
    RegExp(r"\b([A-Za-z']+)\s+\1\b", caseSensitive: false),
    (m) => m[1]!,
  );

  // "i" -> "I", "i'm" -> "I'm".
  t = t.replaceAllMapped(
    RegExp(r"(?<=^|\s)i(?=('m|'ve|'ll|'d)?(\s|[,.!?]|$))"),
    (_) => 'I',
  );

  // Spacing around punctuation and lines.
  t = t
      .replaceAllMapped(RegExp(r'[ \t]+([,.!?:])'), (m) => m[1]!)
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .replaceAll(RegExp(r' *\n *'), '\n')
      .trim();
  t = t.replaceAllMapped(RegExp(r'([,.!?:])\1+'), (m) => m[1]!);

  // Capital at the start of each sentence and line.
  t = t.replaceAllMapped(
    RegExp(r'(^|[.!?]\s+|\n)([a-z])'),
    (m) => '${m[1]}${m[2]!.toUpperCase()}',
  );

  // Close the last sentence (only for Latin text; other scripts keep theirs).
  if (RegExp(r'[A-Za-z0-9]$').hasMatch(t)) t = '$t.';
  return t;
}

/// Adds spoken [words] after what is already typed: mid-sentence, the
/// capital that [cleanTranscript] added is lowered again ("Hi all, please
/// check…"), except for "I" and words in capitals.
String appendSpoken(String current, String words) {
  final before = current.trimRight();
  if (before.isEmpty) return words;
  var next = words;
  final midSentence = !RegExp(r'[.!?\n]$').hasMatch(before);
  if (midSentence &&
      next.length > 1 &&
      RegExp(r'^[A-Z][a-z]').hasMatch(next) &&
      !RegExp(r"^I\b").hasMatch(next)) {
    next = next[0].toLowerCase() + next.substring(1);
  }
  return '$before $next';
}
