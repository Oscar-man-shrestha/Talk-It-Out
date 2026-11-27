import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk_it_out/app/app.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/api/dio_provider.dart';
import 'package:talk_it_out/core/assist/assist_repository.dart';
import 'package:talk_it_out/core/mock/mock_controls.dart';
import 'package:talk_it_out/core/storage/token_store.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/voice/recorder.dart';

/// Records a few bytes, or has no microphone.
class _FakeRecorder implements VoiceRecorder {
  _FakeRecorder({this.ok = true});

  final bool ok;
  final _levels = StreamController<double>.broadcast();
  var started = 0;

  @override
  Future<bool> ready() async => ok;

  @override
  Future<void> start() async => started++;

  @override
  Stream<double> levels() => _levels.stream;

  @override
  Future<Recording?> stop() async =>
      (bytes: Uint8List.fromList([1, 2, 3]), filename: 'voice.webm');

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() => _levels.close();
}

/// Writes down what it was asked, and remembers the language.
class _FakeAssist implements AssistRepository {
  String? language;
  final calls = <({String? language, List<String> hints})>[];

  @override
  Future<Transcript> transcribe(
    Uint8List audio, {
    required String filename,
    String? language,
    List<String> hints = const [],
  }) async {
    this.language = language;
    calls.add((language: language, hints: hints));
    // Auto-detect "hears" Kannada; a picked language is written in it.
    return (
      text: 'please check the glossary today',
      language: language ?? (calls.length == 1 ? 'kn' : 'en'),
    );
  }

  @override
  Future<ResumeSuggestions> readResume(
    Uint8List file, {
    required String filename,
  }) async => const ResumeSuggestions();
}

Future<void> _openChat(
  WidgetTester tester,
  VoiceRecorder recorder,
  AssistRepository assist,
) async {
  tester.view.physicalSize = const Size(400, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tokenStoreProvider.overrideWithValue(
          MemoryTokenStore()..value = 'mock-token',
        ),
        mockControlsProvider.overrideWithValue(
          MockControls(delay: Duration.zero),
        ),
        voiceRecorderFactoryProvider.overrideWithValue(() => recorder),
        assistRepositoryProvider.overrideWithValue(assist),
      ],
      child: const TalkItOutApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Making NLP notes'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('record, transcribe, check, insert: nothing is sent', (
    tester,
  ) async {
    final assist = _FakeAssist();
    await _openChat(tester, _FakeRecorder(), assist);
    final field = find.widgetWithText(TextField, 'Message');
    await tester.enterText(field, 'Hi all,');

    await tester.tap(find.byKey(const ValueKey('voice-button')));
    // The recording clock ticks every second, so pump instead of settle.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const ValueKey('voice-typing')), findsOneWidget);
    expect(find.text(AppStrings.voiceListening), findsOneWidget);
    expect(find.text(AppStrings.voicePrivacy), findsOneWidget);

    // Pick Hindi, then stop: the words come back from the server.
    await tester.ensureVisible(find.text('हिन्दी'));
    await tester.pump();
    await tester.tap(find.text('हिन्दी'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('voice-stop')));
    // Let the upload chain finish outside the fake clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(assist.language, 'hi');
    expect(find.text(AppStrings.voiceDone), findsOneWidget);
    // Tidied on the device (Run 149): a capital and a full stop.
    expect(find.text('Please check the glossary today.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('voice-insert')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('voice-typing')), findsNothing);
    final composer = tester.widget<TextField>(
      find.widgetWithText(
        TextField,
        'Hi all, please check the glossary today.',
      ),
    );
    expect(
      composer.controller!.text,
      'Hi all, please check the glossary today.',
    );
    // Nothing was sent: the anonymity choice and Send stay in the composer.
    expect(find.text(AppStrings.statusPending), findsNothing);
    expect(find.text(AppStrings.anonymousCheckbox), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'auto-detect says which language it heard; a wrong guess is read again (Run 154)',
    (tester) async {
      final assist = _FakeAssist();
      await _openChat(tester, _FakeRecorder(), assist);
      await tester.tap(find.byKey(const ValueKey('voice-button')));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byKey(const ValueKey('voice-stop')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(assist.calls.single.language, isNull);
      expect(find.byKey(const ValueKey('voice-heard-as')), findsOneWidget);
      expect(find.textContaining('Heard as ಕನ್ನಡ'), findsOneWidget);

      // Wrong guess: read the same recording again in Tamil.
      await tester.ensureVisible(find.byKey(const ValueKey('voice-reread-ta')));
      await tester.tap(find.byKey(const ValueKey('voice-reread-ta')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(assist.calls.last.language, 'ta');
      // The language it heard before is sent as a hint.
      expect(assist.calls.last.hints, contains('kn'));
      // The words replace the first reading instead of doubling up.
      expect(find.text('Please check the glossary today.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('without a microphone it says how to allow it', (tester) async {
    await _openChat(tester, _FakeRecorder(ok: false), _FakeAssist());
    await tester.tap(find.byKey(const ValueKey('voice-button')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.voiceUnavailable), findsOneWidget);
    expect(find.text(AppStrings.voiceUnavailableBody), findsOneWidget);
    final insert = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text(AppStrings.voiceInsert),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    expect(insert.onPressed, isNull);
    await tester.tap(find.text(AppStrings.cancel));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('voice-typing')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
