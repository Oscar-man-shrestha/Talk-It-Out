import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/mock/mock_controls.dart';
import 'package:talk_it_out/core/storage/token_store.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/features/discovery/discovery_providers.dart';
import 'package:talk_it_out/features/feed/ai_extras.dart';
import 'package:talk_it_out/features/feed/data/draft_check.dart';
import 'package:talk_it_out/features/feed/data/writing_help_repository.dart';
import 'package:talk_it_out/features/feed/feed_screen.dart';
import 'package:talk_it_out/features/feed/new_post_screen.dart';
import 'package:talk_it_out/core/api/dio_provider.dart';

/// Writing help (Run 156): Rephrase in the question composer, translation
/// and answer summaries on the question page.

Future<void> _pumpComposer(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(
        MemoryTokenStore()..value = 'mock-token',
      ),
      mockControlsProvider.overrideWithValue(
        MockControls(delay: Duration.zero),
      ),
    ],
  );
  addTearDown(container.dispose);
  container.read(interestPromptShownProvider.notifier).set();
  final router = GoRouter(
    initialLocation: '/feed',
    routes: [
      GoRoute(
        path: '/feed',
        builder: (_, _) => const FeedScreen(),
        routes: [
          GoRoute(path: 'new', builder: (_, _) => const NewPostScreen()),
        ],
      ),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  router.push('/feed/new');
  await tester.pumpAndSettle();
}

Finder _field(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(EditableText),
);

String _text(WidgetTester tester, String key) =>
    tester.widget<EditableText>(_field(key)).controller.text;

void main() {
  testWidgets(
    'Rephrase suggests better words; Use this applies, Undo restores',
    (tester) async {
      await _pumpComposer(tester);
      await tester.enterText(_field('ask-title'), 'backend interview prep??');
      await tester.enterText(_field('ask-details'), 'have two weeks yaar');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ask-rephrase')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rephrase-panel')), findsOneWidget);
      expect(find.text('Backend interview prep?'), findsOneWidget);
      expect(find.textContaining('means the same as yours'), findsOneWidget);

      // Another style asks again.
      await tester.tap(
        find.byKey(const ValueKey('rephrase-style-professional')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Have two weeks everyone'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('rephrase-use')));
      await tester.pumpAndSettle();
      expect(_text(tester, 'ask-title'), 'Backend interview prep?');
      expect(_text(tester, 'ask-details'), 'Have two weeks everyone');
      expect(find.byKey(const ValueKey('rephrase-panel')), findsNothing);

      await tester.tap(find.text(AppStrings.undo));
      await tester.pumpAndSettle();
      expect(_text(tester, 'ask-title'), 'backend interview prep??');
      expect(_text(tester, 'ask-details'), 'have two weeks yaar');
    },
  );

  testWidgets('Rephrase waits for a draft', (tester) async {
    await _pumpComposer(tester);
    await tester.tap(find.byKey(const ValueKey('ask-rephrase')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rephrase-panel')), findsNothing);
  });

  test('the draft check reads the neural fields', () {
    final check = DraftCheck.fromJson({
      'kind': 'collab',
      'confidence': 0.93,
      'topic': 'projects',
      'topic_confidence': 0.71,
      'tone': 'frustrated',
      'caution': 'This may come across as hurtful.',
      'engine': 'neural',
      'blocked': null,
    });
    expect(check.byNeuralNetwork, isTrue);
    expect(check.tone, 'frustrated');
    expect(check.caution, contains('hurtful'));
    expect(check.topicConfidence, 0.71);
    expect(DraftCheck.fromJson({'kind': 'help'}).engine, 'rules');
  });

  test('translation is offered for Hinglish and Indian scripts only', () {
    expect(looksTranslatable('Kal exam hai aur kuch padha nahi yaar'), isTrue);
    expect(looksTranslatable('मुझे इस प्रोजेक्ट में मदद चाहिए'), isTrue);
    expect(
      looksTranslatable('How do I prepare for a backend interview?'),
      isFalse,
    );
    expect(looksTranslatable('ok'), isFalse);
  });

  testWidgets('answer summary loads on tap and shows the points', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        mockControlsProvider.overrideWithValue(
          MockControls(delay: Duration.zero),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: AnswerSummaryCard(postId: 'p1', answerCount: 3)),
        ),
      ),
    );
    expect(find.text(AppStrings.summaryShow), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('answer-summary-load')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.summaryTitle), findsOneWidget);
    expect(find.textContaining('mock interviews'), findsOneWidget);
    expect(find.text(AppStrings.summaryFrom(3)), findsOneWidget);
    expect(
      container.read(writingHelpRepositoryProvider),
      isA<MockWritingHelpRepository>(),
    );
  });

  testWidgets('See translation shows the translation and hides it again', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        mockControlsProvider.overrideWithValue(
          MockControls(delay: Duration.zero),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: TranslateLink(text: 'kal madad chahiye')),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('see-translation')));
    await tester.pumpAndSettle();
    expect(find.text('tomorrow help needed'), findsOneWidget);
    expect(find.text(AppStrings.translatedByAi), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('see-translation')));
    await tester.pumpAndSettle();
    expect(find.text('tomorrow help needed'), findsNothing);
  });
}
