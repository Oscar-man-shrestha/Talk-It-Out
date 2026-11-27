import 'package:dio/dio.dart';
import 'package:talk_it_out/core/api/api_guard.dart';
import 'package:talk_it_out/core/api/endpoints.dart';
import 'package:talk_it_out/core/mock/mock_controls.dart';
import 'package:talk_it_out/core/mock/run_mock.dart';

/// Writing help for the public feed (Run 156, `API.md` 91 to 93): rephrase a
/// draft question, translate a post or answer, and sum up the answers. The
/// server's local language model writes them; its neural checks make sure a
/// rephrase keeps the author's meaning. Nothing is stored.

enum RephraseStyle {
  clear('Clearer', 'Easier to answer'),
  friendly('Friendlier', 'Warm and polite'),
  concise('Shorter', 'Straight to the point'),
  professional('Professional', 'For work');

  const RephraseStyle(this.label, this.hint);

  final String label;
  final String hint;
}

class Rephrased {
  const Rephrased({
    required this.title,
    required this.content,
    required this.style,
    this.similarity,
    this.unchanged = false,
  });

  factory Rephrased.fromJson(Map<String, dynamic> json, RephraseStyle asked) =>
      Rephrased(
        title: json['title'] as String? ?? '',
        content: json['content'] as String? ?? '',
        style: RephraseStyle.values.asNameMap()[json['style']] ?? asked,
        similarity: (json['similarity'] as num?)?.toDouble(),
        unchanged: json['unchanged'] == true,
      );

  final String title;
  final String content;
  final RephraseStyle style;

  /// How close in meaning to the draft (0 to 1), as the server measured it.
  final double? similarity;

  /// The model thought the draft was already good.
  final bool unchanged;
}

class Translation {
  const Translation({required this.text, this.unchanged = false});

  final String text;

  /// It was already in the target language.
  final bool unchanged;
}

class AnswerSummary {
  const AnswerSummary({
    required this.points,
    required this.answersUsed,
    required this.totalAnswers,
  });

  factory AnswerSummary.fromJson(Map<String, dynamic> json) => AnswerSummary(
    points: [
      for (final p in (json['points'] as List?) ?? const [])
        if (p is String && p.trim().isNotEmpty) p.trim(),
    ],
    answersUsed: (json['answers_used'] as num?)?.toInt() ?? 0,
    totalAnswers: (json['total_answers'] as num?)?.toInt() ?? 0,
  );

  final List<String> points;
  final int answersUsed;
  final int totalAnswers;
}

abstract class WritingHelpRepository {
  Future<Rephrased> rephrase({
    String? title,
    required String content,
    required RephraseStyle style,
  });

  /// [target]: 'en' or 'hi'.
  Future<Translation> translate(String text, {String target = 'en'});

  Future<AnswerSummary> summarizeAnswers(String postId);
}

class ApiWritingHelpRepository implements WritingHelpRepository {
  ApiWritingHelpRepository(this._dio);

  final Dio _dio;

  // The local model can take a while on a cold start.
  static final _slow = Options(receiveTimeout: const Duration(seconds: 70));

  @override
  Future<Rephrased> rephrase({
    String? title,
    required String content,
    required RephraseStyle style,
  }) => guardApi(() async {
    final response = await _dio.post(
      Endpoints.postsRephrase,
      data: {'title': ?title, 'content': content, 'style': style.name},
      options: _slow,
    );
    return Rephrased.fromJson(asJsonMap(response.data), style);
  });

  @override
  Future<Translation> translate(String text, {String target = 'en'}) =>
      guardApi(() async {
        final response = await _dio.post(
          Endpoints.postsTranslate,
          data: {'text': text, 'target': target},
          options: _slow,
        );
        final json = asJsonMap(response.data);
        return Translation(
          text: json['text'] as String? ?? '',
          unchanged: json['unchanged'] == true,
        );
      });

  @override
  Future<AnswerSummary> summarizeAnswers(String postId) => guardApi(() async {
    final response = await _dio.get(
      Endpoints.postSummary(postId),
      options: _slow,
    );
    return AnswerSummary.fromJson(asJsonMap(response.data));
  });
}

/// The demo app's stand-in: simple, predictable wording changes, so the
/// screens can be tried without the local model.
class MockWritingHelpRepository implements WritingHelpRepository {
  MockWritingHelpRepository(this._controls);

  final MockControls _controls;

  @override
  Future<Rephrased> rephrase({
    String? title,
    required String content,
    required RephraseStyle style,
  }) => runMock(_controls, () {
    String tidy(String s) {
      var out = s.trim().replaceAll(RegExp(r'\s+'), ' ');
      out = out.replaceAllMapped(RegExp(r'([!?.])\1+'), (m) => m[1]!);
      if (out.isEmpty) return out;
      return out[0].toUpperCase() + out.substring(1);
    }

    var newTitle = tidy(title ?? '');
    if (newTitle.isNotEmpty && !RegExp(r'[?.!]$').hasMatch(newTitle)) {
      newTitle = '$newTitle?';
    }
    var body = tidy(content);
    switch (style) {
      case RephraseStyle.friendly:
        if (body.isNotEmpty) body = 'Hi everyone! $body Thanks in advance.';
      case RephraseStyle.concise:
        final first = RegExp(r'^[^.!?]+[.!?]?').firstMatch(body)?.group(0);
        body = first ?? body;
      case RephraseStyle.professional:
        body = body.replaceAll(RegExp(r'\b(yaar|bro|guys)\b'), 'everyone');
      case RephraseStyle.clear:
        break;
    }
    return Rephrased(
      title: newTitle,
      content: body,
      style: style,
      similarity: 0.9,
    );
  });

  @override
  Future<Translation> translate(String text, {String target = 'en'}) =>
      runMock(_controls, () {
        const words = {
          'kal': 'tomorrow',
          'hai': 'is',
          'nahi': 'not',
          'bahut': 'very',
          'kya': 'what',
          'koi': 'anyone',
          'madad': 'help',
          'chahiye': 'needed',
        };
        final out = text.splitMapJoin(
          RegExp(r'[A-Za-z]+'),
          onMatch: (m) => words[m[0]!.toLowerCase()] ?? m[0]!,
        );
        return Translation(text: out, unchanged: out == text);
      });

  @override
  Future<AnswerSummary> summarizeAnswers(String postId) => runMock(
    _controls,
    () => const AnswerSummary(
      points: [
        'Most answers suggest starting with the basics and practising daily.',
        'Two people recommend mock interviews with friends.',
        'One answer disagrees and suggests building a project first.',
      ],
      answersUsed: 3,
      totalAnswers: 3,
    ),
  );
}
