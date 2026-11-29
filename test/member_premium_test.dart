import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:talk_it_out/app/app.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/app/router.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/mock/mock_controls.dart';
import 'package:talk_it_out/core/mock/mock_ids.dart';
import 'package:talk_it_out/core/api/dio_provider.dart';
import 'package:talk_it_out/core/storage/token_store.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/features/premium/data/member_premium.dart';
import 'package:talk_it_out/features/premium/premium_providers.dart';

List<Override> _overrides() => [
  tokenStoreProvider.overrideWithValue(
    MemoryTokenStore()..value = 'mock-token',
  ),
  mockControlsProvider.overrideWithValue(MockControls(delay: Duration.zero)),
];

Future<ProviderContainer> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(overrides: _overrides(), child: const TalkItOutApp()),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(TalkItOutApp)));
}

Future<void> _goPremium(ProviderContainer c) async {
  await c.read(storePurchasesProvider).buy();
  await c.read(entitlementsProvider.notifier).syncNow();
}

void main() {
  test('digest and stats parse, tolerating missing fields', () {
    final d = Digest.fromJson({
      'hours': 24,
      'total_new_messages': 3,
      'active_groups': 1,
      'to_review': 0,
      'my_messages': {'pending': 1, 'accepted': 2, 'rejected': 0},
      'groups': [
        {
          'group_id': 'g1',
          'agenda': 'Notes',
          'role': 'contributor',
          'new_messages': 3,
          'waiting_for_review': null,
          'highlights': ['A'],
          'something_new': true,
        },
      ],
    });
    expect(d.groups.single.waitingForReview, isNull);
    expect(d.groups.single.leads, isFalse);
    expect(d.myAccepted, 2);
    final s = VoiceStats.fromJson({
      'sent': 4,
      'acceptance_rate': 0.5,
      'weeks': [
        {'week_start': '2026-11-23', 'sent': 2, 'accepted': 1},
      ],
    });
    expect(s.acceptanceRate, 0.5);
    expect(s.weeks.single.sent, 2);
    expect(s.medianWaitMinutes, isNull);
  });

  test('the demo never lets an anonymous draft take a tone', () async {
    final c = ProviderContainer(overrides: _overrides());
    addTearDown(c.dispose);
    final groups = c.read(groupRepositoryProvider);
    expect(
      () => groups.requestPreview(
        MockIds.notesGroup,
        text: 'hello there team',
        isAnonymous: true,
        tone: 'direct',
      ),
      throwsA(isA<RepositoryException>()),
    );
  });

  testWidgets('without Premium the tools show a teaser', (tester) async {
    final c = await _pumpApp(tester);
    for (final route in ['/digest', '/voice', '/later']) {
      c.read(routerProvider).go(route);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('premium-teaser')), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with Premium: digest, your voice, and scheduled messages', (
    tester,
  ) async {
    final c = await _pumpApp(tester);
    await _goPremium(c);

    c.read(routerProvider).go('/digest');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('digest-hero')), findsOneWidget);
    expect(find.text('Dashboard improvements'), findsOneWidget);
    expect(find.textContaining('Review now'), findsOneWidget);

    c.read(routerProvider).go('/voice');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('voice-hero')), findsOneWidget);
    expect(find.text('93%'), findsOneWidget);

    await c
        .read(memberPremiumRepositoryProvider)
        .schedule(
          MockIds.notesGroup,
          text: 'Notes are due Friday.',
          isAnonymous: true,
          sendAt: DateTime.now().add(const Duration(hours: 3)),
        );
    c.read(routerProvider).go('/later');
    await tester.pumpAndSettle();
    expect(find.text('Notes are due Friday.'), findsOneWidget);
    expect(find.textContaining('Anonymous'), findsOneWidget);
    await tester.tap(find.byTooltip(AppStrings.scheduleCancel));
    await tester.pumpAndSettle();
    expect(find.text('Notes are due Friday.'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('writing coach: four tones, send one; never for anonymous', (
    tester,
  ) async {
    final c = await _pumpApp(tester);
    await _goPremium(c);
    await tester.tap(find.text('Making NLP notes'));
    await tester.pumpAndSettle();

    final field = find.widgetWithText(TextField, 'Message');
    await tester.enterText(field, 'Fix the glossary before Friday');
    await tester.pump();

    // Anonymous: the coach refuses, so a tone can never hint at the author.
    await tester.tap(find.text(AppStrings.anonymousCheckbox));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('coach-button')));
    await tester.tap(find.byKey(const ValueKey('coach-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('writing-coach')), findsNothing);
    expect(find.text(AppStrings.coachAnonymous), findsOneWidget);

    await tester.tap(find.text(AppStrings.anonymousCheckbox));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('coach-button')));
    await tester.tap(find.byKey(const ValueKey('coach-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('writing-coach')), findsOneWidget);
    for (final t in ['professional', 'direct', 'socratic', 'empathetic']) {
      expect(find.byKey(ValueKey('coach-$t')), findsOneWidget);
    }
    expect(find.textContaining('Can we decide this today?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('coach-send-direct')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('writing-coach')), findsNothing);
    expect(find.text(AppStrings.statusPending), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('free members see the upsell from the composer', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.text('Making NLP notes'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Message'),
      'Can we talk about the deadline',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('schedule-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('schedule-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('premium-upsell')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
