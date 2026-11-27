import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/api/dio_provider.dart';
import 'package:talk_it_out/core/mock/mock_controls.dart';
import 'package:talk_it_out/core/storage/token_store.dart';
import 'package:talk_it_out/core/ui/image_crop_dialog.dart';
import 'package:talk_it_out/core/ui/premium_badge.dart';
import 'package:talk_it_out/features/discovery/data/discovery_models.dart';
import 'package:talk_it_out/features/discovery/find_people_screen.dart';
import 'package:talk_it_out/features/discovery/interest_picker_screen.dart';
import 'package:talk_it_out/features/discovery/person_profile_screen.dart';
import 'package:talk_it_out/features/discovery/recent_people.dart';

/// Run 147: Find people, own-words interests, the verified tick on
/// profiles, and cropping photos.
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
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: home),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('profile JSON carries the tick and the post count', () {
    final p = PersonProfile.fromJson({
      'user': {'id': 'u2', 'name': 'Rohan'},
      'premium': true,
      'post_count': 7,
    });
    expect(p.premium, isTrue);
    expect(p.postCount, 7);
    final plain = PersonProfile.fromJson({
      'user': {'id': 'u3', 'name': 'Asha'},
    });
    expect(plain.premium, isFalse);
    expect(plain.postCount, 0);
  });

  testWidgets('Find people: my branch first, then filter by tech', (
    tester,
  ) async {
    final container = _container();
    await _pump(tester, container, const FindPeopleScreen());
    expect(find.byKey(const ValueKey('person-u2')), findsOneWidget);
    expect(find.byKey(const ValueKey('person-u8')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('branch-mine')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('person-u2')), findsOneWidget);
    expect(find.byKey(const ValueKey('person-u8')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('branch-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tech-nlp')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('person-u2')), findsOneWidget);
    expect(find.byKey(const ValueKey('person-u8')), findsNothing);
    // Near me keeps only people in your city (Bangalore in the demo).
    await tester.tap(find.byKey(const ValueKey('tech-nlp')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('near-me')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('person-u9')), findsOneWidget);
    expect(find.byKey(const ValueKey('person-u5')), findsNothing);
    expect(find.text('Near you'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('near-me')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tech-nlp')));
    await tester.pumpAndSettle();
    // Rohan is Premium, so the card shows the tick.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('person-u2')),
        matching: find.byType(PremiumBadge),
      ),
      findsOneWidget,
    );
  });

  testWidgets('own-words interests count toward the minimum and save', (
    tester,
  ) async {
    final container = _container();
    await _pump(tester, container, const InterestPickerScreen(firstRun: true));
    for (final id in ['career_growth', 'wellbeing']) {
      await tester.ensureVisible(find.byKey(ValueKey('interest-$id')));
      await tester.tap(find.byKey(ValueKey('interest-$id')));
      await tester.pump();
    }
    await tester.ensureVisible(find.byKey(const ValueKey('interests-custom')));
    await tester.enterText(
      find.byKey(const ValueKey('interests-custom')),
      'Graph neural networks',
    );
    await tester.tap(find.byKey(const ValueKey('interests-custom-add')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('interest-custom-Graph neural networks')),
      findsOneWidget,
    );
    expect(find.text('3 picked'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('interests-continue')));
    await tester.pumpAndSettle();
    final saved = await container
        .read(discoveryRepositoryProvider)
        .getInterests();
    expect(saved.custom, ['Graph neural networks']);
  });

  testWidgets('popular interests: one tap adds the shared spelling', (
    tester,
  ) async {
    final container = _container();
    await _pump(tester, container, const InterestPickerScreen(firstRun: true));
    expect(find.text('Popular with others'), findsOneWidget);
    // Typing "cars" takes the shared spelling "Cars", once.
    await tester.ensureVisible(find.byKey(const ValueKey('interests-custom')));
    await tester.enterText(
      find.byKey(const ValueKey('interests-custom')),
      'cars',
    );
    await tester.tap(find.byKey(const ValueKey('interests-custom-add')));
    await tester.pump();
    expect(find.byKey(const ValueKey('interest-custom-Cars')), findsOneWidget);
    expect(find.byKey(const ValueKey('interest-popular-Cars')), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('interests-custom')),
      'Car',
    );
    await tester.tap(find.byKey(const ValueKey('interests-custom-add')));
    await tester.pump();
    expect(find.byKey(const ValueKey('interest-custom-Cars')), findsOneWidget);
    expect(find.byKey(const ValueKey('interest-custom-Car')), findsNothing);
    // Tapping a popular one adds it.
    await tester.ensureVisible(
      find.byKey(const ValueKey('interest-popular-Robotics')),
    );
    await tester.tap(find.byKey(const ValueKey('interest-popular-Robotics')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('interest-custom-Robotics')),
      findsOneWidget,
    );
    expect(interestKey('Cars '), interestKey('car'));
  });

  testWidgets('a Premium person shows the tick and a Posts count', (
    tester,
  ) async {
    final container = _container();
    await _pump(tester, container, const PersonProfileScreen(userId: 'u2'));
    expect(find.byType(PremiumBadge), findsWidgets);
    expect(find.textContaining('Posts · '), findsOneWidget);
    expect(find.textContaining('Likes', findRichText: true), findsOneWidget);
  });

  testWidgets('crop opens, zooms with the slider, and cancels', (tester) async {
    final png = await tester.runAsync(() async {
      final rec = ui.PictureRecorder();
      Canvas(rec).drawRect(
        const Rect.fromLTWH(0, 0, 300, 200),
        Paint()..color = const Color(0xFF3366FF),
      );
      final img = await rec.endRecording().toImage(300, 200);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    });
    final url = 'data:image/png;base64,${base64Encode(png!)}';

    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    Future<String?>? result;
    await tester.runAsync(() async {
      result = cropImageDataUrl(ctx, url, round: true, outputWidth: 64);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('crop-dialog')), findsOneWidget);

    // Zoom with the slider, then cancel: nothing is returned. (The PNG
    // snapshot itself needs a real renderer; it is checked in the browser.)
    await tester.drag(
      find.byKey(const ValueKey('crop-zoom')),
      const Offset(80, 0),
    );
    await tester.pump();
    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey('crop-zoom')),
    );
    expect(slider.value, greaterThan(1));
    await tester.tap(find.byKey(const ValueKey('crop-cancel')));
    await tester.pumpAndSettle();
    // The future began in real async (decoding), so finish it there too.
    final out = await tester.runAsync(
      () => result!.timeout(const Duration(seconds: 5)),
    );
    expect(out, isNull);
    expect(find.byKey(const ValueKey('crop-dialog')), findsNothing);
  });
}
