import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/person_avatar.dart';
import 'package:talk_it_out/core/ui/premium_badge.dart';
import 'package:talk_it_out/core/ui/rail_layout.dart';
import 'package:talk_it_out/features/discovery/data/discovery_models.dart';
import 'package:talk_it_out/features/discovery/discovery_providers.dart';
import 'package:talk_it_out/features/discovery/person_profile_screen.dart';
import 'package:talk_it_out/features/feed/data/post.dart';

/// Questions like this one, found by meaning (Run 160).
final relatedQuestionsProvider = FutureProvider.autoDispose
    .family<List<SimilarQuestion>, Post>((ref, post) async {
      final items = await ref
          .watch(discoveryRepositoryProvider)
          .similarQuestions(title: post.title, content: post.content);
      return [
        for (final q in items)
          if (q.id != post.id) q,
      ];
    });

/// The right rail beside a question on wide screens (Run 160): who asked
/// it, related questions and this week's top helpers.
class QuestionRail extends StatelessWidget {
  const QuestionRail({required this.post, super.key});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const ValueKey('question-rail'),
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 40),
      children: [
        _AskedBy(post: post),
        _Related(post: post),
        const TopHelpersCard(),
      ],
    );
  }
}

class _AskedBy extends ConsumerWidget {
  const _AskedBy({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final author = post.author;
    return RailCard(
      title: 'Asked by',
      icon: PhosphorIconsRegular.user,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => openPerson(context, ref, author.id),
        child: Row(
          children: [
            PersonAvatar(
              name: author.name,
              url: author.avatarUrl,
              size: 48,
              premium: author.premium,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          author.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: Brand.ink,
                          ),
                        ),
                      ),
                      if (author.premium) ...[
                        const SizedBox(width: 4),
                        const PremiumBadge(size: 14),
                      ],
                    ],
                  ),
                  if (author.username case final handle?)
                    Text(
                      '@$handle',
                      style: TextStyle(fontSize: 12.5, color: Brand.inkSoft),
                    ),
                ],
              ),
            ),
            Icon(
              PhosphorIconsRegular.caretRight,
              size: 16,
              color: Brand.inkSoft,
            ),
          ],
        ),
      ),
    );
  }
}

class _Related extends ConsumerWidget {
  const _Related({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(relatedQuestionsProvider(post)).value ?? const [];
    if (items.isEmpty) return const SizedBox.shrink();
    return RailCard(
      title: 'Related questions',
      icon: PhosphorIconsRegular.listBullets,
      child: Column(
        children: [
          for (final q in items.take(5))
            InkWell(
              key: ValueKey('related-${q.id}'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => context.push('/feed/${q.id}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        q.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          fontWeight: FontWeight.w600,
                          color: Brand.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      q.commentCount == 1
                          ? '1 answer'
                          : '${q.commentCount} answers',
                      style: TextStyle(fontSize: 11.5, color: Brand.inkSoft),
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

class TopHelpersCard extends ConsumerWidget {
  const TopHelpersCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final helpers = ref.watch(topHelpersProvider).value ?? const [];
    if (helpers.isEmpty) return const SizedBox.shrink();
    return RailCard(
      title: 'Top helpers this week',
      icon: PhosphorIconsRegular.trophy,
      child: Column(
        children: [
          for (final (i, h) in helpers.take(5).indexed)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => openPerson(context, ref, h.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 18,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Brand.inkSoft,
                        ),
                      ),
                    ),
                    PersonAvatar(name: h.name, url: h.avatarUrl, size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        h.isMe ? 'You' : h.name,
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
                      '${h.points} pts',
                      style: TextStyle(fontSize: 12, color: Brand.inkSoft),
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
