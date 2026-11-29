import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/skeleton.dart';
import 'package:talk_it_out/features/premium/premium_providers.dart';
import 'package:talk_it_out/core/ui/appearance.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/features/feed/data/post_kind.dart';
import 'package:talk_it_out/core/ui/premium_badge.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/models/enums.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/features/auth/session_controller.dart';
import 'package:talk_it_out/features/discovery/data/discovery_models.dart';
import 'package:talk_it_out/features/discovery/safety_actions.dart';
import 'package:talk_it_out/features/feed/data/post.dart';
import 'package:talk_it_out/features/groups/group_providers.dart';
import 'package:talk_it_out/core/ui/page_padding.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/widgets/safe_image.dart';

/// Someone's profile (`API.md` 59).
final personProvider = FutureProvider.autoDispose.family<PersonProfile, String>(
  (ref, userId) => ref.watch(discoveryRepositoryProvider).getPerson(userId),
);

/// Someone's public questions.
final personPostsProvider = FutureProvider.autoDispose
    .family<List<Post>, String>(
      (ref, userId) =>
          ref.watch(discoveryRepositoryProvider).personPosts(userId),
    );

/// Opens someone's profile, or your own Profile tab for yourself.
void openPerson(BuildContext context, WidgetRef ref, String userId) {
  final me = ref.read(sessionProvider).value?.id;
  if (userId == me) {
    context.go('/profile');
  } else {
    context.push('/people/$userId');
  }
}

/// Instagram-style profile of another person: who they are, what you
/// share, their questions, and Add to group / Block.
class PersonProfileScreen extends ConsumerWidget {
  const PersonProfileScreen({required this.userId, super.key});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final person = ref.watch(personProvider(userId));
    final data = person.value;
    return Scaffold(
      backgroundColor: Brand.canvas,
      appBar: AppBar(
        // Opened from a link there is nothing to pop: go somewhere useful.
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(PhosphorIconsRegular.arrowLeft),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/feed'),
        ),
        title: Text(
          data == null
              ? ''
              : (data.handle != null ? '@${data.handle}' : data.profile.name),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (data != null)
            PopupMenuButton<String>(
              key: const ValueKey('person-menu'),
              tooltip: 'More',
              icon: const Icon(PhosphorIconsRegular.dotsThree),
              onSelected: (value) async {
                if (value == 'block') {
                  await confirmAndBlock(
                    context,
                    ref,
                    userId,
                    data.profile.name,
                  );
                } else if (value == 'unblock') {
                  await unblockPerson(context, ref, userId, data.profile.name);
                } else if (value == 'report') {
                  await showReportAccountSheet(
                    context,
                    ref,
                    userId,
                    data.profile.name,
                  );
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  key: ValueKey('person-report'),
                  value: 'report',
                  child: Text('Report account'),
                ),
                if (data.blockedByMe)
                  const PopupMenuItem(value: 'unblock', child: Text('Unblock'))
                else
                  PopupMenuItem(
                    value: 'block',
                    child: Text(
                      'Block',
                      style: TextStyle(color: Colors.red.shade800),
                    ),
                  ),
              ],
            ),
        ],
      ),
      body: person.when(
        loading: () => const SkeletonProfile(),
        error: (error, _) => _Unavailable(
          message: error is RepositoryException && error.code == 'not_found'
              ? "This profile isn't available."
              : 'Could not load this profile.',
          onRetry: () => ref.invalidate(personProvider(userId)),
        ),
        data: (p) => p.blockedByMe
            ? _BlockedView(person: p, userId: userId)
            : _ProfileBody(person: p, userId: userId),
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.person_off_outlined, size: 40, color: Brand.inkFaint),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Brand.inkSoft),
            ),
            const SizedBox(height: 12),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

class _BigAvatar extends StatelessWidget {
  const _BigAvatar({required this.name, this.url, this.size = 84});

  final String name;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letters = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    final image = safeImageProvider(url);
    // The photo is painted across the whole circle (no white strips).
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Brand.accent,
        shape: BoxShape.circle,
        image: image == null
            ? null
            : DecorationImage(
                image: image,
                fit: BoxFit.cover,
                colorFilter: trueColorsFilter(context),
              ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: image != null
          ? null
          : Text(
              letters.isEmpty ? '?' : letters,
              style: TextStyle(
                fontSize: size * 0.32,
                fontWeight: FontWeight.w800,
                color: Brand.onAccent,
              ),
            ),
    );
  }
}

class _BlockedView extends ConsumerWidget {
  const _BlockedView({required this.person, required this.userId});

