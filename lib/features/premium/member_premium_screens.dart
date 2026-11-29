import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/back_disc.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/large_title_header.dart';
import 'package:talk_it_out/core/ui/page_padding.dart';
import 'package:talk_it_out/features/groups/data/group_repository.dart';
import 'package:talk_it_out/features/premium/data/member_premium.dart';
import 'package:talk_it_out/features/premium/premium_providers.dart';

// Premium for every member (Run 133, API.md 77-80): the daily digest,
// "Your voice", scheduled messages and reminders, and the writing coach.

const _gold = Color(0xFFC9A227);
Color get _goldTint => Brand.goldSoft;
Color get _goldInk => Brand.goldInk;

final digestProvider = FutureProvider.autoDispose<Digest>(
  (ref) => ref.watch(memberPremiumRepositoryProvider).digest(),
);
final voiceStatsProvider = FutureProvider.autoDispose<VoiceStats>(
  (ref) => ref.watch(memberPremiumRepositoryProvider).stats(),
);
final scheduledProvider = FutureProvider.autoDispose<List<ScheduledMessage>>(
  (ref) => ref.watch(memberPremiumRepositoryProvider).scheduled(),
);
final remindersProvider = FutureProvider.autoDispose<List<Reminder>>(
  (ref) => ref.watch(memberPremiumRepositoryProvider).reminders(),
);

String _errorText(Object? e) =>
    e is RepositoryException ? e.message : AppStrings.errorGeneric;

String _when(DateTime t) {
  final local = t.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final m = local.minute.toString().padLeft(2, '0');
  final clock = '$h:$m ${local.hour < 12 ? 'AM' : 'PM'}';
  final diff = day.difference(today).inDays;
  if (diff == 0) return 'Today, $clock';
  if (diff == 1) return 'Tomorrow, $clock';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${local.day} ${months[local.month - 1]}, $clock';
}

// ─── Shared pieces ───────────────────────────────────────────────────────────

/// A small gold "Premium" tag.
class PremiumTag extends StatelessWidget {
  const PremiumTag({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: _goldTint,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _gold),
      ),
      child: Text(
        'Premium',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: _goldInk,
        ),
      ),
    );
  }
}

/// Explains a Premium feature and links to the Premium page.
Future<void> showPremiumUpsell(
  BuildContext context, {
  required String feature,
  required String body,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: Brand.card,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          key: const ValueKey('premium-upsell'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: _goldTint,
                shape: BoxShape.circle,
                border: Border.all(color: _gold),
              ),
              child: const Icon(PhosphorIconsFill.crown, color: _gold),
            ),
            const SizedBox(height: 14),
            Text(
              feature,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              style: TextStyle(
                fontSize: 15,
                height: 22 / 15,
                color: Brand.inkSoft,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('premium-upsell-cta'),
                onPressed: () {
                  Navigator.of(sheet).pop();
                  context.push('/premium');
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: const Text(AppStrings.premiumUpsellCta),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Shows [child] to Premium members and a teaser to everyone else.
class _PremiumOnly extends ConsumerWidget {
  const _PremiumOnly({
    required this.feature,
    required this.body,
    required this.icon,
    required this.child,
  });

  final String feature;
  final String body;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isPremiumProvider)) return child;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            key: const ValueKey('premium-teaser'),
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: _goldTint,
                  shape: BoxShape.circle,
                  border: Border.all(color: _gold),
                ),
                child: Icon(icon, color: _gold, size: 28),
              ),
              const SizedBox(height: 16),
              Text(
                feature,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: Brand.inkSoft),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => context.push('/premium'),
                icon: const Icon(PhosphorIconsFill.crown, size: 18),
                label: const Text(AppStrings.premiumUnlock),
                style: FilledButton.styleFrom(minimumSize: const Size(220, 52)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Async<T> extends StatelessWidget {
  const _Async({
    required this.value,
    required this.onRetry,
    required this.builder,
  });

  final AsyncValue<T> value;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    return value.when(
      data: builder,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_errorText(e), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: onRetry,
                child: const Text(AppStrings.retry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

AppBar _bar(BuildContext context, String title, String caption) => AppBar(
  leading: IconButton(
    tooltip: 'Back',
    icon: const BackDisc(),
    onPressed: () => context.canPop() ? context.pop() : context.go('/profile'),
  ),
  toolbarHeight: 64,
  title: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        caption,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w400,
          color: Brand.inkSoft,
        ),
      ),
      Text(title),
    ],
  ),
);

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding});

  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Brand.border),
      ),
      child: child,
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, this.dark = false});

  final String value;
  final String label;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 26,
            height: 1.1,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
            color: dark ? Brand.onAccent : Brand.ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            color: dark ? const Color(0xB3FFFFFF) : Brand.inkSoft,
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
    ),
  );
}

