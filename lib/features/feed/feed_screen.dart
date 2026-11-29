import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:talk_it_out/features/feed/question_rail.dart';
import 'package:talk_it_out/core/ui/rail_layout.dart';
import 'package:talk_it_out/features/feed/muted_words.dart';
import 'package:talk_it_out/core/ui/depth.dart';
import 'package:talk_it_out/core/ui/appearance.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/widgets/safe_image.dart';
import 'package:talk_it_out/core/ui/screen_async.dart';
import 'package:talk_it_out/core/widgets/async_body.dart';
import 'package:talk_it_out/features/auth/session_controller.dart';
import 'package:talk_it_out/features/discovery/data/discovery_models.dart';
import 'package:talk_it_out/features/discovery/discovery_providers.dart';
import 'package:talk_it_out/features/feed/data/post.dart';
import 'package:talk_it_out/features/feed/data/post_kind.dart';
import 'package:talk_it_out/features/feed/data/post_topic.dart';
import 'package:talk_it_out/features/feed/feed_providers.dart';
import 'package:talk_it_out/features/feed/saved_posts.dart';
import 'package:talk_it_out/features/profile/profile_state.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/features/discovery/person_profile_screen.dart';
import 'package:talk_it_out/features/discovery/safety_actions.dart';
import 'package:talk_it_out/features/discovery/interest_icons.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/core/ui/surfaces.dart';
import 'package:talk_it_out/core/ui/double_tap_like.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/large_title_header.dart';
import 'package:talk_it_out/app/side_nav.dart';
import 'package:talk_it_out/core/ui/premium_badge.dart';

Color get _border => Brand.border;
Color get _ink => Brand.ink;
Color get _muted => Brand.inkSoft;
Color get _faint => Brand.inkFaint;
Color get _chip => Brand.muted;
// The liked heart, the same red as on the question page.
Color get _likedRed => Brand.danger;
Color get _low => Brand.canvas;

/// "All Topics" plus the fixed feed topics (`API.md` 42).
final _topics = <(IconData, String, PostTopic?)>[
  (Icons.apps_rounded, 'All Topics', null),
  for (final topic in PostTopic.all) (topic.icon, topic.label, topic),
];

/// Ordering of the visible questions.
const _sorts = ['Newest', 'Most liked', 'Most discussed'];

// Index 0 shows everything, so a first visit never hides posts that
// already have comments.
const _statuses = [
  'All questions',
  'Unanswered',
  'Peer solved',
  'Active debate',
  'Saved',
];

/// The server filter for each entry of [_statuses] (`API.md` 70); "All
/// questions" and "Saved" (index 4, on this device) send none.
const _serverFilters = <String?>[null, 'unanswered', 'answered', 'discussed'];

