import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/page_padding.dart';
import 'package:talk_it_out/core/widgets/safe_image.dart';
import 'package:talk_it_out/features/premium/data/extras_repository.dart';
import 'package:talk_it_out/features/premium/stickers.dart';

final profileViewsProvider = FutureProvider.autoDispose<ProfileViews>(
  (ref) => ref.watch(extrasRepositoryProvider).profileViews(),
);

/// Who viewed your profile (Run 149, `API.md` 88), like LinkedIn. The
/// count is free; names are Premium.
class ProfileViewsScreen extends ConsumerWidget {
  const ProfileViewsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final views = ref.watch(profileViewsProvider);
    final hPad = pageHPad(MediaQuery.sizeOf(context).width, maxContent: 680);
    return Scaffold(
      backgroundColor: Brand.canvas,
      appBar: AppBar(title: const Text('Profile views')),
      body: views.when(
        loading: () =>
            const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                e is RepositoryException ? e.message : 'Could not load views.',
              ),
              TextButton(
                onPressed: () => ref.invalidate(profileViewsProvider),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
        data: (v) => ListView(
          padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 40),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Brand.accent,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Row(
                children: [
                  Icon(
                    PhosphorIconsRegular.eye,
                    color: Brand.onAccent,
                    size: 28,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${v.count}',
                          key: const ValueKey('views-count'),
                          style: TextStyle(
                            color: Brand.onAccent,
                            fontSize: 32,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          v.count == 1
                              ? 'person viewed your profile in 30 days'
                              : 'people viewed your profile in 30 days',
                          style: const TextStyle(color: Color(0xCCFFFFFF)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (v.locked)
              _Locked(count: v.count)
            else if (v.viewers.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No views yet. Post a question or answer one to get noticed.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (final p in v.viewers)
                ListTile(
                  key: ValueKey('viewer-${p.id}'),
                  onTap: () => context.push('/people/${p.id}'),
                  leading: ClipOval(
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: p.avatarUrl == null
                          ? ColoredBox(
                              color: Brand.ink,
                              child: Center(
                                child: Text(
                                  p.name.isEmpty ? '?' : p.name[0],
                                  style: TextStyle(
                                    color: Brand.onAccent,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            )
                          : SafeImage(imageUrl: p.avatarUrl),
                    ),
                  ),
                  title: Text(
                    p.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    [
                      if (p.headline.isNotEmpty) p.headline,
                      _ago(p.viewedAt),
                    ].join(' · '),
                  ),
                  trailing: const Icon(PhosphorIconsRegular.caretRight),
                ),
          ],
        ),
      ),
    );
  }
}

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 60) return '${d.inMinutes.clamp(1, 59)}m ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  return '${d.inDays}d ago';
}

class _Locked extends StatelessWidget {
  const _Locked({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Brand.card,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: Brand.border),
    ),
    child: Column(
      children: [
        const Icon(PhosphorIconsRegular.lockSimple, size: 26),
        const SizedBox(height: 8),
        Text(
          count == 0
              ? 'See who views your profile with Premium.'
              : 'See who these $count people are with Premium.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: () => context.push('/premium'),
          child: const Text('Get Premium'),
        ),
      ],
    ),
  );
}

/// All sticker packs, for browsing (Run 149).
class StickersScreen extends StatelessWidget {
  const StickersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final hPad = pageHPad(width, maxContent: 760);
    final columns = width >= 700 ? 5 : 3;
    return Scaffold(
      backgroundColor: Brand.canvas,
      appBar: AppBar(title: const Text('Premium stickers')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 40),
        children: [
          Text(
            'Send them as answers in the feed. Tap the sticker button next to "Write an answer".',
            style: TextStyle(color: Brand.inkSoft, height: 1.4),
          ),
          for (final pack in stickerPacks) ...[
            const SizedBox(height: 18),
            Text(
              pack.name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: columns,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              children: [
                for (final s in pack.stickers)
                  Center(child: StickerView(sticker: s, size: 96)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