  final PersonProfile person;
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = person.profile.name;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _BigAvatar(name: name, url: person.profile.avatarUrl),
            const SizedBox(height: 14),
            Text(
              'You blocked $name',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Brand.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              "You can't see each other's questions or profiles, or add each other to groups.",
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Brand.inkSoft, height: 1.4),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              key: const ValueKey('person-unblock'),
              onPressed: () => unblockPerson(context, ref, userId, name),
              child: const Text('Unblock'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileBody extends ConsumerWidget {
  const _ProfileBody({required this.person, required this.userId});

  final PersonProfile person;
  final String userId;

  Future<void> _addToGroup(BuildContext context, WidgetRef ref) async {
    final groups = [
      for (final g in ref.read(groupsProvider).value ?? const [])
        if (g.myRole == GroupRole.controller) g,
    ];
    if (groups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Only a group controller can add people. Create a group first.',
          ),
        ),
      );
      return;
    }
    final groupId = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Brand.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Text(
                'Add to a group you control',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Brand.ink,
                ),
              ),
            ),
            for (final g in groups)
              ListTile(
                leading: const Icon(PhosphorIconsRegular.usersThree),
                title: Text(
                  g.agenda,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.of(ctx).pop(g.id),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (groupId == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(groupRepositoryProvider)
          .addMember(groupId, userId: userId);
      ref.invalidate(membersProvider(groupId));
      ref.invalidate(personProvider(userId));
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: Brand.accent,
          content: Text(
            'Invitation sent to ${person.profile.name.split(' ').first}. '
            'They join after accepting.',
          ),
        ),
      );
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = person.profile;
    final posts = ref.watch(personPostsProvider(userId));
    final width = MediaQuery.sizeOf(context).width;
    final hPad = pageHPad(width, maxContent: 760);
    final likes = posts.value?.fold<int>(0, (n, x) => n + x.reactionCount);
    final edu = p.educations.isEmpty ? null : p.educations.first;
    final study = [
      if (edu != null && edu.fieldOfStudy.isNotEmpty) edu.fieldOfStudy,
      ?edu?.school,
    ].join(' · ');
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(personProvider(userId));
        ref.invalidate(personPostsProvider(userId));
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 40),
        children: [
          // Cover with the photo overlapping it, like X.
          SizedBox(
            height: 190,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(bottom: 48, child: _Cover(url: p.coverUrl)),
                Positioned(
                  left: 18,
                  bottom: 0,
                  child: _BigAvatar(name: p.name, url: p.avatarUrl, size: 96),
                ),
                Positioned(
                  right: 0,
                  bottom: 4,
                  child: FilledButton.icon(
                    key: const ValueKey('person-add-to-group'),
                    onPressed: () => _addToGroup(context, ref),
                    style: FilledButton.styleFrom(
                      backgroundColor: Brand.accent,
                      foregroundColor: Brand.onAccent,
                      minimumSize: const Size(0, 42),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(PhosphorIconsRegular.userPlus, size: 17),
                    label: const Text('Invite to group'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Flexible(
                child: Text(
                  p.name,
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: Brand.ink,
                  ),
                ),
              ),
              if (person.premium) ...[
                const SizedBox(width: 6),
                const PremiumBadge(size: 21),
              ],
            ],
          ),
          if (person.handle != null)
            Text(
              '@${person.handle}',
              style: TextStyle(fontSize: 14, color: Brand.inkSoft),
            ),
          if (p.headline.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              p.headline,
              style: TextStyle(fontSize: 15, height: 1.35, color: Brand.ink),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              if (study.isNotEmpty)
                _Meta(icon: PhosphorIconsRegular.graduationCap, text: study),
              if (p.location.isNotEmpty)
                _Meta(icon: PhosphorIconsRegular.mapPin, text: p.location),
              if (person.sharedGroups > 0)
                _Meta(
                  icon: PhosphorIconsRegular.usersThree,
                  text: person.sharedGroups == 1
                      ? 'In 1 of your groups'
                      : 'In ${person.sharedGroups} of your groups',
                ),
            ],
          ),
          const SizedBox(height: 14),
          // X-style counts.
          Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [
              _Stat(value: person.postCount, label: 'Posts'),
              if (likes != null) _Stat(value: likes, label: 'Likes'),
              _Stat(value: person.sharedGroups, label: 'Groups in common'),
              if (person.helpfulPoints > 0)
                _Stat(value: person.helpfulPoints, label: 'Helpful'),
            ],
          ),
          if (p.bio.isNotEmpty) ...[
            const SizedBox(height: 18),
            const _Heading('About'),
            Text(
              p.bio,
              style: TextStyle(fontSize: 14, height: 1.45, color: Brand.ink),
            ),
          ],
          if (p.skills.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final skill in p.skills)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Brand.card,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Brand.border),
                    ),
                    child: Text(
                      skill,
                      style: TextStyle(fontSize: 12, color: Brand.ink),
                    ),
                  ),
              ],
            ),
          ],
          if (p.experiences.isNotEmpty) ...[
            const SizedBox(height: 18),
            const _Heading('Experience'),
            for (final e in p.experiences.take(3))
              _Line(title: e.title, subtitle: e.company),
          ],
          const SizedBox(height: 22),
          Text(
            'Posts · ${person.postCount}',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: Brand.ink,
            ),
          ),
          const SizedBox(height: 8),
          posts.when(
            loading: () => const SkeletonCards(count: 2),
            error: (_, _) => Row(
              children: [
                Text(
                  'Could not load posts.',
                  style: TextStyle(color: Brand.inkSoft),
                ),
                TextButton(
                  onPressed: () => ref.invalidate(personPostsProvider(userId)),
                  child: const Text('Try again'),
                ),
              ],
            ),
            data: (items) => items.isEmpty
                ? Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'No public posts yet.',
                      style: TextStyle(fontSize: 13, color: Brand.inkSoft),
                    ),
                  )
                : _PostsByLabel(posts: items, person: person),
          ),
        ],
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({this.url});
  final String? url;

  @override
  Widget build(BuildContext context) {
    final image = safeImageProvider(url);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Brand.muted, Brand.peachSoft, Brand.accentSoft],
        ),
        image: image == null
            ? null
            : DecorationImage(
                image: image,
                fit: BoxFit.cover,
                colorFilter: trueColorsFilter(context),
              ),
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: Brand.inkSoft),
      const SizedBox(width: 4),
      Flexible(
        child: Text(text, style: TextStyle(fontSize: 13, color: Brand.inkSoft)),
      ),
    ],
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$value ',
          style: TextStyle(fontWeight: FontWeight.w800, color: Brand.ink),
        ),
        TextSpan(
          text: label,
          style: TextStyle(color: Brand.inkSoft),
        ),
      ],
    ),
    style: const TextStyle(fontSize: 14),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: Brand.ink,
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: title,
              style: TextStyle(fontWeight: FontWeight.w600, color: Brand.ink),
            ),
            if (subtitle.isNotEmpty)
              TextSpan(
                text: ' · $subtitle',
                style: TextStyle(color: Brand.inkSoft),
              ),
          ],
        ),
        style: const TextStyle(fontSize: 13.5),
      ),
    );
  }
}