class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  final _search = TextEditingController();
  final _boardKey = GlobalKey();
  var _topic = 0;
  var _sort = 0;
  var _status = 0;
  var _weekly = true;
  String? _creatingId;

  /// 0 = For you (ranked), 1 = Latest.
  var _mode = 0;
  Timer? _searchDebounce;

  /// The Ask button shows its label until the reader scrolls down.
  var _fabExtended = true;
  FeedSearchResult? _searchResult;
  var _searching = false;
  var _searchId = 0;

  @override
  void initState() {
    super.initState();
    // The server-side filter outlives this screen; start from it.
    final filter = ref.read(feedFilterProvider);
    final topicIndex = _topics.indexWhere((t) => t.$3?.id == filter.topic);
    _topic = topicIndex < 0 ? 0 : topicIndex;
    final statusIndex = _serverFilters.indexOf(filter.filter);
    _status = statusIndex < 0 ? 0 : statusIndex;
    // First visit: ask for interests once, like Pinterest.
    ref.listenManual(
      interestsProvider,
      (previous, next) => _maybePromptInterests(),
      fireImmediately: true,
    );
  }

  /// Opens the interest picker for people who never saw it, but only while
  /// the feed itself is on screen (not under "Ask" or a question).
  void _maybePromptInterests() {
    final value = ref.read(interestsProvider).value;
    if (value == null || value.chosen) return;
    if (ref.read(interestPromptShownProvider)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ref.read(interestPromptShownProvider)) return;
      final router = GoRouter.maybeOf(context);
      if (router == null || !(ModalRoute.of(context)?.isCurrent ?? false)) {
        return;
      }
      // Only on the feed itself: never over "Ask", a question, or while a
      // deep link is still loading.
      final path = router.routerDelegate.currentConfiguration.uri.path;
      if (path != '/feed') return;
      ref.read(interestPromptShownProvider.notifier).set();
      router.push('/feed/interests?first=1');
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    final q = value.trim();
    setState(() {
      if (q.isEmpty) {
        _searchResult = null;
        _searching = false;
      }
    });
    if (q.isEmpty) return;
    _searchDebounce = Timer(
      const Duration(milliseconds: 250),
      () => _runSearch(q),
    );
  }

  Future<void> _runSearch(String q) async {
    final id = ++_searchId;
    setState(() => _searching = true);
    try {
      final result = await ref.read(discoveryRepositoryProvider).searchPosts(q);
      if (!mounted || id != _searchId) return;
      setState(() {
        _searchResult = result;
        _searching = false;
      });
    } on RepositoryException {
      if (!mounted || id != _searchId) return;
      setState(() => _searching = false);
    }
  }

  void _useCorrection(String text) {
    _search.text = text;
    _search.selection = TextSelection.collapsed(offset: text.length);
    _onSearchChanged(text);
  }

  void _openPost(Post post) {
    // A light signal for For You; never blocks opening the question, and
    // never sent when personalisation is off.
    final personalized =
        ref.read(interestsProvider).value?.personalized ?? true;
    if (!personalized) {
      context.push('/feed/${post.id}');
      return;
    }
    unawaited(
      ref
          .read(discoveryRepositoryProvider)
          .sendSignal(post.id, 'open')
          .catchError((_) {}),
    );
    context.push('/feed/${post.id}');
  }

  Future<void> _notInterested(RankedPost item) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final undo = await ref
          .read(forYouProvider.notifier)
          .notInterested(item.post.id);
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: Brand.accent,
          content: const Text("Got it. You'll see fewer posts like this."),
          action: SnackBarAction(
            label: 'Undo',
            textColor: Brand.onAccent,
            onPressed: undo,
          ),
        ),
      );
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _whyThisPost(RankedPost item, InterestState? interests) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Brand.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Why you're seeing this",
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: _ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                item.reason?.text ?? 'New in the community',
                style: TextStyle(fontSize: 14, color: _ink),
              ),
              const SizedBox(height: 6),
              Text(
                'For You uses the interests you picked, the questions you like, '
                'answer and open, and what is popular now. It never uses group '
                'or anonymous messages.',
                style: TextStyle(fontSize: 12.5, height: 1.4, color: _muted),
              ),
              if (item.interests.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final id in item.interests)
                      if (interests?.byId(id) case final option?)
                        _InterestChip(
                          option: option,
                          active: interests!.picked.contains(id),
                        ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.visibility_off_outlined),
                title: const Text('Not interested'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _notInterested(item);
                },
              ),
              ListTile(
                key: const ValueKey('why-report'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  PhosphorIconsRegular.flag,
                  color: Colors.red.shade800,
                ),
                title: Text(
                  'Report question',
                  style: TextStyle(color: Colors.red.shade800),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  showReportQuestionSheet(context, ref, item.post.id);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(PhosphorIconsRegular.slidersHorizontal),
                title: const Text('Edit your interests'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  context.push('/feed/interests');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Post> _visible(List<Post> items) {
    final query = _search.text.trim().toLowerCase();
    final topic = _topics[_topic].$3;
    final visible = [
      for (final post in items)
        if (_matches(post, query, topic) && _statusMatches(post)) post,
    ];
    switch (_sort) {
      case 1:
        visible.sort((a, b) => b.reactionCount.compareTo(a.reactionCount));
      case 2:
        visible.sort((a, b) => b.commentCount.compareTo(a.commentCount));
      default:
        visible.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return visible;
  }

  bool _matches(Post post, String query, PostTopic? topic) {
    final haystack = '${post.title ?? ''} ${post.content} ${post.author.name}'
        .toLowerCase();
    if (query.isNotEmpty && !haystack.contains(query)) return false;
    if (topic == null) return true;
    // Questions carry a topic; older posts fall back to keywords.
    if (post.topic != null) return post.topic == topic.id;
    return topic.keywords.any(haystack.contains);
  }

  bool _statusMatches(Post post) {
    switch (_status) {
      case 1:
        return post.commentCount == 0;
      case 2:
        return post.commentCount > 0;
      case 3:
        return post.commentCount >= 2;
      case 4:
        return ref.read(savedPostsProvider).contains(post.id);
      default:
        return true;
    }
  }

  List<_Voice> _leaders(List<Post> posts) {
    final byAuthor = <String, _Voice>{};
    // Weekly = the last 7 days, daily = the last 24 hours.
    final cutoff = DateTime.now().toUtc().subtract(
      _weekly ? const Duration(days: 7) : const Duration(days: 1),
    );
    for (final post in posts) {
      if (post.createdAt.isBefore(cutoff)) continue;
      final voice = byAuthor.putIfAbsent(
        post.author.id,
        () => _Voice(post.author.name),
      );
      voice.score += post.reactionCount;
    }
    final ranked = byAuthor.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    if (ranked.length > 3) return ranked.sublist(0, 3);
    return ranked;
  }

  /// A trending phrase or topic was tapped: search for it (Run 156).
  void _pickTrend(String query) {
    Haptics.select();
    _search.text = query;
    _search.selection = TextSelection.collapsed(offset: query.length);
    setState(() {});
    _onSearchChanged(query);
  }

  /// Deletes your own question after a confirm (Run 158).
  Future<void> _deletePost(Post post) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(AppStrings.deleteQuestion),
        content: const Text(AppStrings.deleteQuestionConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-question'),
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Brand.dangerSoft,
              foregroundColor: Brand.danger,
            ),
            child: const Text(AppStrings.delete),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(feedRepositoryProvider).deletePost(post.id);
      Haptics.decide();
      ref.invalidate(feedProvider);
      ref.invalidate(forYouProvider);
      if (_searchResult != null) {
        setState(
          () => _searchResult = FeedSearchResult(
            items: [
              for (final p in _searchResult!.items)
                if (p.id != post.id) p,
            ],
            didYouMean: _searchResult!.didYouMean,
          ),
        );
      }
      messenger.showSnackBar(
        const SnackBar(content: Text(AppStrings.questionDeleted)),
      );
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _toggleLike(Post post) async {
    Haptics.light();
    final repo = ref.read(feedRepositoryProvider);
    try {
      if (post.myReaction == null) {
        await repo.addReaction(post.id, type: 'like');
      } else {
        await repo.removeReaction(post.id);
      }
      ref.invalidate(feedProvider);
      ref.invalidate(forYouProvider);
      ref.invalidate(postDetailProvider(post.id));
      // Search results are a separate list: fetch them again so the new
      // count and heart show there too.
      final query = _search.text.trim();
      if (_searchResult != null && query.isNotEmpty) await _runSearch(query);
    } on RepositoryException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _createGroup(Post post) async {
    setState(() => _creatingId = post.id);
    try {
      final group = await ref
          .read(feedRepositoryProvider)
          .createGroupFromPost(post.id);
      if (mounted) context.go('/groups/${group.id}');
    } on RepositoryException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _creatingId = null);
    }
  }

  void _scrollToBoard() {
    final target = _boardKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 250),
      alignment: 0.1,
    );
  }

  /// Topic and status filters run on the server (`API.md` 70), so older
  /// matching questions are found too. "Saved" stays on this device.
  void _syncFilter() {
    ref
        .read(feedFilterProvider.notifier)
        .set(
          topic: _topics[_topic].$3?.id,
          filter: _status < _serverFilters.length
              ? _serverFilters[_status]
              : null,
        );
  }

  var _loadingMore = false;

  Future<void> _loadMore() async {
    final notifier = ref.read(feedProvider.notifier);
    if (_loadingMore || !notifier.hasMore) return;
    setState(() => _loadingMore = true);
    try {
      await notifier.loadMore();
    } on RepositoryException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(feedProvider);
    final forYou = _mode == 0 ? ref.watch(forYouProvider) : null;
    final interests = ref.watch(interestsProvider).value;
    if (interests != null && !interests.chosen) _maybePromptInterests();
    final searchingText = _search.text.trim().isNotEmpty;
    ref.watch(savedPostsProvider);
    // Muted words (Run 159) hide questions everywhere in the feed.
    final muted = ref.watch(mutedWordsProvider);
    final allItems = feed.value ?? const <Post>[];
    final items = [
      for (final p in allItems)
        if (!isMutedPost(p, muted)) p,
    ];
    final mutedCount = allItems.length - items.length;
    final forYouItems = [
      for (final r in forYou?.value ?? const <RankedPost>[])
        if (!isMutedPost(r.post, muted)) r,
    ];
    final searchItems = [
      for (final p in _searchResult?.items ?? const <Post>[])
        if (!isMutedPost(p, muted)) p,
    ];
    final visible = _visible(items);
    final userId = ref.watch(sessionProvider).value?.id;
    final userProfile = ref.watch(userProfileProvider);
    final openCount = items.where((post) => post.commentCount == 0).length;
    final screenWidth = MediaQuery.sizeOf(context).width;
    // Wide screens (Run 160): trending, the weekly prompt and top helpers
    // move to a right rail, and the feed column sizes from its own width.
    final railOn = RailLayout.active(context);
    final mainWidth = RailLayout.mainWidth(screenWidth);
    final isDesktop = mainWidth >= 900;
    final isMobile = mainWidth < 600;
    final hPad = isDesktop ? (mainWidth - 860) / 2 : (isMobile ? 12.0 : 20.0);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: _low,
      appBar: LargeTitleHeader(
        title: AppStrings.navFeed,
        subtitle: 'Questions from the community',
        background: _low,
        actions: [
          HeaderIconButton(
            key: const ValueKey('feed-find-people'),
            tooltip: 'Find people',
            onPressed: () => context.push('/find'),
            icon: PhosphorIconsRegular.usersThree,
          ),
          if (!SidebarScope.visible(context))
            HeroAvatarButton(
              onTap: () => context.go('/profile'),
              avatarUrl: userProfile.avatarUrl,
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'feed-fab',
        // Shrinks to its icon while reading down the feed, so it never
        // covers a post's buttons (like Gmail's compose button).
        isExtended: _fabExtended,
        tooltip: 'Ask a question',
        onPressed: () => context.push('/feed/new'),
        backgroundColor: Brand.accent,
        foregroundColor: Brand.onAccent,
        elevation: 6,
        shape: const StadiumBorder(),
        icon: const Icon(PhosphorIconsRegular.question, size: 18),
        label: const Text(
          'Ask a question',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
      ),
      body: AsyncBody(
        status: forYou != null && !searchingText
            ? asyncStatus(forYou, isEmpty: false)
            : asyncStatus(feed, isEmpty: items.isEmpty && !searchingText),
        errorMessage: errorText((forYou ?? feed).error),
        onRetry: () {
          ref.invalidate(feedProvider);
          ref.invalidate(forYouProvider);
        },
        empty: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    PhosphorIconsRegular.chatsCircle,
                    size: 32,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  AppStrings.feedEmpty,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => context.push('/feed/new'),
                  icon: const Icon(PhosphorIconsRegular.plus),
                  label: const Text(AppStrings.newPost),
                ),
              ],
            ),
          ),
        ),
        child: RailLayout(
          main: RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(forYouProvider);
              ref.invalidate(feedProvider);
              await Future.wait([
                ref.read(feedProvider.future),
                if (_mode == 0) ref.read(forYouProvider.future),
              ]);
            },
            child: NotificationListener<ScrollNotification>(
              // Endless scrolling on Latest: fetch older questions before
              // the reader reaches the end.
              onNotification: (n) {
                if (n is UserScrollNotification &&
                    n.direction != ScrollDirection.idle) {
                  final extend =
                      n.direction == ScrollDirection.forward ||
                      n.metrics.pixels <= 0;
                  if (extend != _fabExtended) {
                    setState(() => _fabExtended = extend);
                  }
                }
                if (_mode == 1 && n.metrics.extentAfter < 800) _loadMore();
                return false;
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 96),
                children: [
                  _FeedTabs(
                    mode: _mode,
                    onChanged: (mode) => setState(() => _mode = mode),
                  ),
                  const SizedBox(height: 10),
                  const _KindStrip(),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _search,
                    key: const ValueKey('feed-search'),
                    onChanged: (value) {
                      setState(() {});
                      _onSearchChanged(value);
                    },
                    style: TextStyle(fontSize: 13, color: _ink),
                    decoration: InputDecoration(
                      hintText: 'Search questions (typos are fine)',
                      hintStyle: TextStyle(fontSize: 12, color: _faint),
                      filled: true,
                      fillColor: Brand.card,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      prefixIcon: Icon(
                        PhosphorIconsRegular.magnifyingGlass,
                        size: 19,
                        color: _faint,
                      ),
                      suffixIcon: searchingText
                          ? IconButton(
                              tooltip: 'Clear search',
                              icon: Icon(
                                PhosphorIconsRegular.x,
                                size: 18,
                                color: _muted,
                              ),
                              onPressed: () {
                                _search.clear();
                                _onSearchChanged('');
                              },
                            )
                          : null,
                      border: _fieldBorder(_border),
                      enabledBorder: _fieldBorder(_border),
                      focusedBorder: _fieldBorder(Brand.accent),
                    ),
                  ),
                  if (!searchingText && !railOn)
                    _TrendingStrip(onPick: _pickTrend),
                  if (mutedCount > 0 && !searchingText)
                    Padding(
                      key: const ValueKey('muted-hidden'),
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Icon(
                            PhosphorIconsRegular.eyeSlash,
                            size: 14,
                            color: _muted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              AppStrings.mutedHidden(mutedCount),
                              style: TextStyle(fontSize: 12, color: _muted),
                            ),
                          ),
                          TextButton(
                            onPressed: () => showMutedWords(context),
                            child: const Text('Manage'),
                          ),
                        ],
                      ),
                    ),
                  if (searchingText) ...[
                    const SizedBox(height: 10),
                    if (_searching && _searchResult == null)
                      LinearProgressIndicator(minHeight: 2, color: _ink),
                    if (_searchResult?.didYouMean case final suggestion?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text.rich(
                          TextSpan(
                            style: TextStyle(fontSize: 13, color: _muted),
                            children: [
                              const TextSpan(text: 'Showing results for '),
                              WidgetSpan(
                                alignment: PlaceholderAlignment.baseline,
                                baseline: TextBaseline.alphabetic,
                                child: GestureDetector(
                                  onTap: () => _useCorrection(suggestion),
                                  child: Text(
                                    suggestion,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      fontStyle: FontStyle.italic,
                                      color: _ink,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (_searchResult != null && _searchResult!.items.isEmpty)
                      _CaughtUp(
                        title: 'No questions match "${_search.text.trim()}"',
                        body: 'Try other words, or ask it yourself.',
                      ),
                    for (final (i, post) in searchItems.indexed) ...[
                      PostCard(
                        index: i,
                        post: post,
                        onOpen: () => _openPost(post),
                        onToggleLike: () => _toggleLike(post),
                        onCreateGroup: post.author.id == userId
                            ? () => _createGroup(post)
                            : null,
                        creatingGroup: _creatingId == post.id,
                        onAuthor: () =>
                            openPerson(context, ref, post.author.id),
                        onDelete: post.author.id == userId
                            ? () => _deletePost(post)
                            : null,
                      ),
                      const SizedBox(height: 12),
                    ],
                  ] else if (_mode == 0) ...[
                    const SizedBox(height: 10),
                    _InterestBar(
                      interests: interests,
                      onEdit: () => interests?.personalized == false
                          ? context.go('/profile')
                          : context.push('/feed/interests'),
                    ),
                    const SizedBox(height: 12),
                    if (forYouItems.isEmpty)
                      const _CaughtUp(
                        title: 'Nothing here yet',
                        body:
                            'Be the first to ask a question, or check Latest.',
                      ),
                    for (final (i, item) in forYouItems.indexed) ...[
                      _ReasonLine(
                        item: item,
                        onMore: () => _whyThisPost(item, interests),
                      ),
                      PostCard(
                        index: i,
                        post: item.post,
                        onOpen: () => _openPost(item.post),
                        onToggleLike: () => _toggleLike(item.post),
                        onCreateGroup: item.post.author.id == userId
                            ? () => _createGroup(item.post)
                            : null,
                        creatingGroup: _creatingId == item.post.id,
                        onAuthor: () =>
                            openPerson(context, ref, item.post.author.id),
                        onDelete: item.post.author.id == userId
                            ? () => _deletePost(item.post)
                            : null,
                      ),
                      const SizedBox(height: 14),
                      // Modules between posts, like Instagram's, so the top
                      // of the feed stays light (Run 156).
                      if (i == 1 && !railOn) ...[
                        const _WeeklyPrompt(),
                        const SizedBox(height: 14),
                      ],
                      if (i == 4 && !railOn) ...[
                        const _TopHelpersRow(),
                        const SizedBox(height: 14),
                      ],
                    ],
                    // Short feeds still get the modules, after the last post.
                    if (forYouItems.length < 2 && !railOn) ...[
                      const _WeeklyPrompt(),
                      const SizedBox(height: 14),
                    ],
                    if (forYouItems.length < 5 && !railOn) ...[
                      const _TopHelpersRow(),
                      const SizedBox(height: 14),
                    ],
                    if (forYouItems.isNotEmpty)
                      const _CaughtUp(
                        title: "You're all caught up",
                        body:
                            'Like or answer questions and For You gets better.',
                      ),
                  ] else ...[
                    const SizedBox(height: 12),
                    _Hero(
                      openCount: openCount,
                      onAsk: () => context.push('/feed/new'),
                      onRankings: _scrollToBoard,
                    ),
                    const SizedBox(height: 12),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < _topics.length; i++) ...[
                            if (i > 0) const SizedBox(width: 6),
                            _TopicChip(
                              icon: _topics[i].$1,
                              label: _topics[i].$2,
                              active: _topic == i,
                              onTap: () {
                                setState(() => _topic = i);
                                _syncFilter();
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Flexible(
                          child: _MenuPill(
                            value: _sort,
                            options: _sorts,
                            onChanged: (value) => setState(() => _sort = value),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: _MenuPill(
                            value: _status,
                            options: _statuses,
                            onChanged: (value) {
                              setState(() => _status = value);
                              _syncFilter();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _Leaderboard(
                      key: _boardKey,
                      voices: _leaders(items),
                      weekly: _weekly,
                      onWeekly: () => setState(() => _weekly = true),
                      onDaily: () => setState(() => _weekly = false),
                    ),
                    const SizedBox(height: 12),
                    if (visible.isEmpty)
                      const _CaughtUp(
                        title: 'No questions match',
                        body: 'Try another topic, or clear the search to see the full feed.',
                      )
                    else
                      for (final (i, post) in visible.indexed) ...[
                        PostCard(
                          index: i,
                          post: post,
                          onOpen: () => _openPost(post),
                          onToggleLike: () => _toggleLike(post),
                          onCreateGroup: post.author.id == userId
                              ? () => _createGroup(post)
                              : null,
                          creatingGroup: _creatingId == post.id,
                          onAuthor: () =>
                              openPerson(context, ref, post.author.id),
                          onDelete: post.author.id == userId
                              ? () => _deletePost(post)
                              : null,
                        ),
                        const SizedBox(height: 12),
                      ],
                    if (ref.read(feedProvider.notifier).hasMore)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: _loadingMore
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : OutlinedButton(
                                  key: const ValueKey('feed-load-more'),
                                  onPressed: _loadMore,
                                  child: const Text('Load more questions'),
                                ),
                        ),
                      )
                    else if (visible.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      const _CaughtUp(
                        title: "You're caught up with community consensus!",
                        body: 'Questions on this feed stay attributed to the person who wrote them.',
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          rail: _FeedRail(onPick: _pickTrend),
        ),
      ),
    );
  }
}

String _ago(DateTime value) {
  final delta = DateTime.now().difference(value.toLocal());
  if (delta.isNegative || delta.inMinutes < 1) return 'just now';
  if (delta.inMinutes < 60) return '${delta.inMinutes} min ago';
  if (delta.inHours < 24) {
    final hours = delta.inHours;
    return hours == 1 ? '1 hour ago' : '$hours hours ago';
  }
  if (delta.inDays < 14) {
    final days = delta.inDays;
    return days == 1 ? '1 day ago' : '$days days ago';
  }
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final local = value.toLocal();
  final day = '${local.day} ${months[local.month - 1]}';
  return local.year == DateTime.now().year ? day : '$day ${local.year}';
}

OutlineInputBorder _fieldBorder(Color color) {
  return OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: color),
  );
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.openCount,
    required this.onAsk,
    required this.onRankings,
  });

  final int openCount;
  final VoidCallback onAsk;
  final VoidCallback onRankings;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 2,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _OutlinePill(
                icon: Icons.bolt_rounded,
                label: 'Candid Peer Consensus',
              ),
              const Spacer(),
              if (openCount > 0)
                _OutlinePill(
                  label: '$openCount unanswered',
                  leadingDot: true,
                  mono: true,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Ask a Question & Talk It Out',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              height: 1.15,
              color: _ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Questions are posted under your name • Answered by peers and workplace controllers.',
            style: TextStyle(fontSize: 13, height: 1.45, color: _muted),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onAsk,
                  style: FilledButton.styleFrom(
                    backgroundColor: Brand.accent,
                    foregroundColor: Brand.onAccent,
                    fixedSize: const Size.fromHeight(40),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8,
                    ),
                  ),
                  icon: const Icon(PhosphorIconsRegular.question, size: 17),
                  label: const Text('Ask your question'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: onRankings,
                style: OutlinedButton.styleFrom(
                  foregroundColor: _ink,
                  fixedSize: const Size(40, 40),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  side: BorderSide(color: _border),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: const Icon(Icons.military_tech_outlined, size: 17),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OutlinePill extends StatelessWidget {
  const _OutlinePill({
    required this.label,
    this.icon,
    this.leadingDot = false,
    this.mono = false,
  });

  final String label;
  final IconData? icon;
  final bool leadingDot;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: _chip,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: _ink),
            const SizedBox(width: 4),
          ],
          if (leadingDot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: Brand.accent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: mono ? FontWeight.w500 : FontWeight.w500,
              color: _ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _TopicChip extends StatelessWidget {
  const _TopicChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? Brand.accent : Brand.card,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: active ? Brand.accent : _border),
          ),
          child: Row(
            children: [
              Icon(icon, size: 14, color: active ? Brand.onAccent : _muted),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: active ? Brand.onAccent : _muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuPill extends StatelessWidget {
  const _MenuPill({
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final int value;
  final List<String> options;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 32,
      padding: const EdgeInsets.only(left: 10, right: 4),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: value,
          isExpanded: true,
          isDense: true,
          icon: Icon(PhosphorIconsRegular.caretDown, size: 15, color: _muted),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: _ink,
          ),
          items: [
            for (var i = 0; i < options.length; i++)
              DropdownMenuItem(
                value: i,
                child: Text(options[i], overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (next) {
            if (next != null) onChanged(next);
          },
        ),
      ),
    );
  }
}

class _Voice {
  _Voice(this.name);

  final String name;
  int score = 0;
}

class _Leaderboard extends StatelessWidget {
  const _Leaderboard({
    required this.voices,
    required this.weekly,
    required this.onWeekly,
    required this.onDaily,
    super.key,
  });

  final List<_Voice> voices;
  final bool weekly;
  final VoidCallback onWeekly;
  final VoidCallback onDaily;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.emoji_events_outlined, size: 16, color: _ink),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Most active authors',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                    color: _ink,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: _chip,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: _border),
                ),
                child: Row(
                  children: [
                    _Toggle(label: 'Weekly', active: weekly, onTap: onWeekly),
                    _Toggle(label: 'Daily', active: !weekly, onTap: onDaily),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (voices.isEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'No posts in this window.',
                style: TextStyle(fontSize: 12, color: _muted),
              ),
            )
          else
            Row(
              children: [
                for (var i = 0; i < voices.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _VoiceTile(voice: voices[i], first: i == 0),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? Brand.accent : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: active ? Brand.onAccent : _muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _VoiceTile extends StatelessWidget {
  const _VoiceTile({required this.voice, required this.first});

  final _Voice voice;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final letters = voice.name.trim().isEmpty
        ? '?'
        : voice.name
              .trim()
              .split(RegExp(r'\s+'))
              .take(2)
              .map((part) => part[0].toUpperCase())
              .join();
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: _low,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: first ? Brand.accent : Brand.border,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: first ? Brand.accent : _border),
            ),
            child: Text(
              letters,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: first ? Brand.onAccent : _ink,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  voice.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: _ink,
                  ),
                ),
                Text(
                  '${voice.score} pts',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: _muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CaughtUp extends StatelessWidget {
  const _CaughtUp({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _border),
      ),
      child: Column(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _chip,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Icon(PhosphorIconsRegular.sparkle, size: 18, color: _ink),
          ),
          const SizedBox(height: 6),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: _ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, height: 1.4, color: _muted),
          ),
        ],
      ),
    );
  }
}

class PostCard extends StatelessWidget {
  const PostCard({
    required this.post,
    required this.onOpen,
    required this.onToggleLike,
    this.onCreateGroup,
    this.creatingGroup = false,
    this.showAnswer = true,
    this.onAuthor,
    this.onDelete,
    this.index = 0,
    super.key,
  });

  /// Opens the author's profile.
  final VoidCallback? onAuthor;

  /// Your own question (Run 158): a ⋯ menu with Delete on the card.
  final VoidCallback? onDelete;

  /// Position in its list, for the staggered entrance.
  final int index;

  final Post post;
  final VoidCallback onOpen;
  final VoidCallback onToggleLike;
  final VoidCallback? onCreateGroup;
  final bool creatingGroup;
  final bool showAnswer;

  @override
  Widget build(BuildContext context) {
    final liked = post.myReaction != null;
    final letters = post.author.name.trim().isEmpty
        ? '?'
        : post.author.name
              .trim()
              .split(RegExp(r'\s+'))
              .take(2)
              .map((part) => part[0].toUpperCase())
              .join();

    return Tilt3D(
      child: Reveal(
        index: index,
        child: PressScale(
          scale: 0.985,
          child: SoftShadow(
            radius: 20,
            child: Material(
              color: Brand.card,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                onTap: onOpen,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            key: ValueKey('post-author-${post.id}'),
                            onTap: onAuthor,
                            // The poster's photo (Run 149), initials
                            // when they have none.
                            child: _AuthorAvatar(
                              letters: letters,
                              url: post.author.avatarUrl,
                              premium: post.author.premium,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: GestureDetector(
                                        onTap: onAuthor,
                                        child: Text(
                                          post.author.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: _ink,
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (post.author.premium) ...[
                                      const SizedBox(width: 4),
                                      const PremiumBadge(),
                                    ],
                                    if (post.nsfwFlag) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _chip,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                          border: Border.all(color: _border),
                                        ),
                                        child: Text(
                                          AppStrings.flagged,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: Brand.danger,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _ago(post.createdAt),
                                  style: TextStyle(fontSize: 11, color: _muted),
                                ),
                              ],
                            ),
                          ),
                          // Every post shows what it is for (Run 148), so
                          // students can spot doubts, help, collabs and work.
                          const SizedBox(width: 8),
                          PostKindPill(
                            PostKind.of(post.kind),
                            key: ValueKey('post-kind-${post.id}'),
                          ),
                          if (onDelete != null)
                            SizedBox(
                              width: 32,
                              height: 28,
                              child: PopupMenuButton<String>(
                                key: ValueKey('post-card-menu-${post.id}'),
                                tooltip: 'More',
                                padding: EdgeInsets.zero,
                                icon: Icon(
                                  PhosphorIconsRegular.dotsThree,
                                  size: 20,
                                  color: _ink,
                                ),
                                onSelected: (value) {
                                  if (value == 'delete') onDelete!();
                                  if (value == 'open') onOpen();
                                },
                                itemBuilder: (_) => [
                                  const PopupMenuItem(
                                    value: 'open',
                                    child: Text('Open question'),
                                  ),
                                  PopupMenuItem(
                                    key: ValueKey(
                                      'post-card-delete-${post.id}',
                                    ),
                                    value: 'delete',
                                    child: Row(
                                      children: [
                                        Icon(
                                          PhosphorIconsRegular.trash,
                                          size: 18,
                                          color: Brand.danger,
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          AppStrings.deleteQuestion,
                                          style: TextStyle(color: Brand.danger),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (PostTopic.byId(post.topic) case final topic?) ...[
                        Row(
                          children: [
                            Icon(topic.icon, size: 13, color: _muted),
                            const SizedBox(width: 4),
                            Text(
                              PostTopic.labelFor(topic.id, post.topicLabel)!,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: _muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                      ],
                      // Double-tap the question to like it (the text
                      // only, so buttons on the card answer at once).
                      DoubleTapLike(
                        liked: liked,
                        onLike: onToggleLike,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (post.title != null) ...[
                              Text(
                                post.title!,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  height: 1.3,
                                  color: _ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                            ],
                            Text(
                              post.content,
                              maxLines: post.title != null ? 4 : null,
                              overflow: post.title != null
                                  ? TextOverflow.ellipsis
                                  : null,
                              style: TextStyle(
                                fontSize: post.title != null ? 13.5 : 14,
                                fontWeight: post.title != null
                                    ? FontWeight.w400
                                    : FontWeight.w700,
                                height: 1.4,
                                color: post.title != null ? _muted : _ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            PhosphorIconsRegular.quotes,
                            size: 13,
                            color: _faint,
                          ),
                          SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              'In the author\'s own words',
                              style: TextStyle(fontSize: 11.5, color: _faint),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            PhosphorIconsRegular.chartBar,
                            size: 14,
                            color: _muted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            post.commentCount == 0
                                ? 'Awaiting first answer'
                                : AppStrings.commentCount(post.commentCount),
                            style: TextStyle(fontSize: 11, color: _muted),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(height: 1, color: _border),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          // One like per question, in the action bar like
                          // Reddit; answers are upvoted as "Helpful".
                          _LikePill(
                            key: ValueKey('card-like-${post.id}'),
                            liked: liked,
                            count: post.reactionCount,
                            onTap: onToggleLike,
                          ),
                          const SizedBox(width: 6),
                          _CountButton(
                            icon: PhosphorIconsRegular.chatCircle,
                            count: post.commentCount,
                            onTap: onOpen,
                          ),
                          if (onCreateGroup != null) ...[
                            const SizedBox(width: 6),
                            _CountButton(
                              icon: Icons.group_add,
                              label: creatingGroup ? '…' : 'Group',
                              tinted: true,
                              onTap: creatingGroup ? () {} : onCreateGroup!,
                            ),
                          ],
                          const Spacer(),
                          if (showAnswer)
                            Material(
                              color: Brand.accent,
                              borderRadius: BorderRadius.circular(999),
                              child: InkWell(
                                onTap: onOpen,
                                borderRadius: BorderRadius.circular(999),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        PhosphorIconsRegular.notePencil,
                                        size: 14,
                                        color: Brand.onAccent,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        'Answer',
                                        style: TextStyle(
                                          color: Brand.onAccent,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 0.6,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CountButton extends StatelessWidget {
  const _CountButton({
    required this.icon,
    required this.onTap,
    this.count,
    this.label,
    this.tinted = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final int? count;
  final String? label;
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    final foreground = tinted ? _ink : _muted;
    return Material(
      color: tinted ? _chip : Brand.card,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: _border),
          ),
          child: Row(
            children: [
              Icon(icon, size: 14, color: foreground),
              if (count != null || label != null) ...[
                const SizedBox(width: 4),
                Text(
                  label ?? '$count',
                  style: TextStyle(
                    fontSize: label == null ? 12 : 11,
                    fontWeight: FontWeight.w500,
                    color: foreground,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Instagram-style text tabs: For you | Latest.
class _FeedTabs extends StatelessWidget {
  const _FeedTabs({required this.mode, required this.onChanged});

  final int mode;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget tab(int index, String label) {
      final active = mode == index;
      return Expanded(
        child: InkWell(
          key: ValueKey('feed-tab-$index'),
          onTap: () => onChanged(index),
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Column(
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                    color: active ? _ink : _faint,
                  ),
                ),
                const SizedBox(height: 8),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: 2.5,
                  width: active ? 56 : 0,
                  decoration: BoxDecoration(
                    color: _ink,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: _border)),
      ),
      child: Row(children: [tab(0, 'For you'), tab(1, 'Latest')]),
    );
  }
}

class _InterestChip extends StatelessWidget {
  const _InterestChip({required this.option, this.active = true});

  final InterestOption option;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: active ? Brand.card : _chip,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(interestIcon(option.icon), size: 14, color: _ink),
          const SizedBox(width: 5),
          Text(
            option.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: _ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// The interests For You is built from, with an edit button.
class _InterestBar extends StatelessWidget {
  const _InterestBar({required this.interests, required this.onEdit});

  final InterestState? interests;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final state = interests;
    if (state == null) return const SizedBox(height: 30);
    if (!state.personalized) {
      return Row(
        children: [
          Icon(Icons.toggle_off_outlined, size: 18, color: _muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Personalisation is off: showing what is popular and new.',
              style: TextStyle(fontSize: 12.5, color: _muted),
            ),
          ),
          TextButton(onPressed: onEdit, child: const Text('Settings')),
        ],
      );
    }
    if (state.picked.isEmpty) {
      return Material(
        color: Brand.accentSoft,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onEdit,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Brand.accentBorder),
            ),
            child: Row(
              children: [
                Icon(PhosphorIconsRegular.sparkle, size: 22, color: Brand.ink),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Make For You yours',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: _ink,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Pick a few interests and we will put those questions first.',
                        style: TextStyle(fontSize: 12.5, color: _muted),
                      ),
                    ],
                  ),
                ),
                Icon(PhosphorIconsRegular.caretRight, color: _muted),
              ],
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: 32,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final id in state.picked)
            if (state.byId(id) case final option?)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: _InterestChip(option: option),
              ),
          ActionChip(
            key: const ValueKey('edit-interests'),
            avatar: Icon(
              PhosphorIconsRegular.slidersHorizontal,
              size: 15,
              color: _ink,
            ),
            label: const Text('Edit'),
            onPressed: onEdit,
            backgroundColor: Brand.card,
            side: BorderSide(color: _border),
            shape: const StadiumBorder(),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

/// "Because you follow Career growth" above a For You post, with a menu.
class _ReasonLine extends StatelessWidget {
  const _ReasonLine({required this.item, required this.onMore});

  final RankedPost item;
  final VoidCallback onMore;

  IconData get _icon => switch (item.reason?.kind) {
    'interest' || 'learned' => Icons.favorite_border,
    'similar' => PhosphorIconsRegular.sparkle,
    'network' => PhosphorIconsRegular.usersThree,
    'popular' => Icons.local_fire_department_outlined,
    'explore' => PhosphorIconsRegular.compass,
    'yours' => PhosphorIconsRegular.checkCircle,
    _ => Icons.fiber_new_outlined,
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 2),
      child: Row(
        children: [
          Icon(_icon, size: 14, color: _muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              item.reason?.text ?? 'New in the community',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: _muted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          IconButton(
            key: ValueKey('post-more-${item.post.id}'),
            tooltip: 'More',
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            icon: Icon(PhosphorIconsRegular.dotsThree, color: _muted),
            onPressed: onMore,
          ),
        ],
      ),
    );
  }
}

/// The question's like control in the card's action bar: a heart and the
/// count in one rounded pill, red once you like it.
class _LikePill extends StatelessWidget {
  const _LikePill({
    required this.liked,
    required this.count,
    required this.onTap,
    super.key,
  });

  final bool liked;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: liked ? AppStrings.unlikePost : AppStrings.likePost,
      child: Material(
        color: liked ? Brand.dangerSoft : Brand.card,
        shape: StadiumBorder(
          side: BorderSide(color: liked ? const Color(0xFFF5C2C9) : _border),
        ),
        child: InkWell(
          onTap: () {
            tapFeedback();
            onTap();
          },
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  scale: liked ? 1.15 : 1,
                  duration: Motion.medium,
                  curve: Curves.elasticOut,
                  child: Icon(
                    liked ? Icons.favorite : Icons.favorite_border,
                    size: 17,
                    color: liked ? _likedRed : _ink,
                  ),
                ),
                const SizedBox(width: 6),
                AnimatedCount(
                  count,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: liked ? _likedRed : _ink,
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

/// Label filter for both tabs (Run 145): All, Doubts, Help, Collabs, Work.
class _KindStrip extends ConsumerWidget {
  const _KindStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(postKindFilterProvider);
    Widget chip(String? id, String label, IconData? icon, Color? color) {
      final on = current == id;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Material(
          color: on ? Brand.ink : Brand.card,
          shape: StadiumBorder(
            side: BorderSide(color: on ? Brand.ink : Brand.border),
          ),
          child: InkWell(
            key: ValueKey('kind-${id ?? 'all'}'),
            customBorder: const StadiumBorder(),
            onTap: () => ref.read(postKindFilterProvider.notifier).set(id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 14, color: on ? Brand.onAccent : color),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: on ? Brand.onAccent : Brand.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          chip(null, 'All', null, null),
          for (final k in PostKind.all) chip(k.id, k.plural, k.icon, k.color),
        ],
      ),
    );
  }
}

/// A round author photo for feed cards (Run 149): the picture fills the
/// circle; a blue ring marks Premium members.
class _AuthorAvatar extends StatelessWidget {
  const _AuthorAvatar({
    required this.letters,
    required this.url,
    required this.premium,
  });

  final String letters;
  final String? url;
  final bool premium;

  @override
  Widget build(BuildContext context) {
    final image = safeImageProvider(url);
    // Premium members get a story-style gradient ring (Run 152).
    return Container(
      width: 38,
      height: 38,
      padding: EdgeInsets.all(premium ? 2 : 0),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: premium ? SweepGradient(colors: Brand.ringGradient) : null,
      ),
      child: Container(
        padding: EdgeInsets.all(premium ? 1.5 : 0),
        decoration: BoxDecoration(shape: BoxShape.circle, color: Brand.card),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Brand.accent,
            image: image == null
                ? null
                : DecorationImage(
                    image: image,
                    fit: BoxFit.cover,
                    colorFilter: trueColorsFilter(context),
                  ),
          ),
          child: image == null
              ? Text(
                  letters,
                  style: TextStyle(
                    color: Brand.onAccent,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

/// "Trending this week" (Run 156, like X and Threads): phrases and topics
/// rising in the feed. Tap one to search it. Hidden when there is nothing
/// or the server cannot say.
class _TrendingStrip extends ConsumerWidget {
  const _TrendingStrip({required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trending = ref.watch(trendingProvider).value;
    if (trending == null || trending.isEmpty) return const SizedBox.shrink();
    final chips = <Widget>[
      for (final (i, p) in trending.phrases.indexed)
        _TrendChip(
          key: ValueKey('trend-${p.text}'),
          label: p.text,
          count: p.posts,
          hot: i == 0,
          onTap: () => onPick(p.text),
        ),
      for (final t in trending.topics.take(3))
        if (PostTopic.byId(t.id) case final topic?)
          _TrendChip(
            key: ValueKey('trend-topic-${t.id}'),
            label: topic.label,
            icon: PhosphorIconsRegular.trendUp,
            onTap: () => onPick(topic.label),
          ),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(PhosphorIconsFill.fire, size: 14, color: Brand.ink),
              const SizedBox(width: 6),
              Text(
                'Trending this week',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.1,
                  color: Brand.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              children: [
                for (final (i, chip) in chips.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Reveal(index: i, child: chip),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendChip extends StatelessWidget {
  const _TrendChip({
    super.key,
    required this.label,
    required this.onTap,
    this.count,
    this.hot = false,
    this.icon,
  });

  final String label;
  final int? count;
  final bool hot;
  final IconData? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = hot ? Brand.onAccent : Brand.ink;
    return PressScale(
      child: Material(
        color: hot ? Brand.accent : Brand.card,
        shape: StadiumBorder(
          side: BorderSide(color: hot ? Brand.accent : Brand.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null || hot) ...[
                    Icon(icon ?? PhosphorIconsFill.fire, size: 13, color: fg),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  if (count != null && count! > 1) ...[
                    const SizedBox(width: 6),
                    Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: hot
                            ? fg.withValues(alpha: 0.75)
                            : Brand.inkFaint,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Top helpers this week" (Run 156): a story-style row of the people whose
/// answers helped most (upvotes, best answers). Tap someone to open their
/// profile. Rewards helping, not posting a lot.
class _TopHelpersRow extends ConsumerWidget {
  const _TopHelpersRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final helpers = ref.watch(topHelpersProvider).value ?? const [];
    if (helpers.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(PhosphorIconsFill.trophy, size: 14, color: Brand.ink),
              const SizedBox(width: 6),
              Text(
                'Top helpers this week',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Brand.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            // Photo, name and points, growing with the text size.
            height: 64 + MediaQuery.textScalerOf(context).scale(36),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: helpers.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, i) {
                final h = helpers[i];
                return Reveal(
                  index: i,
                  child: _HelperBubble(
                    helper: h,
                    rank: i,
                    onTap: () {
                      Haptics.select();
                      openPerson(context, ref, h.id);
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _HelperBubble extends StatelessWidget {
  const _HelperBubble({
    required this.helper,
    required this.rank,
    required this.onTap,
  });

  final TopHelper helper;
  final int rank;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final first = helper.name.trim().split(RegExp(r'\s+')).first;
    final initials = helper.name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    final image = safeImageProvider(helper.avatarUrl);
    return Semantics(
      button: true,
      label: '${helper.name}, ${helper.points} helpful points this week',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 66,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: SweepGradient(colors: Brand.ringGradient),
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Brand.canvas,
                      ),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Brand.accent,
                          image: image == null
                              ? null
                              : DecorationImage(
                                  image: image,
                                  fit: BoxFit.cover,
                                ),
                        ),
                        child: image == null
                            ? Text(
                                initials,
                                style: TextStyle(
                                  color: Brand.onAccent,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
                  if (rank < 3)
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 22,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Brand.card,
                          border: Border.all(color: Brand.border),
                        ),
                        child: Icon(
                          PhosphorIconsFill.medal,
                          size: 13,
                          color: const [
                            Color(0xFFC9A86A),
                            Color(0xFF9A9A9F),
                            Color(0xFFA9714B),
                          ][rank],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                helper.isMe ? 'You' : first,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Brand.ink,
                ),
              ),
              Text(
                '${helper.points} pts',
                style: TextStyle(fontSize: 10.5, color: Brand.inkSoft),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Question of the week" (Run 156): a shared prompt that changes every
/// Monday, a small ritual that gives everyone something to talk about.
/// Tap to start a question with it.
class _WeeklyPrompt extends StatelessWidget {
  const _WeeklyPrompt();

  static const prompts = [
    'What is one thing your team should start doing next sprint?',
    'What advice would you give your first-year self?',
    'What made a meeting actually useful for you recently?',
    'Which skill helped your career more than you expected?',
    'What is the kindest feedback you ever got, and why did it work?',
    'What would make your college or office a better place to learn?',
    'Which project are you proudest of, and what did it teach you?',
    'What do you wish managers or seniors knew about juniors?',
    'How do you deal with a deadline that feels impossible?',
    'What is one tool or habit that saves you an hour every week?',
    'When did speaking up make a difference for you?',
    'What should every fresher know before their first internship?',
  ];

  /// The same prompt for everyone during a week (weeks counted from a
  /// fixed Monday, in UTC).
  static String forDate(DateTime now) {
    final monday = DateTime.utc(2026, 1, 5);
    final weeks = now.toUtc().difference(monday).inDays ~/ 7;
    return prompts[weeks % prompts.length];
  }

  @override
  Widget build(BuildContext context) {
    final prompt = forDate(DateTime.now());
    return Padding(
      padding: EdgeInsets.zero,
      child: PressScale(
        child: Material(
          color: Brand.dark ? const Color(0xFF1C1A17) : const Color(0xFF151413),
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('weekly-prompt'),
            onTap: () {
              Haptics.select();
              context.push(
                Uri(
                  path: '/feed/new',
                  queryParameters: {'title': prompt},
                ).toString(),
              );
            },
            child: Stack(
              children: [
                Positioned(
                  right: -30,
                  top: -40,
                  child: Container(
                    width: 140,
                    height: 140,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [Color(0x55E9DCC3), Color(0x00E9DCC3)],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            PhosphorIconsFill.lightning,
                            size: 14,
                            color: Color(0xFFE9DCC3),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'QUESTION OF THE WEEK',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                              color: const Color(0xFFE9DCC3)
                                  .withValues(alpha: 0.9),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        prompt,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 1.35,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text(
                            'Share your take',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            PhosphorIconsRegular.arrowRight,
                            size: 14,
                            color: Colors.white.withValues(alpha: 0.85),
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
    );
  }
}

/// The feed's right rail on wide screens (Run 160): the weekly prompt,
/// what is trending and who helped most, like X's side column.
class _FeedRail extends StatelessWidget {
  const _FeedRail({required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const ValueKey('feed-rail'),
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 40),
      children: [
        const _WeeklyPrompt(),
        const SizedBox(height: 14),
        _TrendingCard(onPick: onPick),
        const TopHelpersCard(),
        const _RailFooter(),
      ],
    );
  }
}

class _TrendingCard extends ConsumerWidget {
  const _TrendingCard({required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trending = ref.watch(trendingProvider).value;
    if (trending == null || trending.isEmpty) return const SizedBox.shrink();
    return RailCard(
      title: 'Trending this week',
      icon: PhosphorIconsFill.fire,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, p) in trending.phrases.take(5).indexed)
            InkWell(
              key: ValueKey('rail-trend-${p.text}'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => onPick(p.text),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${i + 1} · Trending',
                      style: TextStyle(fontSize: 11, color: _muted),
                    ),
                    Text(
                      p.text,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                    ),
                    Text(
                      p.posts == 1 ? '1 question' : '${p.posts} questions',
                      style: TextStyle(fontSize: 11.5, color: _muted),
                    ),
                  ],
                ),
              ),
            ),
          if (trending.topics.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in trending.topics.take(4))
                  if (PostTopic.byId(t.id) case final topic?)
                    ActionChip(
                      avatar: Icon(
                        PhosphorIconsRegular.trendUp,
                        size: 14,
                        color: _ink,
                      ),
                      label: Text(topic.label),
                      labelStyle: TextStyle(fontSize: 12, color: _ink),
                      backgroundColor: Brand.muted,
                      side: BorderSide(color: _border),
                      onPressed: () => onPick(topic.label),
                    ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RailFooter extends StatelessWidget {
  const _RailFooter();

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 11.5, color: _muted);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          InkWell(
            onTap: () => context.push('/legal/terms'),
            child: Text('Terms', style: style),
          ),
          InkWell(
            onTap: () => context.push('/legal/privacy'),
            child: Text('Privacy', style: style),
          ),
          Text('© 2026 Talk It Out', style: style),
        ],
      ),
    );
  }
}
