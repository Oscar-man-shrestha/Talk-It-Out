import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk_it_out/app/app.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/app/router.dart';
import 'package:talk_it_out/core/api/dio_provider.dart';
import 'package:talk_it_out/core/mock/mock_controls.dart';
import 'package:talk_it_out/core/mock/mock_ids.dart';
import 'package:talk_it_out/core/storage/token_store.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/person_avatar.dart';
import 'package:talk_it_out/features/discovery/discovery_providers.dart';

/// Run 158: the person who asked a question can delete it from the feed
/// card and sees Edit and Delete under it; questions and answers show the
/// people's photos (initials when they have none).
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
      ],
      child: const TalkItOutApp(),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(TalkItOutApp)));
}

void main() {
  testWidgets('the asker sees Edit and Delete under their question', (
    tester,
  ) async {
    final container = await _pumpApp(tester);
    final post = await container
        .read(feedRepositoryProvider)
        .createPost(
          title: 'How do I prepare for system design rounds?',
          content: 'Two months left before placements.',
          topic: 'career',
        );
    container.read(routerProvider).go('/feed/${post.id}');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('owner-actions')), findsOneWidget);
    expect(find.byKey(const ValueKey('owner-delete-question')), findsOneWidget);
    // The asker's avatar (photo or initials) is the shared avatar.
    expect(find.byType(PersonAvatar), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('owner-delete-question')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.delete).last);
    await tester.pumpAndSettle();
    final left = await container.read(feedRepositoryProvider).listPosts();
    expect(left.items.where((p) => p.id == post.id), isEmpty);
  });

  testWidgets('your own feed card has a menu with Delete', (tester) async {
    final container = await _pumpApp(tester);
    final post = await container
        .read(feedRepositoryProvider)
        .createPost(
          title: 'Best way to learn Flutter animations?',
          content: 'Looking for practical resources.',
          topic: 'engineering',
        );
    // Skip the first-run interest picker.
    container.read(interestPromptShownProvider.notifier).set();
    container.read(routerProvider).go('/feed');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-tab-1')));
    await tester.pumpAndSettle();

    final menu = find.byKey(ValueKey('post-card-menu-${post.id}'));
    await tester.scrollUntilVisible(
      menu,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('post-card-delete-${post.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-delete-question')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.questionDeleted), findsOneWidget);
    final left = await container.read(feedRepositoryProvider).listPosts();
    expect(left.items.where((p) => p.id == post.id), isEmpty);
    // Someone else's question has no delete menu on its card.
    expect(
      find.byKey(const ValueKey('post-card-menu-${MockIds.retroPost}')),
      findsNothing,
    );
  });
}
