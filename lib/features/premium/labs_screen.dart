import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/depth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/page_padding.dart';
import 'package:talk_it_out/features/premium/data/extras_repository.dart';
import 'package:talk_it_out/features/premium/premium_providers.dart';

final labsIdeasProvider = FutureProvider.autoDispose<List<LabsIdea>>(
  (ref) => ref.watch(extrasRepositoryProvider).labsIdeas(),
);

/// Premium Labs (Run 149, `API.md` 89): early access to features being
/// built, and a board where Premium members vote on and suggest what comes
/// next, like a public roadmap.
class LabsScreen extends ConsumerWidget {
  const LabsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ideas = ref.watch(labsIdeasProvider);
    final premium = ref.watch(isPremiumProvider);
    final hPad = pageHPad(MediaQuery.sizeOf(context).width, maxContent: 720);
    return Scaffold(
      backgroundColor: Brand.canvas,
      appBar: AppBar(title: const Text('Premium Labs')),
      floatingActionButton: premium
          ? FloatingActionButton.extended(
              key: const ValueKey('labs-suggest'),
              backgroundColor: Brand.accent,
              foregroundColor: Brand.onAccent,
              onPressed: () => _suggest(context, ref),
              icon: const Icon(PhosphorIconsRegular.lightbulb),
              label: const Text('Suggest a feature'),
            )
          : null,
      body: ideas.when(
        loading: () =>
            const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  e is RepositoryException ? e.message : 'Labs could not load.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(labsIdeasProvider),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
        data: (items) => ListView(
          padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 100),
          children: [
            _LabsHero(premium: premium),
            const SizedBox(height: 18),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No ideas yet. Be the first to suggest one.',
                  textAlign: TextAlign.center,
                ),
              ),
            for (final status in IdeaStatus.values)
              if (items.any((i) => i.status == status)) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 8, left: 2),
                  child: Text(
                    status.label.toUpperCase(),
                    style: TextStyle(
                      fontSize: 12,
                      letterSpacing: 0.8,
                      fontWeight: FontWeight.w800,
                      color: Brand.inkSoft,
                    ),
                  ),
                ),
                for (final idea in items.where((i) => i.status == status))
                  _IdeaCard(idea: idea, premium: premium),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
    );
  }

  Future<void> _suggest(BuildContext context, WidgetRef ref) async {
    final title = TextEditingController();
    final detail = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Suggest a feature'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('labs-title'),
              controller: title,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Short title'),
            ),
            TextField(
              controller: detail,
              maxLength: 500,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'What should it do? (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Suggest'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(extrasRepositoryProvider)
          .suggestIdea(title.text, detail.text);
      ref.invalidate(labsIdeasProvider);
      messenger.showSnackBar(
        const SnackBar(content: Text('Thanks! Your idea is on the board.')),
      );
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

class _LabsHero extends StatelessWidget {
  const _LabsHero({required this.premium});
  final bool premium;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: const LinearGradient(
        colors: [Color(0xFF151413), Color(0xFF2B2824), Color(0xFF3A352D)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0x26FFFFFF),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                PhosphorIconsRegular.flask,
                color: Color(0xFFFDE68A),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Shape what we build next',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          premium
              ? 'You get early access to features marked "In Labs now". Vote for what you want next, or suggest your own idea.'
              : 'Premium members get early access to new features and vote on the roadmap. Upgrade to join Labs.',
          style: const TextStyle(color: Color(0xCCFFFFFF), height: 1.45),
        ),
        if (!premium) ...[
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => context.push('/premium'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFDE68A),
              foregroundColor: Brand.ink,
            ),
            child: const Text('Get Premium'),
          ),
        ],
      ],
    ),
  );
}

class _IdeaCard extends ConsumerStatefulWidget {
  const _IdeaCard({required this.idea, required this.premium});
  final LabsIdea idea;
  final bool premium;

  @override
  ConsumerState<_IdeaCard> createState() => _IdeaCardState();
}

class _IdeaCardState extends ConsumerState<_IdeaCard> {
  late LabsIdea _idea = widget.idea;

  @override
  void didUpdateWidget(_IdeaCard old) {
    super.didUpdateWidget(old);
    _idea = widget.idea;
  }

  Future<void> _toggle() async {
    if (!widget.premium) {
      context.push('/premium');
      return;
    }
    final on = !_idea.voted;
    setState(
      () =>
          _idea = _idea.copyWith(voted: on, votes: _idea.votes + (on ? 1 : -1)),
    );
    try {
      await ref.read(extrasRepositoryProvider).vote(_idea.id, on: on);
    } on RepositoryException catch (e) {
      if (!mounted) return;
      setState(() => _idea = widget.idea);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final idea = _idea;
    final live = idea.status == IdeaStatus.inLabs;
    return Tilt3D(
      radius: 18,
      maxAngle: 0.04,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Brand.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: live ? const Color(0xFFF59E0B) : Brand.border,
            width: live ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          idea.title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (live) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Brand.goldSoft,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'Early access',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (idea.detail.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      idea.detail,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: Brand.inkSoft,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Semantics(
              button: true,
              label: idea.voted ? 'Remove your vote' : 'Vote for this',
              child: InkWell(
                key: ValueKey('labs-vote-${idea.id}'),
                onTap: _toggle,
                borderRadius: BorderRadius.circular(14),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  constraints: const BoxConstraints(
                    minWidth: 52,
                    minHeight: 56,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: idea.voted ? Brand.ink : Brand.soft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        PhosphorIconsRegular.caretUp,
                        size: 18,
                        color: idea.voted ? Brand.onAccent : Brand.ink,
                      ),
                      Text(
                        '${idea.votes}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: idea.voted ? Brand.onAccent : Brand.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
