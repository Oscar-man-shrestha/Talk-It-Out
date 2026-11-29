import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/api/dio_provider.dart';
import 'package:talk_it_out/core/mock/mock_controls.dart';
import 'package:talk_it_out/core/storage/token_store.dart';
import 'package:talk_it_out/core/ui/appearance.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/features/discovery/recent_people.dart';
import 'package:talk_it_out/features/feed/data/draft_check.dart';
import 'package:talk_it_out/features/feed/data/post_kind.dart';
import 'package:talk_it_out/features/feed/data/post_topic.dart';
import 'package:talk_it_out/features/feed/new_post_screen.dart';
import 'package:talk_it_out/features/onboarding/quick_tour.dart';
import 'package:talk_it_out/features/premium/labs_screen.dart';
import 'package:talk_it_out/features/premium/stickers.dart';

/// Run 149: labels and safety while writing, own topics, stickers, Labs,
/// dark mode and the quick tour.
ProviderContainer _container() {
  final container = ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(
        MemoryTokenStore()..value = 'mock-token',
      ),
      mockControlsProvider.overrideWithValue(
        MockControls(delay: Duration.zero),
      ),
      recentPeopleStorageProvider.overrideWithValue(null),
      appearanceStorageProvider.overrideWithValue(null),
      defaultAppearanceProvider.overrideWithValue(AppearanceMode.light),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _pump(
  WidgetTester tester,
  ProviderContainer container,
  Widget home,
) async {
  tester.view.physicalSize = const Size(900, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        builder: (context, child) => AppearanceFilter(child: child!),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('the on-device draft check labels and blocks like the server', () {
    expect(
      localDraftCheck('What is the difference between TCP and UDP?', '').kind,
      'doubt',
    );
    expect(
      localDraftCheck('We are hiring interns', 'stipend 20k').kind,
      'work',
    );
    expect(localDraftCheck('Best course for deep learning?', '').kind, 'doubt');
    expect(
      localDraftCheck('Review my resume', 'feedback on my resume').kind,
      'feedback',
    );
    expect(localDraftCheck(null, 'share your OTP with me').blocked, 'scam');
    expect(localDraftCheck(null, 'this shit app').blocked, 'profanity');
    expect(localDraftCheck(null, 'I want to die').selfHarm, isTrue);
  });

  test('more labels and topics, with Other', () {
    expect(PostKind.of('event').label, 'Event');
    expect(PostKind.of('other').label, 'Other');
    expect(PostKind.of('nonsense').id, 'discussion');
    expect(PostTopic.labelFor('other', 'Robotics'), 'Robotics');
    expect(PostTopic.labelFor('ai_ml', null), 'AI & ML');
  });

  test('stickers round-trip through their text token', () {
    final pack = stickerPacks.first;
    final s = pack.stickers.first;
    expect(stickerFromText(stickerToken(pack, s)), same(s));
    expect(stickerFromText('just text'), isNull);
  });

  testWidgets('new post: AI labels the draft and blocks unsafe text', (
    tester,
  ) async {
    final container = _container();
    await _pump(tester, container, const NewPostScreen());
    await tester.enterText(
      find.byKey(const ValueKey('ask-title')),
      'We are hiring interns for summer',
    );
    await tester.enterText(
      find.byKey(const ValueKey('ask-details')),
      'Stipend 20k a month, apply by Friday',
    );
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ask-auto-label')), findsOneWidget);
    expect(find.textContaining('Work', findRichText: true), findsWidgets);

    await tester.enterText(
      find.byKey(const ValueKey('ask-details')),
      'Share your OTP with me to get the internship',
    );
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ask-blocked')), findsOneWidget);
    final post = tester.widget<ButtonStyleButton>(
      find.byKey(const ValueKey('ask-submit')),
    );
    expect(post.onPressed, isNull);
  });

  testWidgets('new post: "Other" topic asks for your own words', (
    tester,
  ) async {
    final container = _container();
    await _pump(tester, container, const NewPostScreen());
    await tester.ensureVisible(find.byKey(const ValueKey('ask-topic-other')));
    await tester.tap(find.byKey(const ValueKey('ask-topic-other')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ask-topic-own')), findsOneWidget);
  });

  testWidgets('Labs lists ideas and votes', (tester) async {
    final container = _container();
    await _pump(tester, container, const LabsScreen());
    expect(find.text('Voice notes in groups'), findsOneWidget);
    expect(find.text('Early access'), findsOneWidget);
  });

  testWidgets('dark mode is a real theme with a visible toggle', (
    tester,
  ) async {
    final container = _container();
    await _pump(
      tester,
      container,
      const Scaffold(body: Center(child: ThemeToggleButton())),
    );
    // Tests start light (defaultAppearanceProvider overridden).
    expect(Brand.dark, isFalse);
    final lightInk = Brand.ink;
    await tester.tap(find.byKey(const ValueKey('theme-toggle')));
    await tester.pumpAndSettle();
    expect(container.read(appearanceProvider), AppearanceMode.dark);
    expect(Brand.dark, isTrue);
    expect(Brand.ink, isNot(lightInk));
    // Nothing is colour-inverted any more: photos and emoji stay true.
    expect(find.byType(ColorFiltered), findsNothing);
    await tester.tap(find.byKey(const ValueKey('theme-toggle')));
    await tester.pumpAndSettle();
    expect(Brand.dark, isFalse);
  });

  testWidgets('quick tour walks through the steps', (tester) async {
    final container = _container();
    await _pump(
      tester,
      container,
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => showQuickTour(context, goBranch: (_) {}),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick-tour')), findsOneWidget);
    expect(find.text('1 of ${tourSteps.length}'), findsOneWidget);
    for (var i = 1; i < tourSteps.length; i++) {
      await tester.tap(find.byKey(const ValueKey('tour-next')));
      await tester.pumpAndSettle();
    }
    expect(find.text('Start'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tour-next')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick-tour')), findsNothing);
  });
}