String _ago(DateTime at) {
  final d = DateTime.now().difference(at);
  if (d.inMinutes < 1) return 'now';
  if (d.inHours < 1) return '${d.inMinutes}m';
  if (d.inDays < 1) return '${d.inHours}h';
  if (d.inDays < 7) return '${d.inDays}d';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final m = months[at.month - 1];
  return at.year == DateTime.now().year
      ? '${at.day} $m'
      : '${at.day} $m ${at.year}';
}

/// One post in the profile, laid out like a post on X. The most liked one
/// is highlighted with a blue edge and a "Most liked" tag.
class _PostTile extends StatelessWidget {
  const _PostTile({
    required this.post,
    required this.person,
    this.highlight = false,
    this.pinned = false,
  });

  final Post post;
  final PersonProfile person;
  final bool highlight;
  final bool pinned;

  Future<void> _pinMenu(BuildContext context) async {
    final container = ProviderScope.containerOf(context);
    final me = container.read(sessionProvider).value?.id;
    if (me == null || me != person.profile.id) return;
    final isPinned = person.pinnedPostId == post.id;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListTile(
          key: const ValueKey('pin-post'),
          leading: const Icon(PhosphorIconsRegular.pushPin),
          title: Text(isPinned ? 'Unpin from profile' : 'Pin to your profile'),
          subtitle: const Text('Premium: it stays at the top, like on X.'),
          onTap: () => Navigator.of(ctx).pop(true),
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    if (!container.read(isPremiumProvider)) {
      context.push('/premium');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      await container
          .read(extrasRepositoryProvider)
          .pinPost(isPinned ? null : post.id);
      container.invalidate(personProvider(person.profile.id));
      container.invalidate(personPostsProvider(person.profile.id));
      messenger.showSnackBar(
        SnackBar(
          content: Text(isPinned ? 'Unpinned.' : 'Pinned to your profile.'),
        ),
      );
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final kind = PostKind.of(post.kind);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: highlight
              ? LinearGradient(colors: [Brand.accent, Brand.peach])
              : null,
          boxShadow: highlight
              ? const [
                  BoxShadow(
                    color: Color(0x22000000),
                    blurRadius: 18,
                    offset: Offset(0, 8),
                  ),
                ]
              : null,
        ),
        padding: EdgeInsets.all(highlight ? 1.6 : 0),
        child: Material(
          color: Brand.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(highlight ? 18.5 : 20),
            side: highlight ? BorderSide.none : BorderSide(color: Brand.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('person-post-${post.id}'),
            onTap: () => context.push('/feed/${post.id}'),
            // Your own post: long-press to pin it to your profile (Premium).
            onLongPress: () => _pinMenu(context),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _BigAvatar(
                    name: person.profile.name,
                    url: person.profile.avatarUrl,
                    size: 40,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (pinned)
                          Padding(
                            padding: EdgeInsets.only(bottom: 6),
                            child: Row(
                              key: ValueKey('pinned-post'),
                              children: [
                                Icon(
                                  PhosphorIconsFill.pushPin,
                                  size: 13,
                                  color: Brand.inkSoft,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Pinned',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Brand.inkSoft,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (highlight)
                          Padding(
                            padding: EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                Icon(
                                  PhosphorIconsFill.sparkle,
                                  size: 13,
                                  color: Brand.accent,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Most liked',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Brand.accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                person.profile.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: Brand.ink,
                                ),
                              ),
                            ),
                            if (person.premium) ...[
                              const SizedBox(width: 3),
                              const PremiumBadge(size: 14),
                            ],
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                [
                                  if (person.handle != null)
                                    '@${person.handle}',
                                  _ago(post.createdAt),
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Brand.inkSoft,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            PostKindPill(kind),
                          ],
                        ),
                        const SizedBox(height: 6),
                        if (post.title != null && post.title!.isNotEmpty) ...[
                          Text(
                            post.title!,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                              color: Brand.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],
                        Text(
                          post.content,
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            color: Brand.ink,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Icon(
                              PhosphorIconsRegular.chatCircle,
                              size: 16,
                              color: Brand.inkSoft,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${post.commentCount}',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Brand.inkSoft,
                              ),
                            ),
                            const SizedBox(width: 22),
                            Icon(
                              post.reactionCount > 0
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              size: 16,
                              color: post.reactionCount > 0
                                  ? Brand.danger
                                  : Brand.inkSoft,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${post.reactionCount}',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Brand.inkSoft,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// All of someone's public posts, with X-style label tabs (All, Doubts,
/// Help, Collabs, Work) and their most liked post highlighted on top.
class _PostsByLabel extends StatefulWidget {
  const _PostsByLabel({required this.posts, required this.person});
  final List<Post> posts;
  final PersonProfile person;

  @override
  State<_PostsByLabel> createState() => _PostsByLabelState();
}

class _PostsByLabelState extends State<_PostsByLabel> {
  String? _kind;

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    for (final p in widget.posts) {
      counts[p.kind] = (counts[p.kind] ?? 0) + 1;
    }
    final shown = [
      for (final p in widget.posts)
        if (_kind == null || p.kind == _kind) p,
    ];
    // The pinned post leads the All tab (Premium, Run 149).
    final pinnedId = widget.person.pinnedPostId;
    Post? pinned;
    if (_kind == null && pinnedId != null) {
      for (final p in shown) {
        if (p.id == pinnedId) pinned = p;
      }
    }
    Post? top;
    if (shown.length > 1) {
      for (final p in shown) {
        if (p != pinned &&
            p.reactionCount > 0 &&
            (top == null || p.reactionCount > top.reactionCount)) {
          top = p;
        }
      }
    }
    Widget tab(String? id, String label, int n) {
      final on = _kind == id;
      return InkWell(
        key: ValueKey('person-posts-${id ?? 'all'}'),
        onTap: () => setState(() => _kind = id),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: on ? Brand.accent : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          child: Text(
            '$label $n',
            style: TextStyle(
              fontSize: 14,
              fontWeight: on ? FontWeight.w800 : FontWeight.w500,
              color: on ? Brand.ink : Brand.inkSoft,
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: Brand.border)),
          ),
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              tab(null, 'All', widget.posts.length),
              for (final k in PostKind.all)
                if (counts.containsKey(k.id))
                  tab(k.id, k.plural, counts[k.id]!),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (pinned != null)
          _PostTile(post: pinned, person: widget.person, pinned: true),
        if (top != null)
          _PostTile(post: top, person: widget.person, highlight: true),
        for (final post in shown)
          if (post != top && post != pinned)
            _PostTile(post: post, person: widget.person),
      ],
    );
  }
}
