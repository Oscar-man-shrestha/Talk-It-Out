import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/core/ui/skeleton.dart';
import 'package:talk_it_out/features/discovery/discovery_providers.dart';
import 'package:talk_it_out/features/feed/data/post_insights.dart';

/// "Seen by 14 · 3 saves" under your own question (Run 159). Tap for the
/// full insights.
class PostInsightsStrip extends ConsumerWidget {
  const PostInsightsStrip({required this.postId, super.key});

  final String postId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final insights = ref.watch(postInsightsProvider(postId)).value;
    if (insights == null) return const SizedBox.shrink();
    return InkWell(
      key: const ValueKey('post-insights-strip'),
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        tapFeedback();
        showPostInsights(context, postId);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          children: [
            Icon(PhosphorIconsRegular.chartLineUp, size: 16, color: Brand.ink),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                AppStrings.insightsLine(insights.views, insights.saves),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Brand.ink,
                ),
              ),
            ),
            Text(
              AppStrings.insightsOpen,
              style: TextStyle(fontSize: 12.5, color: Brand.inkSoft),
            ),
            Icon(
              PhosphorIconsRegular.caretRight,
              size: 14,
              color: Brand.inkSoft,
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showPostInsights(BuildContext context, String postId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Brand.canvas,
    builder: (_) => _InsightsSheet(postId: postId),
  );
}

class _InsightsSheet extends ConsumerWidget {
  const _InsightsSheet({required this.postId});

  final String postId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(postInsightsProvider(postId));
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: async.when(
            loading: () => const SkeletonCards(count: 2),
            error: (e, _) => Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                e is RepositoryException ? e.message : AppStrings.errorGeneric,
                style: TextStyle(color: Brand.inkSoft),
              ),
            ),
            data: (i) => _Body(insights: i),
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.insights});

  final PostInsights insights;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('post-insights-sheet'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppStrings.postInsightsTitle,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: Brand.ink,
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            _Number(AppStrings.insightsOpened, insights.views),
            const SizedBox(width: 8),
            _Number(AppStrings.insightsSaves, insights.saves),
            const SizedBox(width: 8),
            _Number(AppStrings.insightsLikes, insights.likes),
            const SizedBox(width: 8),
            _Number(AppStrings.insightsAnswers, insights.answers),
          ],
        ),
        const SizedBox(height: 18),
        if (insights.premium) ...[
          if (insights.viewsByDay case final days?) _Week(days: days),
          const SizedBox(height: 18),
          _Audience(insights: insights),
        ] else
          const _PremiumInvite(),
        const SizedBox(height: 14),
        Text(
          AppStrings.postInsightsPrivacy,
          style: TextStyle(fontSize: 11.5, height: 1.4, color: Brand.inkFaint),
        ),
      ],
    );
  }
}

class _Number extends StatelessWidget {
  const _Number(this.label, this.value);

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: Brand.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Brand.border),
        ),
        child: Column(
          children: [
            AnimatedCount(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: Brand.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: Brand.inkSoft),
            ),
          ],
        ),
      ),
    );
  }
}

class _Week extends StatelessWidget {
  const _Week({required this.days});

  final List<({String day, int views})> days;

  @override
  Widget build(BuildContext context) {
    final most = days.fold<int>(1, (m, d) => d.views > m ? d.views : m);
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppStrings.insightsWeek,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Brand.ink,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 110,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final d in days)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          '${d.views}',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Brand.inkSoft,
                          ),
                        ),
                        const SizedBox(height: 3),
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: d.views / most),
                          duration: Motion.slow,
                          curve: Curves.easeOutCubic,
                          builder: (context, t, _) => Container(
                            height: 6 + 64 * t,
                            decoration: BoxDecoration(
                              color: Brand.accent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          names[(DateTime.tryParse(d.day)?.weekday ?? 1) - 1],
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Brand.inkFaint,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Audience extends StatelessWidget {
  const _Audience({required this.insights});

  final PostInsights insights;

  @override
  Widget build(BuildContext context) {
    final groups = insights.audience;
    final total = insights.audienceTotal ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppStrings.insightsAudience,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Brand.ink,
          ),
        ),
        const SizedBox(height: 8),
        if (groups == null || total == 0)
          Text(
            AppStrings.insightsAudienceSoon,
            style: TextStyle(fontSize: 12.5, color: Brand.inkSoft),
          )
        else
          for (final g in groups)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 130,
                    child: Text(
                      g.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: Brand.ink),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: g.people / total,
                        minHeight: 8,
                        backgroundColor: Brand.muted,
                        color: Brand.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${(g.people * 100 / total).round()}%',
                    style: TextStyle(fontSize: 12, color: Brand.inkSoft),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class _PremiumInvite extends StatelessWidget {
  const _PremiumInvite();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('insights-premium-invite'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF151413),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(
            PhosphorIconsFill.crown,
            size: 22,
            color: Color(0xFFE9C46A),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              AppStrings.insightsPremiumInvite,
              style: TextStyle(fontSize: 13, height: 1.4, color: Colors.white),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              context.push('/premium');
            },
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFF1ECE2),
              foregroundColor: const Color(0xFF151413),
            ),
            child: const Text(AppStrings.insightsSeePremium),
          ),
        ],
      ),
    );
  }
}
