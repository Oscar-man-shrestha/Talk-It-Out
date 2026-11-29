import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk_it_out/app/app.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/app/router.dart';
import 'package:talk_it_out/core/api/dio_provider.dart';
import 'package:talk_it_out/core/assist/assist_repository.dart';
import 'package:talk_it_out/core/mock/mock_controls.dart';
import 'package:talk_it_out/core/storage/token_store.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/features/profile/resume_import.dart';

void main() {
  test('resume suggestions parse and drop incomplete entries', () {
    final s = ResumeSuggestions.fromJson({
      'headline': 'Backend engineer',
      'skills': ['Go', 7, 'SQL'],
      'experiences': [
        {
          'title': 'Engineer',
          'company': 'Acme',
          'start_date': '2022-01-01',
          'end_date': null,
          'is_current': true,
        },
        {'title': '', 'company': 'NoTitle', 'start_date': '2020-01-01'},
      ],
      'educations': [
        {'school': 'IIT Madras', 'start_year': 2014, 'end_year': 2018},
        {'school': ''},
      ],
    });
    expect(s.skills, ['Go', 'SQL']);
    expect(s.experiences.single.isCurrent, isTrue);
    expect(s.experiences.single.startDate, DateTime(2022));
    expect(s.educations.single.endYear, 2018);
    expect(s.isEmpty, isFalse);
  });

  testWidgets('read a resume, untick one job, add the rest to the profile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1600);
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
        ],
        child: const TalkItOutApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TalkItOutApp)),
    );
    container.read(routerProvider).go('/profile');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('resume-import')), findsOneWidget);

    final before = await container
        .read(profileRepositoryProvider)
        .getMyProfile();
    final context = tester.element(find.byKey(const ValueKey('resume-import')));
    final done = reviewResume(
      context,
      bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2d]),
      filename: 'cv.pdf',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('resume-review')), findsOneWidget);
    expect(find.text('Product Manager · Acme Analytics'), findsOneWidget);
    expect(find.text('IIT Madras'), findsOneWidget);

    // Leave out the older job.
    await tester.tap(find.text('Business Analyst · Zeta Corp'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('resume-apply')));
    await tester.pumpAndSettle();
    await done;

    final after = await container
        .read(profileRepositoryProvider)
        .getMyProfile();
    expect(after.experiences.map((e) => e.company), contains('Acme Analytics'));
    expect(
      after.experiences.map((e) => e.company),
      isNot(contains('Zeta Corp')),
    );
    expect(after.educations.map((e) => e.school), contains('IIT Madras'));
    expect(after.skills.length, greaterThanOrEqualTo(before.skills.length));
    expect(find.textContaining('to your profile'), findsOneWidget);
    expect(AppStrings.resumeApply(0), 'Nothing selected');
    await tester.pumpWidget(const SizedBox());
  });
}
