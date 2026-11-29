import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk_it_out/app/app.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/app/router.dart';
import 'package:talk_it_out/core/api/dio_provider.dart';
import 'package:talk_it_out/core/mock/mock_controls.dart';
import 'package:talk_it_out/core/storage/token_store.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/features/discovery/discovery_providers.dart';
import 'package:talk_it_out/features/feed/data/author.dart';
import 'package:talk_it_out/features/feed/data/post.dart';
import 'package:talk_it_out/features/feed/muted_words.dart';

/// Run 159: question insights for the asker (free counts, Premium details)
/// and muted words for everyone.
Future<ProviderContainer> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1.0;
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
        mutedWordsStorageProvider.overrideWithValue(null),
      ],
      child: const TalkItOutApp(),
    ),
  );
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(TalkItOutApp)),
  );
  container.read(interestPromptShownProvider.notifier).set();
  return container;
}

Post _post(String title, String content) => Post(
  id: 'x',
  author: const Author(id: 'a', name: 'A'),
  title: title,
  content: content,
  nsfwFlag: false,
  reactionCount: 0,
  commentCount: 0,
  createdAt: DateTime(2026),
);

void main() {
  test('muted words match whole words and phrases only', () {
    final post = _post('Placement season stress', 'Any tips for interviews?');
    expect(isMutedPost(post, ['placement']), isTrue);
    expect(isMutedPost(post, ['placement season']), isTrue);
    expect(isMutedPost(post, ['place']), isFalse);
    expect(isMutedPost(post, ['crypto']), isFalse);
    expect(isMutedPost(_post('परीक्षा का तनाव', ''), ['परीक्षा']), isTrue);
    expect(isMutedPost(post, const []), isFalse);
  });

  testWidgets('muting a word hides matching questions', (tester) async {
    final container = await _pumpApp(tester);
    final post = await container
        .read(feedRepositoryProvider)
        .createPost(
          title: 'Thoughts on crypto internships?',
          content: 'Are they worth it?',
          topic: 'career',
        );
    container.read(routerProvider).go('/feed');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-tab-1')));
    await tester.pumpAndSettle();
    expect(find.text('Thoughts on crypto internships?'), findsOneWidget);

    expect(container.read(mutedWordsProvider.notifier).add('Crypto'), isTrue);
    expect(container.read(mutedWordsProvider.notifier).add('crypto'), isFalse);
    await tester.pumpAndSettle();
    expect(find.text('Thoughts on crypto internships?'), findsNothing);
    expect(find.text(AppStrings.mutedHidden(1)), findsOneWidget);

    container.read(mutedWordsProvider.notifier).remove('crypto');
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('post-card-menu-${post.id}')), findsWidgets);
  });

  testWidgets('the asker sees insights; free shows the Premium invite', (
    tester,
  ) async {
    final container = await _pumpApp(tester);
    final post = await container
        .read(feedRepositoryProvider)
        .createPost(
          title: 'How do I start open source?',
          content: 'First contribution tips?',
          topic: 'projects',
        );
    container.read(routerProvider).go('/feed/${post.id}');
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.insightsLine(14, 3)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('post-insights-strip')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.postInsightsTitle), findsOneWidget);
    expect(find.text('14'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('insights-premium-invite')),
      findsOneWidget,
    );
  });
}