// ─── Digest ──────────────────────────────────────────────────────────────────

class DigestScreen extends ConsumerWidget {
  const DigestScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hPad = pageHPad(MediaQuery.sizeOf(context).width, maxContent: 760);
    return Scaffold(
      backgroundColor: Brand.soft,
      appBar: _bar(context, AppStrings.digestTitle, AppStrings.digestSubtitle),
      body: _PremiumOnly(
        feature: AppStrings.digestTitle,
        body: 'One summary of everything new across your groups: highlights, open questions and what waits for you.',
        icon: PhosphorIconsRegular.newspaperClipping,
        child: _Async(
          value: ref.watch(digestProvider),
          onRetry: () => ref.invalidate(digestProvider),
          builder: (d) => RefreshIndicator(
            onRefresh: () async => ref.invalidate(digestProvider),
            child: ListView(
              padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 40),
              children: [
                _DigestHero(digest: d),
                if (d.groups.isEmpty) ...[
                  const SizedBox(height: 40),
                  Center(
                    child: Text(
                      AppStrings.digestEmpty,
                      style: TextStyle(color: Brand.inkSoft),
                    ),
                  ),
                ],
                for (final g in d.groups) ...[
                  const SizedBox(height: 12),
                  _DigestGroupCard(group: g),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DigestHero extends StatelessWidget {
  const _DigestHero({required this.digest});
  final Digest digest;

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greet = hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    return Container(
      key: const ValueKey('digest-hero'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Brand.accent,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$greet. Here is your last ${digest.hours} hours.',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: Brand.onAccent,
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 28,
            runSpacing: 14,
            children: [
              _Stat(
                value: '${digest.totalNewMessages}',
                label: AppStrings.digestNewMessages,
                dark: true,
              ),
              _Stat(
                value: '${digest.activeGroups}',
                label: AppStrings.digestActiveGroups,
                dark: true,
              ),
              if (digest.toReview > 0)
                _Stat(
                  value: '${digest.toReview}',
                  label: AppStrings.digestToReview,
                  dark: true,
                ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0x1AFFFFFF),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${AppStrings.digestYourMessages}: ${digest.myPending} waiting · '
              '${digest.myAccepted} approved · ${digest.myRejected} not approved'
              '${digest.remindersDue > 0 ? ' · ${digest.remindersDue} reminders today' : ''}',
              style: TextStyle(fontSize: 13, color: Brand.onAccent),
            ),
          ),
        ],
      ),
    );
  }
}

class _DigestGroupCard extends StatelessWidget {
  const _DigestGroupCard({required this.group});
  final DigestGroup group;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  group.agenda,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Brand.muted,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${group.newMessages} new',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (group.keyTopics.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in group.keyTopics)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Brand.border),
                    ),
                    child: Text(
                      '#$t',
                      style: TextStyle(fontSize: 12, color: Brand.inkSoft),
                    ),
                  ),
              ],
            ),
          ],
          if (group.highlights.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              AppStrings.digestHighlights,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Brand.inkSoft,
              ),
            ),
            for (final h in group.highlights)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: 7, right: 8),
                      child: CircleAvatar(
                        radius: 2.5,
                        backgroundColor: Brand.accent,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        h,
                        style: const TextStyle(fontSize: 14.5, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (group.openQuestions.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              AppStrings.digestQuestions,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Brand.inkSoft,
              ),
            ),
            for (final q in group.openQuestions)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      PhosphorIconsRegular.question,
                      size: 16,
                      color: Brand.inkSoft,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(q, style: const TextStyle(fontSize: 14.5)),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => context.go('/groups/${group.groupId}'),
                  child: const Text(AppStrings.digestOpen),
                ),
              ),
              if ((group.waitingForReview ?? 0) > 0) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () =>
                        context.go('/groups/${group.groupId}/review'),
                    child: Text(
                      '${AppStrings.digestReview} (${group.waitingForReview})',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Your voice ──────────────────────────────────────────────────────────────

class VoiceStatsScreen extends ConsumerWidget {
  const VoiceStatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hPad = pageHPad(MediaQuery.sizeOf(context).width, maxContent: 760);
    return Scaffold(
      backgroundColor: Brand.soft,
      appBar: _bar(context, AppStrings.voiceTitle, 'Private to you'),
      body: _PremiumOnly(
        feature: AppStrings.voiceTitle,
        body: AppStrings.voiceSubtitle,
        icon: PhosphorIconsRegular.chartLineUp,
        child: _Async(
          value: ref.watch(voiceStatsProvider),
          onRetry: () => ref.invalidate(voiceStatsProvider),
          builder: (s) => ListView(
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 40),
            children: [
              if (s.sent == 0)
                const _Card(child: Text(AppStrings.voiceEmpty))
              else ...[
                _VoiceHero(stats: s),
                const _SectionTitle(AppStrings.voiceWeeks),
                _Card(child: _WeekBars(weeks: s.weeks)),
                const _SectionTitle(AppStrings.voiceGroups),
                _Card(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 8,
                  ),
                  child: Column(
                    children: [
                      for (final g in s.groups)
                        _GroupBar(
                          group: g,
                          max: s.groups.map((e) => e.sent).fold(1, math.max),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Your saved tone: ${AppStrings.toneLabels[s.rewriteTone] ?? s.rewriteTone}. '
                  '${AppStrings.voiceSubtitle}',
                  style: TextStyle(fontSize: 12.5, color: Brand.inkSoft),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _VoiceHero extends StatelessWidget {
  const _VoiceHero({required this.stats});
  final VoiceStats stats;

  @override
  Widget build(BuildContext context) {
    final rate = stats.acceptanceRate;
    String minutes(int? m) {
      if (m == null) return '–';
      if (m < 60) return '$m min';
      final h = m ~/ 60;
      return m % 60 == 0 ? '$h h' : '$h h ${m % 60} min';
    }

    return Column(
      key: const ValueKey('voice-hero'),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Brand.accent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 86,
                height: 86,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: rate ?? 0,
                        strokeWidth: 8,
                        backgroundColor: const Color(0x33FFFFFF),
                        color: Brand.onAccent,
                      ),
                    ),
                    Text(
                      rate == null ? '–' : '${(rate * 100).round()}%',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Brand.onAccent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Approved by controllers',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: Brand.onAccent,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Of your messages that were reviewed.',
                      style: TextStyle(fontSize: 13, color: Color(0xB3FFFFFF)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _Card(
                child: _Stat(
                  value: '${stats.sent}',
                  label: AppStrings.voiceSent,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Card(
                child: _Stat(
                  value: minutes(stats.medianWaitMinutes),
                  label: AppStrings.voiceWait,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _Card(
                child: _Stat(
                  value: stats.meaningKept == null
                      ? '–'
                      : '${(stats.meaningKept! * 100).round()}%',
                  label: AppStrings.voiceMeaning,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Card(
                child: _Stat(
                  value: '${stats.anonymous}',
                  label: AppStrings.voiceAnonymous,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _WeekBars extends StatelessWidget {
  const _WeekBars({required this.weeks});
  final List<WeekCount> weeks;

  @override
  Widget build(BuildContext context) {
    final top = weeks.map((w) => w.sent).fold(1, math.max);
    return SizedBox(
      height: 170,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final w in weeks)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      '${w.sent}',
                      style: TextStyle(fontSize: 11, color: Brand.inkSoft),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      height: 90 * w.sent / top + 2,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        color: Brand.muted,
                      ),
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        heightFactor: w.sent == 0 ? 0 : w.accepted / w.sent,
                        widthFactor: 1,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            color: Brand.ink,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${w.weekStart.day}/${w.weekStart.month}',
                      style: TextStyle(fontSize: 10, color: Brand.inkSoft),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _GroupBar extends StatelessWidget {
  const _GroupBar({required this.group, required this.max});
  final GroupCount group;
  final int max;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  group.agenda,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '${group.accepted}/${group.sent} approved',
                style: TextStyle(fontSize: 12.5, color: Brand.inkSoft),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: group.sent / max,
              minHeight: 8,
              backgroundColor: Brand.muted,
              color: Brand.ink,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Scheduled & reminders ───────────────────────────────────────────────────

class LaterScreen extends ConsumerWidget {
  const LaterScreen({super.key});

  Future<void> _cancel(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() action,
    String done,
  ) async {
    try {
      await action();
      ref
        ..invalidate(scheduledProvider)
        ..invalidate(remindersProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_errorText(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hPad = pageHPad(MediaQuery.sizeOf(context).width, maxContent: 760);
    final repo = ref.watch(memberPremiumRepositoryProvider);
    return Scaffold(
      backgroundColor: Brand.soft,
      appBar: _bar(context, AppStrings.laterTitle, 'Send later, never forget'),
      body: _PremiumOnly(
        feature: AppStrings.laterTitle,
        body: 'Schedule a message for the right moment, and get a reminder about any message in your groups.',
        icon: PhosphorIconsRegular.clock,
        child: ListView(
          padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 40),
          children: [
            const _SectionTitle(AppStrings.laterScheduled),
            _Async(
              value: ref.watch(scheduledProvider),
              onRetry: () => ref.invalidate(scheduledProvider),
              builder: (items) => items.isEmpty
                  ? _Card(
                      child: Text(
                        AppStrings.laterNoScheduled,
                        style: TextStyle(color: Brand.inkSoft),
                      ),
                    )
                  : Column(
                      children: [
                        for (final s in items)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _LaterTile(
                              icon: PhosphorIconsRegular.clock,
                              when: _when(s.sendAt),
                              group: s.groupAgenda ?? 'Group',
                              text: s.text,
                              badge: s.isAnonymous ? 'Anonymous' : null,
                              onCancel: () => _cancel(
                                context,
                                ref,
                                () => repo.cancelScheduled(s.id),
                                AppStrings.scheduleCancelled,
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            const _SectionTitle(AppStrings.laterReminders),
            _Async(
              value: ref.watch(remindersProvider),
              onRetry: () => ref.invalidate(remindersProvider),
              builder: (items) => items.isEmpty
                  ? _Card(
                      child: Text(
                        AppStrings.laterNoReminders,
                        style: TextStyle(color: Brand.inkSoft),
                      ),
                    )
                  : Column(
                      children: [
                        for (final r in items)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _LaterTile(
                              icon: PhosphorIconsRegular.alarm,
                              when: _when(r.remindAt),
                              group: r.groupAgenda ?? 'Group',
                              text: r.text ?? 'A message in this group',
                              onOpen: () => context.go('/groups/${r.groupId}'),
                              onCancel: () => _cancel(
                                context,
                                ref,
                                () => repo.cancelReminder(r.id),
                                'Reminder removed.',
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LaterTile extends StatelessWidget {
  const _LaterTile({
    required this.icon,
    required this.when,
    required this.group,
    required this.text,
    required this.onCancel,
    this.badge,
    this.onOpen,
  });

  final IconData icon;
  final String when;
  final String group;
  final String text;
  final String? badge;
  final VoidCallback onCancel;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Brand.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: Brand.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 6, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Brand.accent,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: Brand.onAccent, size: 19),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      when,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      badge == null ? group : '$group · $badge',
                      style: TextStyle(fontSize: 12.5, color: Brand.inkSoft),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      text,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14.5, height: 1.4),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: AppStrings.scheduleCancel,
                onPressed: onCancel,
                icon: const Icon(PhosphorIconsRegular.x, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Pickers ─────────────────────────────────────────────────────────────────

DateTime _at(DateTime day, int hour) =>
    DateTime(day.year, day.month, day.day, hour);

/// Quick times for a reminder or a scheduled send; null when dismissed.
Future<DateTime?> pickLaterTime(
  BuildContext context, {
  required String title,
  String? body,
}) {
  final now = DateTime.now();
  final tonight = now.hour < 19
      ? _at(now, 20)
      : _at(now.add(const Duration(days: 1)), 20);
  final options = <(String, DateTime)>[
    (AppStrings.remindIn1h, now.add(const Duration(hours: 1))),
    (AppStrings.remindTonight, tonight),
    (AppStrings.remindTomorrow, _at(now.add(const Duration(days: 1)), 9)),
    (AppStrings.remindNextWeek, _at(now.add(const Duration(days: 7)), 9)),
  ];
  return showModalBottomSheet<DateTime>(
    context: context,
    showDragHandle: true,
    backgroundColor: Brand.card,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          key: const ValueKey('later-picker'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const PremiumTag(),
              ],
            ),
            if (body != null) ...[
              const SizedBox(height: 6),
              Text(body, style: TextStyle(fontSize: 14, color: Brand.inkSoft)),
            ],
            const SizedBox(height: 10),
            for (final (label, at) in options)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(PhosphorIconsRegular.clock),
                title: Text(label),
                subtitle: Text(_when(at)),
                onTap: () => Navigator.of(sheet).pop(at),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(PhosphorIconsRegular.calendarBlank),
              title: const Text('Pick a date and time'),
              onTap: () async {
                final day = await showDatePicker(
                  context: sheet,
                  firstDate: now,
                  lastDate: now.add(const Duration(days: 29)),
                  initialDate: now,
                );
                if (day == null || !sheet.mounted) return;
                final time = await showTimePicker(
                  context: sheet,
                  initialTime: TimeOfDay.fromDateTime(
                    now.add(const Duration(hours: 1)),
                  ),
                );
                if (time == null || !sheet.mounted) return;
                Navigator.of(sheet).pop(
                  DateTime(
                    day.year,
                    day.month,
                    day.day,
                    time.hour,
                    time.minute,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    ),
  );
}

// ─── Writing coach ───────────────────────────────────────────────────────────

/// The previews the coach made; the chosen one is sent, the rest dropped.
typedef CoachChoice = ({String previewId, String tone});

/// Shows the draft in every tone; returns the chosen preview (or null).
/// Named drafts only: the caller never opens it for an anonymous draft.
Future<CoachChoice?> showWritingCoach(
  BuildContext context, {
  required String groupId,
  required String text,
}) {
  return showModalBottomSheet<CoachChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Brand.card,
    builder: (_) => _CoachSheet(groupId: groupId, text: text),
  );
}

class _CoachSheet extends ConsumerStatefulWidget {
  const _CoachSheet({required this.groupId, required this.text});
  final String groupId;
  final String text;

  @override
  ConsumerState<_CoachSheet> createState() => _CoachSheetState();
}

typedef _ToneState = ({String? previewId, String? text, String? error});

class _CoachSheetState extends ConsumerState<_CoachSheet> {
  static const _tones = ['professional', 'direct', 'socratic', 'empathetic'];
  final Map<String, _ToneState> _state = {
    for (final t in _tones) t: (previewId: null, text: null, error: null),
  };
  String? _chosen;
  var _closed = false;
  late final GroupRepository _repo;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(groupRepositoryProvider);
    for (final t in _tones) {
      unawaited(_run(t));
    }
  }

  @override
  void dispose() {
    _closed = true;
    // Drop the previews nobody picked.
    for (final t in _tones) {
      final id = _state[t]!.previewId;
      if (id != null && t != _chosen) {
        unawaited(_repo.discardPreview(widget.groupId, id).catchError((_) {}));
      }
    }
    super.dispose();
  }

  Future<void> _run(String tone) async {
    final repo = _repo;
    try {
      final id = await repo.requestPreview(
        widget.groupId,
        text: widget.text,
        isAnonymous: false,
        tone: tone,
      );
      if (_closed) return;
      setState(() => _state[tone] = (previewId: id, text: null, error: null));
      for (var i = 0; i < 90 && !_closed; i++) {
        final p = await repo.getPreview(widget.groupId, id);
        if (_closed) return;
        if (p.ready || p.failed) {
          setState(
            () => _state[tone] = (
              previewId: id,
              text: p.ready ? p.rewrittenText : null,
              error: p.failed ? AppStrings.coachFailed : null,
            ),
          );
          return;
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    } catch (e) {
      if (_closed) return;
      setState(
        () =>
            _state[tone] = (previewId: null, text: null, error: _errorText(e)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: ListView(
          key: const ValueKey('writing-coach'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            const Row(
              children: [
                Icon(PhosphorIconsRegular.sparkle, size: 20),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    AppStrings.coachTitle,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                ),
                PremiumTag(),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              AppStrings.coachBody,
              style: TextStyle(fontSize: 14, color: Brand.inkSoft),
            ),
            const SizedBox(height: 14),
            for (final t in _tones) ...[
              _ToneCard(
                tone: t,
                state: _state[t]!,
                onSend: _state[t]!.text == null
                    ? null
                    : () {
                        _chosen = t;
                        Navigator.of(context)
                            .pop((previewId: _state[t]!.previewId!, tone: t));
                      },
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

class _ToneCard extends StatelessWidget {
  const _ToneCard({required this.tone, required this.state, this.onSend});

  final String tone;
  final _ToneState state;
  final VoidCallback? onSend;

  @override
  Widget build(BuildContext context) {
    final ready = state.text != null;
    return Container(
      key: ValueKey('coach-$tone'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ready ? Brand.card : Brand.soft,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Brand.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                AppStrings.toneLabels[tone]!,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  AppStrings.toneHints[tone]!,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: Brand.inkSoft),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (state.error != null)
            Text(state.error!, style: TextStyle(color: Brand.inkSoft))
          else if (!ready)
            Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text(
                  AppStrings.coachWorking,
                  style: TextStyle(color: Brand.inkSoft),
                ),
              ],
            )
          else ...[
            Text(
              state.text!,
              style: const TextStyle(fontSize: 15, height: 22 / 15),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: ValueKey('coach-send-$tone'),
                onPressed: onSend,
                icon: const Icon(
                  PhosphorIconsRegular.paperPlaneRight,
                  size: 16,
                ),
                label: const Text(AppStrings.coachSendThis),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ─── Entry points ────────────────────────────────────────────────────────────

/// The digest button in the Groups header.
class DigestHeaderButton extends StatelessWidget {
  const DigestHeaderButton({super.key});

  @override
  Widget build(BuildContext context) {
    return HeaderIconButton(
      key: const ValueKey('digest-button'),
      tooltip: AppStrings.digestTitle,
      onPressed: () => context.push('/digest'),
      icon: PhosphorIconsRegular.newspaperClipping,
    );
  }
}

/// The Premium tools in the wide-screen sidebar, always one click away.
class SidebarPremiumTools extends ConsumerWidget {
  const SidebarPremiumTools({this.showTitle = true, super.key});

  /// False inside the sidebar's Premium panel, which has its own title.
  final bool showTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final premium = ref.watch(isPremiumProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle)
          Padding(
            padding: EdgeInsets.fromLTRB(10, 0, 10, 6),
            child: Text(
              AppStrings.premiumToolsTitle,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
                color: Brand.inkFaint,
              ),
            ),
          ),
        for (final (icon, label, sub, route) in const [
          (
            PhosphorIconsRegular.newspaperClipping,
            AppStrings.digestTitle,
            'Today across your groups',
            '/digest',
          ),
          (
            PhosphorIconsRegular.chartLineUp,
            AppStrings.voiceTitle,
            'How your messages land',
            '/voice',
          ),
          (
            PhosphorIconsRegular.clock,
            'Scheduled',
            'Send later and reminders',
            '/later',
          ),
        ])
          _ToolLink(
            key: ValueKey('sidebar-$route'),
            icon: icon,
            label: label,
            sub: sub,
            locked: !premium,
            onTap: () => context.push(route),
          ),
      ],
    );
  }
}

class _ToolLink extends StatefulWidget {
  const _ToolLink({
    required this.icon,
    required this.label,
    required this.sub,
    required this.locked,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final String sub;
  final bool locked;
  final VoidCallback onTap;

  @override
  State<_ToolLink> createState() => _ToolLinkState();
}

class _ToolLinkState extends State<_ToolLink> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(bottom: 2),
        decoration: BoxDecoration(
          color: _hover ? Brand.card : Colors.transparent,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: _hover ? Brand.border : Colors.transparent),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: _hover ? Brand.ink : Brand.card,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    widget.icon,
                    size: 16,
                    color: _hover ? Brand.onAccent : Brand.ink,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: Brand.ink,
                        ),
                      ),
                      Text(
                        widget.sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: Brand.inkSoft),
                      ),
                    ],
                  ),
                ),
                if (widget.locked)
                  const Icon(PhosphorIconsFill.crown, size: 13, color: _gold)
                else
                  AnimatedOpacity(
                    opacity: _hover ? 1 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: Icon(
                      PhosphorIconsRegular.caretRight,
                      size: 13,
                      color: Brand.inkSoft,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
