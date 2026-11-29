import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:talk_it_out/features/feed/question_rail.dart';
import 'package:talk_it_out/core/ui/rail_layout.dart';
import 'package:talk_it_out/features/feed/post_insights_sheet.dart';
import 'package:talk_it_out/core/ui/person_avatar.dart';
import 'package:talk_it_out/core/ui/skeleton.dart';
import 'package:talk_it_out/features/feed/ai_extras.dart';
import 'package:talk_it_out/features/premium/premium_providers.dart';
import 'package:talk_it_out/features/premium/stickers.dart';
import 'package:talk_it_out/features/feed/data/post_topic.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/screen_async.dart';
import 'package:talk_it_out/core/utils/relative_time.dart';
import 'package:talk_it_out/core/widgets/async_body.dart';
import 'package:talk_it_out/features/auth/session_controller.dart';
import 'package:talk_it_out/features/feed/data/comment.dart';
import 'package:talk_it_out/features/feed/data/post.dart';
import 'package:talk_it_out/features/feed/feed_providers.dart';
import 'package:talk_it_out/features/feed/saved_posts.dart';
import 'package:talk_it_out/core/ui/back_disc.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/features/discovery/discovery_providers.dart';
import 'package:talk_it_out/features/discovery/safety_actions.dart';
import 'package:talk_it_out/features/discovery/person_profile_screen.dart';
import 'package:talk_it_out/core/share/share_links.dart';
import 'package:talk_it_out/features/discovery/likers_sheet.dart';
import 'package:talk_it_out/features/feed/edit_sheets.dart';
import 'package:talk_it_out/core/ui/page_padding.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/core/ui/double_tap_like.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/premium_badge.dart';

// Stitch Monochrome Precision tokens
Color get _kPrimary => Brand.accent;
Color get _kSurface => Brand.card;
Color get _kSurfaceMuted => Brand.muted;
Color get _kSurfaceSubtle => Brand.canvas;
Color get _kBorderSubtle => Brand.border;
Color get _kTextPrimary => Brand.ink;
Color get _kTextSecondary => Brand.inkSoft;
Color get _kTextTertiary => Brand.inkFaint;

class PostDetailScreen extends ConsumerStatefulWidget {
  const PostDetailScreen({required this.postId, super.key});

  final String postId;

  @override
  ConsumerState<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends ConsumerState<PostDetailScreen> {
  final _comment = TextEditingController();
  final _commentFocus = FocusNode();
  var _busy = false;
  var _postPublicly = true;
  String? _error;
  String _sortMode = 'TOP FIRST';

  PopupMenuItem<String> _buildSortMenuItem(String value, String label) {
    final isSelected = _sortMode == value;
    return PopupMenuItem<String>(
      value: value,
      height: 38,
      child: Row(
        children: [
          Icon(
            isSelected ? PhosphorIconsRegular.check : Icons.circle_outlined,
            size: 14,
            color: isSelected ? _kTextPrimary : Colors.transparent,
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: _kTextPrimary,
            ),
          ),
        ],
      ),
    );
  }

  /// Comments come oldest-first from the API.
  /// Top answers: the asker's best answer first, then the most upvoted,
  /// then the oldest (like Stack Overflow). Newest and oldest are by time.
  List<Comment> _sorted(List<Comment> items) {
    final list = [...items];
    switch (_sortMode) {
      case 'NEWEST':
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case 'OLDEST':
        list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      default:
        list.sort((a, b) {
          if (a.isBest != b.isBest) return a.isBest ? -1 : 1;
          final votes = b.voteCount.compareTo(a.voteCount);
          return votes != 0 ? votes : a.createdAt.compareTo(b.createdAt);
        });
    }
    return list;
  }

  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
    } on RepositoryException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  /// Like or unlike the question (the heart, or a double tap to like).
  Future<void> _toggleLike(Post post) async {
    Haptics.light();
    final repo = ref.read(feedRepositoryProvider);
    try {
      if (post.myReaction == null) {
        await repo.addReaction(post.id, type: 'like');
      } else {
        await repo.removeReaction(post.id);
      }
      ref.invalidate(postDetailProvider(widget.postId));
      ref.invalidate(feedProvider);
      ref.invalidate(forYouProvider);
    } on RepositoryException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _vote(Comment comment) => _act(() async {
    Haptics.light();
    await ref
        .read(feedRepositoryProvider)
        .voteComment(widget.postId, comment.id, up: !comment.votedByMe);
    ref.invalidate(commentsProvider(widget.postId));
  });

  Future<void> _markBest(Post post, Comment comment) => _act(() async {
    await ref
        .read(feedRepositoryProvider)
        .setBestAnswer(widget.postId, comment.isBest ? null : comment.id);
    ref.invalidate(commentsProvider(widget.postId));
    ref.invalidate(postDetailProvider(widget.postId));
  });

  Future<void> _toggleFollow(Post post) => _act(() async {
    final following = await ref
        .read(feedRepositoryProvider)
        .setFollowing(widget.postId, following: !post.following);
    ref.invalidate(postDetailProvider(widget.postId));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: _kPrimary,
          content: Text(
            following
                ? "Following. You'll be notified about new answers."
                : 'Unfollowed. No more notifications for this question.',
          ),
        ),
      );
    }
  });

  Future<void> _editComment(Comment comment) async {
    final text = await showEditTextSheet(
      context,
      title: 'Edit your answer',
      initial: comment.content,
      maxLength: 2000,
    );
    if (text == null || text == comment.content) return;
    await _act(() async {
      await ref
          .read(feedRepositoryProvider)
          .editComment(widget.postId, comment.id, content: text);
      ref.invalidate(commentsProvider(widget.postId));
    });
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return '?';
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }

  @override
  void dispose() {
    _comment.dispose();
    _commentFocus.dispose();
    super.dispose();
  }

  /// Premium stickers (Run 149): pick one and post it as an answer.
  Future<void> _sendSticker() async {
    if (!ref.read(isPremiumProvider)) {
      context.push('/premium');
      return;
    }
    final token = await showStickerPicker(context);
    if (token == null || !mounted) return;
    _comment.text = token;
    await _addComment();
  }

  Future<void> _addComment() async {
    if (_comment.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(feedRepositoryProvider)
          .addComment(widget.postId, content: _comment.text);
      _comment.clear();
      ref.invalidate(commentsProvider(widget.postId));
      ref.invalidate(postDetailProvider(widget.postId));
      ref.invalidate(feedProvider);
      ref.invalidate(forYouProvider);
    } on RepositoryException catch (error) {
      setState(() => _error = error.message);
    } catch (_) {
      setState(() => _error = AppStrings.errorGeneric);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A link to this question on the web; elsewhere the question itself.
  String _shareText(Post post) {
    if (kIsWeb) {
      final base = Uri.base;
      return '${base.origin}${base.path}#/feed/${post.id}';
    }
    final title = post.title;
    return title == null ? post.content : '$title\n\n${post.content}';
  }

  Future<void> _copy(String text, String done) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    }
  }

  Future<void> _onMenu(String action, Post post) async {
    switch (action) {
      case 'follow':
        await _toggleFollow(post);
      case 'share':
        final text = questionShareText(post);
        if (!await shareText(text, subject: post.title)) {
          await _copy(text, AppStrings.questionCopied);
        }
      case 'link':
        await _copy(
          _shareText(post),
          kIsWeb ? AppStrings.linkCopied : AppStrings.questionCopied,
        );
      case 'text':
        final title = post.title;
        await _copy(
          title == null ? post.content : '$title\n\n${post.content}',
          AppStrings.questionCopied,
        );
      case 'save':
        await ref.read(savedPostsProvider.notifier).toggle(post.id);
      case 'group':
        await _createGroup();
      case 'delete':
        await _deletePost();
      case 'report':
        if (await showReportQuestionSheet(context, ref, post.id) && mounted) {
          context.pop();
        }
      case 'block':
        if (await confirmAndBlock(
              context,
              ref,
              post.author.id,
              post.author.name,
            ) &&
            mounted) {
          context.pop();
        }
    }
  }

  /// Starts a reply: mentions the person in the comment box and focuses it.
  void _reply(String name) {
    final mention = '@$name ';
    if (!_comment.text.startsWith(mention)) {
      _comment.text = '$mention${_comment.text}';
    }
    _comment.selection = TextSelection.collapsed(offset: _comment.text.length);
    _commentFocus.requestFocus();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  Future<bool> _confirm(String message, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _kSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        content: Text(
          message,
          style: TextStyle(fontSize: 13.5, color: _kTextPrimary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              AppStrings.cancel,
              style: TextStyle(color: _kTextSecondary),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _kPrimary),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  void _refreshComments() {
    ref.invalidate(commentsProvider(widget.postId));
    ref.invalidate(postDetailProvider(widget.postId));
    ref.invalidate(feedProvider);
    ref.invalidate(forYouProvider);
  }

  Future<void> _report(Comment comment) async {
    final report = !comment.reportedByMe;
    String? reason;
    if (report) {
      reason = await pickCommentReportReason(context);
      if (reason == null || !mounted) return;
    }
    try {
      await ref
          .read(feedRepositoryProvider)
          .reportComment(
            widget.postId,
            comment.id,
            report: report,
            reason: reason,
          );
      ref.invalidate(commentsProvider(widget.postId));
      _snack(report ? AppStrings.commentReported : AppStrings.reportWithdrawn);
    } on RepositoryException catch (error) {
      _snack(error.message);
    } catch (_) {
      _snack(AppStrings.errorGeneric);
    }
  }

  Future<void> _removeComment(Comment comment) async {
    if (!await _confirm(AppStrings.removeCommentConfirm, AppStrings.remove)) {
      return;
    }
    try {
      await ref
          .read(feedRepositoryProvider)
          .deleteComment(widget.postId, comment.id);
      _refreshComments();
      _snack(AppStrings.commentRemoved);
    } on RepositoryException catch (error) {
      _snack(error.message);
    } catch (_) {
      _snack(AppStrings.errorGeneric);
    }
  }

  Future<void> _deletePost() async {
    if (!await _confirm(AppStrings.deleteQuestionConfirm, AppStrings.delete)) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(feedRepositoryProvider).deletePost(widget.postId);
      ref.invalidate(feedProvider);
      ref.invalidate(forYouProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(AppStrings.questionDeleted)));
      context.go('/feed');
    } on RepositoryException catch (error) {
      setState(() => _error = error.message);
    } catch (_) {
      setState(() => _error = AppStrings.errorGeneric);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createGroup() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final group = await ref
          .read(feedRepositoryProvider)
          .createGroupFromPost(widget.postId);
      if (mounted) context.go('/groups/${group.id}');
    } on RepositoryException catch (error) {
      setState(() => _error = error.message);
    } catch (_) {
      setState(() => _error = AppStrings.errorGeneric);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final postState = ref.watch(postDetailProvider(widget.postId));
    final comments = ref.watch(commentsProvider(widget.postId));
    final post = postState.value;
    final liveComments = comments.value ?? const <Comment>[];
    final userId = ref.watch(sessionProvider).value?.id;
    final saved = ref.watch(savedPostsProvider).contains(widget.postId);
    final screenWidth = MediaQuery.sizeOf(context).width;
    // Wide screens put a rail beside the question (Run 160): the column's
    // padding follows the column's own width.
    final hPad = pageHPad(RailLayout.mainWidth(screenWidth));

    return Scaffold(
      backgroundColor: _kSurface,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(56),
        child: Container(
          decoration: BoxDecoration(
            color: Brand.card,
            border: Border(bottom: BorderSide(color: Brand.border)),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  IconButton(
                    icon: const BackDisc(),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 4),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TALK IT OUT',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: Brand.inkSoft,
                        ),
                      ),
                      Text(
                        'Question',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                          color: Brand.ink,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  if (post != null)
                    PopupMenuButton<String>(
                      key: const ValueKey('post-menu'),
                      tooltip: 'More',
                      icon: Icon(
                        PhosphorIconsRegular.dotsThreeVertical,
                        size: 22,
                        color: Brand.ink,
                      ),
                      onSelected: (action) => _onMenu(action, post),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          key: const ValueKey('follow-question'),
                          value: 'follow',
                          child: Text(
                            post.following
                                ? 'Unfollow question'
                                : 'Follow question',
                          ),
                        ),
                        const PopupMenuItem(
                          key: ValueKey('share-question'),
                          value: 'share',
                          child: Text('Share question'),
                        ),
                        PopupMenuItem(
                          value: 'link',
                          child: Text(
                            kIsWeb
                                ? AppStrings.copyLink
                                : AppStrings.copyQuestion,
                          ),
                        ),
                        if (kIsWeb)
                          const PopupMenuItem(
                            value: 'text',
                            child: Text(AppStrings.copyQuestion),
                          ),
                        PopupMenuItem(
                          value: 'save',
                          child: Text(
                            saved
                                ? AppStrings.unsaveQuestion
                                : AppStrings.saveQuestion,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'group',
                          enabled: !_busy,
                          child: const Text(AppStrings.createGroupFromPost),
                        ),
                        if (post.author.id == userId)
                          PopupMenuItem(
                            key: const ValueKey('delete-question'),
                            value: 'delete',
                            enabled: !_busy,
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
                        if (post.author.id != userId) ...[
                          const PopupMenuItem(
                            key: ValueKey('report-question'),
                            value: 'report',
                            child: Text('Report question'),
                          ),
                          PopupMenuItem(
                            key: const ValueKey('block-author'),
                            value: 'block',
                            child: Text(
                              'Block ${post.author.name.split(' ').first}',
                              style: TextStyle(color: Colors.red.shade800),
                            ),
                          ),
                        ],
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: AsyncBody(
        status: asyncStatus(postState, isEmpty: false),
        errorMessage: errorText(postState.error),
        onRetry: () => ref.invalidate(postDetailProvider(widget.postId)),
        empty: const SizedBox.shrink(),
        child: post == null
            ? const SizedBox.shrink()
            : RailLayout(
                main: Stack(
                  children: [
                    ListView(
                      padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 120),
                      children: [
                        // Sub-header context row (matches image4)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: _kSurfaceSubtle,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: _kBorderSubtle),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: _kPrimary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'PUBLIC FEED',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                    color: _kTextSecondary,
                                  ),
                                ),
                              ),
                              IconButton(
                                constraints: const BoxConstraints(
                                  minWidth: 28,
                                  minHeight: 28,
                                ),
                                padding: EdgeInsets.zero,
                                icon: Icon(
                                  saved
                                      ? PhosphorIconsFill.bookmarkSimple
                                      : PhosphorIconsRegular.bookmarkSimple,
                                  size: 18,
                                  color: saved ? _kPrimary : _kTextSecondary,
                                ),
                                tooltip: saved
                                    ? AppStrings.unsaveQuestion
                                    : AppStrings.saveQuestion,
                                onPressed: () => ref
                                    .read(savedPostsProvider.notifier)
                                    .toggle(widget.postId),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                constraints: const BoxConstraints(
                                  minWidth: 28,
                                  minHeight: 28,
                                ),
                                padding: EdgeInsets.zero,
                                icon: Icon(
                                  PhosphorIconsRegular.shareNetwork,
                                  size: 18,
                                  color: _kTextSecondary,
                                ),
                                tooltip: kIsWeb
                                    ? AppStrings.copyLink
                                    : AppStrings.copyQuestion,
                                onPressed: () => _copy(
                                  _shareText(post),
                                  kIsWeb
                                      ? AppStrings.linkCopied
                                      : AppStrings.questionCopied,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Main Original Post Card (matches image4)
                        Reveal(
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: _kSurface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: _kBorderSubtle),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x06000000),
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Author Row (opens their profile)
                                InkWell(
                                  key: const ValueKey('post-author'),
                                  onTap: () =>
                                      openPerson(context, ref, post.author.id),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Row(
                                    children: [
                                      // Their photo, as in the feed (Run 158).
                                      PersonAvatar(
                                        name: post.author.name,
                                        url: post.author.avatarUrl,
                                        size: 40,
                                        premium: post.author.premium,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Text(
                                                  post.author.name,
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w700,
                                                    color: _kTextPrimary,
                                                  ),
                                                ),
                                                if (post.author.premium) ...[
                                                  const SizedBox(width: 5),
                                                  const PremiumBadge(size: 14),
                                                ],
                                              ],
                                            ),
                                            SizedBox(height: 1),
                                            Text(
                                              post.editedAt == null
                                                  ? relativeTime(post.createdAt)
                                                  : '${relativeTime(post.createdAt)} · edited',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: _kTextSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _kSurfaceMuted,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: Text(
                                          post.nsfwFlag
                                              ? AppStrings.flagged
                                              : 'Public',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.6,
                                            color: _kTextSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),

                                if (PostTopic.byId(post.topic)
                                    case final topic?) ...[
                                  Row(
                                    children: [
                                      Icon(
                                        topic.icon,
                                        size: 14,
                                        color: _kTextSecondary,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        PostTopic.labelFor(
                                          topic.id,
                                          post.topicLabel,
                                        )!,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: _kTextSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                ],
                                // Double-tap the question to like it.
                                DoubleTapLike(
                                  liked: post.myReaction != null,
                                  onLike: () => _toggleLike(post),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (post.title != null) ...[
                                        Text(
                                          post.title!,
                                          style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w700,
                                            height: 1.3,
                                            color: _kTextPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                      ],
                                      Text(
                                        post.content,
                                        style: TextStyle(
                                          fontSize: 14,
                                          height: 1.5,
                                          color: _kTextPrimary,
                                        ),
                                      ),
                                      if (looksTranslatable(
                                        '${post.title ?? ''} ${post.content}',
                                      ))
                                        TranslateLink(
                                          text: post.title == null
                                              ? post.content
                                              : '${post.title}\n\n${post.content}',
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),

                                // Reaction & Encryption Bar (wraps on narrow phones)
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        InkWell(
                                          onTap: () => _toggleLike(post),
                                          child: Row(
                                            children: [
                                              Icon(
                                                post.myReaction != null
                                                    ? Icons.favorite
                                                    : Icons.favorite_border,
                                                size: 18,
                                                color: post.myReaction != null
                                                    ? Brand.danger
                                                    : _kTextSecondary,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                '${post.reactionCount}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: _kTextSecondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 16),
                                        Row(
                                          children: [
                                            Icon(
                                              PhosphorIconsRegular.chatCircle,
                                              size: 18,
                                              color: _kTextSecondary,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              '${post.commentCount}',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: _kTextSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (post.reactionCount > 0) ...[
                                          const SizedBox(width: 6),
                                          TextButton(
                                            key: const ValueKey('liked-by'),
                                            onPressed: () => showLikersSheet(
                                              context,
                                              post.id,
                                            ),
                                            style: TextButton.styleFrom(
                                              foregroundColor: _kTextSecondary,
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            child: const Text(
                                              'Liked by',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                decoration:
                                                    TextDecoration.underline,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          PhosphorIconsRegular.lockSimple,
                                          size: 14,
                                          color: _kTextTertiary,
                                        ),
                                        SizedBox(width: 4),
                                        Text(
                                          'Public',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.6,
                                            color: _kTextTertiary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Your own question: Edit and Delete in plain sight
                        // (Run 158), not only in the menu.
                        if (post.author.id == userId) ...[
                          _OwnerActions(busy: _busy, onDelete: _deletePost),
                          // How it is doing (Run 159): free counts, Premium
                          // details.
                          PostInsightsStrip(postId: widget.postId),
                          const SizedBox(height: 6),
                        ],
                        // Create-group banner: offered to the post author only.
                        if (post.author.id == userId)
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: _kSurfaceSubtle,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: _kBorderSubtle),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Icon(
                                            PhosphorIconsRegular.graph,
                                            size: 18,
                                            color: _kPrimary,
                                          ),
                                          SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              'Launch Group from this Topic',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: _kTextPrimary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _kPrimary,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        'Controller',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                          color: Brand.onAccent,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  AppStrings.createGroupFromPostBody,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.4,
                                    color: _kTextSecondary,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 22,
                                          height: 22,
                                          decoration: BoxDecoration(
                                            color: _kSurfaceMuted,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            PhosphorIconsRegular.user,
                                            size: 13,
                                            color: _kTextSecondary,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          'You become the controller',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                            color: _kTextSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                    FilledButton(
                                      onPressed: _busy ? null : _createGroup,
                                      style: FilledButton.styleFrom(
                                        backgroundColor: _kPrimary,
                                        foregroundColor: Brand.onAccent,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 8,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            'Create Group',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          SizedBox(width: 4),
                                          Icon(
                                            PhosphorIconsRegular.arrowRight,
                                            size: 14,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 16),

                        // Discussion Section Header (matches image4)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'Discussion',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                    color: _kTextPrimary,
                                  ),
                                ),
                                SizedBox(width: 6),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: _kSurfaceMuted,
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(999),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    child: Text(
                                      '${liveComments.length}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: _kTextSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            PopupMenuButton<String>(
                              tooltip: 'Sort discussion thread',
                              offset: const Offset(0, 24),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                                side: BorderSide(color: _kBorderSubtle),
                              ),
                              color: _kSurface,
                              elevation: 4,
                              initialValue: _sortMode,
                              onSelected: (val) {
                                setState(() => _sortMode = val);
                              },
                              itemBuilder: (ctx) => [
                                _buildSortMenuItem('TOP FIRST', 'Top answers'),
                                _buildSortMenuItem('NEWEST', 'Newest first'),
                                _buildSortMenuItem('OLDEST', 'Oldest first'),
                              ],
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: _kSurfaceMuted,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: _kBorderSubtle),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      switch (_sortMode) {
                                        'NEWEST' => 'Newest first',
                                        'OLDEST' => 'Oldest first',
                                        _ => 'Top answers',
                                      },
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: _kTextPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      PhosphorIconsRegular.caretDown,
                                      size: 15,
                                      color: _kTextSecondary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // AI summary of the answers (Run 156).
                        if (liveComments.length >= 3)
                          AnswerSummaryCard(
                            postId: widget.postId,
                            answerCount: liveComments.length,
                          ),

                        // Rich 3-tier Discussion Thread (dynamically sorted & filtered)
                        if (comments.isLoading && !comments.hasValue)
                          const SkeletonCards(count: 3)
                        else if (comments.hasError && !comments.hasValue)
                          Center(
                            child: TextButton(
                              onPressed: () => ref.invalidate(
                                commentsProvider(widget.postId),
                              ),
                              child: Text(
                                '${errorText(comments.error)} ${AppStrings.retry}',
                              ),
                            ),
                          )
                        else if (liveComments.isEmpty)
                          Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Center(
                              child: Text(
                                AppStrings.commentsEmpty,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: _kTextSecondary,
                                ),
                              ),
                            ),
                          ),
                        for (final (i, comment) in _sorted(
                          liveComments,
                        ).indexed) ...[
                          Reveal(
                            index: i + 1,
                            child: _DiscussionItem(
                              authorInitials: _initials(comment.author.name),
                              authorAvatarUrl: comment.author.avatarUrl,
                              authorName: comment.author.name,
                              authorPremium: comment.author.premium,
                              isAuthor: comment.author.id == post.author.id,
                              timeAgo: comment.editedAt == null
                                  ? relativeTime(comment.createdAt)
                                  : '${relativeTime(comment.createdAt)} · edited',
                              content: comment.content,
                              likesCount: '',
                              commentId: comment.id,
                              voteCount: comment.voteCount,
                              votedByMe: comment.votedByMe,
                              isBest: comment.isBest,
                              canVote:
                                  userId != null && comment.author.id != userId,
                              canMarkBest:
                                  userId != null && post.author.id == userId,
                              canEdit:
                                  userId != null && comment.author.id == userId,
                              onVote: () => _vote(comment),
                              // Your own answer cannot be upvoted (server
                              // rule); say so instead of ignoring the tap.
                              onVoteBlocked:
                                  userId != null && comment.author.id == userId
                                  ? () =>
                                        _snack(AppStrings.cannotUpvoteOwnAnswer)
                                  : null,
                              onMarkBest: () => _markBest(post, comment),
                              onEdit: () => _editComment(comment),
                              reportCount: comment.reportCount,
                              reportedByMe: comment.reportedByMe,
                              canReport:
                                  userId != null && comment.author.id != userId,
                              canRemove:
                                  userId != null &&
                                  (comment.author.id == userId ||
                                      post.author.id == userId),
                              onReply: () => _reply(comment.author.name),
                              onReport: () => _report(comment),
                              onRemove: () => _removeComment(comment),
                              onAuthor: () =>
                                  openPerson(context, ref, comment.author.id),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),

                    // Bottom Floating Comment Composer (matches image4)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 14),
                        decoration: BoxDecoration(
                          color: _kSurface,
                          border: Border(
                            top: BorderSide(color: _kBorderSubtle),
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x10000000),
                              blurRadius: 10,
                              offset: Offset(0, -3),
                            ),
                          ],
                        ),
                        child: SafeArea(
                          top: false,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Status Toggles Bar (wraps on narrow phones)
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  GestureDetector(
                                    onTap: () => setState(
                                      () => _postPublicly = !_postPublicly,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 32,
                                          height: 18,
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                            color: _postPublicly
                                                ? _kPrimary
                                                : _kBorderSubtle,
                                          ),
                                          padding: const EdgeInsets.all(2),
                                          alignment: _postPublicly
                                              ? Alignment.centerRight
                                              : Alignment.centerLeft,
                                          child: Container(
                                            width: 14,
                                            height: 14,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: Brand.card,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          'Answer with my name',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: _kTextPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 5,
                                        height: 5,
                                        decoration: BoxDecoration(
                                          color: _kPrimary,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        _postPublicly
                                            ? 'Shown with your name'
                                            : 'Turn on to comment',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: _kTextSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),

                              // Input Surface
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: _kSurfaceMuted,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _comment,
                                        focusNode: _commentFocus,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: _kTextPrimary,
                                        ),
                                        decoration: InputDecoration(
                                          hintText: 'Write an answer…',
                                          hintStyle: TextStyle(
                                            fontSize: 13,
                                            color: _kTextTertiary,
                                          ),
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          contentPadding: EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 8,
                                          ),
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      key: const ValueKey('comment-sticker'),
                                      tooltip: 'Stickers (Premium)',
                                      onPressed: _busy || !_postPublicly
                                          ? null
                                          : _sendSticker,
                                      icon: const Icon(
                                        PhosphorIconsRegular.sticker,
                                        size: 20,
                                      ),
                                    ),
                                    SizedBox(
                                      width: 32,
                                      height: 32,
                                      child: FilledButton(
                                        // The switch is consent: feed comments
                                        // always show your name.
                                        onPressed: _busy || !_postPublicly
                                            ? null
                                            : _addComment,
                                        style: FilledButton.styleFrom(
                                          backgroundColor: _kPrimary,
                                          foregroundColor: Brand.onAccent,
                                          padding: EdgeInsets.zero,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                        ),
                                        child: _busy
                                            ? SizedBox(
                                                width: 14,
                                                height: 14,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: Brand.onAccent,
                                                    ),
                                              )
                                            : const Icon(
                                                PhosphorIconsRegular.arrowUp,
                                                size: 16,
                                              ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  _error!,
                                  style: TextStyle(
                                    color: Brand.danger,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                rail: QuestionRail(post: post),
              ),
      ),
    );
  }
}

class _DiscussionItem extends StatelessWidget {
  const _DiscussionItem({
    required this.authorName,
    this.authorPremium = false,
    required this.timeAgo,
    required this.content,
    required this.likesCount,
    this.authorInitials,
    this.authorAvatarUrl,
    this.isAuthor = false,
    this.commentId = '',
    this.reportCount,
    this.reportedByMe = false,
    this.canReport = false,
    this.canRemove = false,
    this.onReply,
    this.onReport,
    this.onRemove,
    this.onAuthor,
    this.voteCount = 0,
    this.votedByMe = false,
    this.isBest = false,
    this.canVote = false,
    this.onVoteBlocked,
    this.canMarkBest = false,
    this.canEdit = false,
    this.onVote,
    this.onMarkBest,
    this.onEdit,
  });

  final String commentId;

  /// Upvotes (`API.md` 65); you cannot vote on your own answer.
  final int voteCount;
  final bool votedByMe;
  final bool canVote;

  /// Shown instead of a vote when [canVote] is false (your own answer).
  final VoidCallback? onVoteBlocked;
  final VoidCallback? onVote;

  /// The asker's chosen answer, shown first with a badge.
  final bool isBest;
  final bool canMarkBest;
  final VoidCallback? onMarkBest;
  final bool canEdit;
  final VoidCallback? onEdit;

  /// Opens the commenter's profile.
  final VoidCallback? onAuthor;

  /// Only the question's author gets a count (null for everyone else).
  final int? reportCount;
  final bool reportedByMe;
  final bool canReport;
  final bool canRemove;
  final VoidCallback? onReply;
  final VoidCallback? onReport;
  final VoidCallback? onRemove;

  final String? authorInitials;

  /// The answerer's photo (Run 158); initials when they have none.
  final String? authorAvatarUrl;
  final String authorName;
  final bool authorPremium;
  final String timeAgo;
  final bool isAuthor;
  final String content;
  final String likesCount;

  static PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    String label,
  ) {
    return PopupMenuItem(
      value: value,
      height: 34,
      child: Row(
        children: [
          Icon(icon, size: 14, color: _kTextSecondary),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(fontSize: 12, color: _kTextPrimary)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _kSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isBest ? _kPrimary : _kBorderSubtle,
          width: isBest ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isBest)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                key: ValueKey('best-$commentId'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _kPrimary,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.workspace_premium,
                      size: 13,
                      color: Brand.onAccent,
                    ),
                    SizedBox(width: 4),
                    Text(
                      'Best answer',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Brand.onAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Row(
            children: [
              GestureDetector(
                onTap: onAuthor,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PersonAvatar(
                      name: authorName,
                      url: authorAvatarUrl,
                      size: 26,
                      premium: authorPremium,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      authorName,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _kTextPrimary,
                      ),
                    ),
                    if (authorPremium) ...[
                      const SizedBox(width: 4),
                      const PremiumBadge(),
                    ],
                  ],
                ),
              ),
              if (isAuthor) ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: _kPrimary,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text(
                    'Author',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: Brand.onAccent,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Text(
                '• $timeAgo',
                style: TextStyle(fontSize: 11, color: _kTextTertiary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 34),
            // A Premium sticker (Run 149) or the answer's text.
            child: switch (stickerFromText(content)) {
              final sticker? => Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: StickerView(sticker: sticker, size: 110),
                ),
              ),
              null => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    content,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: _kTextPrimary,
                    ),
                  ),
                  if (looksTranslatable(content)) TranslateLink(text: content),
                ],
              ),
            },
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 34),
            child: Row(
              children: [
                // Upvote, like Stack Overflow and Reddit. Your own answer
                // shows its count but cannot be voted on.
                InkWell(
                  key: ValueKey('vote-$commentId'),
                  onTap: canVote ? onVote : onVoteBlocked,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: votedByMe ? _kPrimary : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: votedByMe ? _kPrimary : _kBorderSubtle,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          votedByMe
                              ? PhosphorIconsFill.thumbsUp
                              : PhosphorIconsRegular.thumbsUp,
                          size: 13,
                          color: votedByMe ? Brand.onAccent : _kTextSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          voteCount == 0 ? 'Helpful' : '$voteCount',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: votedByMe ? Brand.onAccent : _kTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                GestureDetector(
                  key: ValueKey('reply-$commentId'),
                  onTap: onReply,
                  child: Text(
                    'Reply',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: _kTextSecondary,
                    ),
                  ),
                ),
                if (reportCount != null && reportCount! > 0) ...[
                  const SizedBox(width: 12),
                  Row(
                    key: ValueKey('reports-$commentId'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.flag, size: 12, color: _kTextSecondary),
                      const SizedBox(width: 3),
                      Text(
                        AppStrings.reportedTimes(reportCount!),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: _kTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
                const Spacer(),
                PopupMenuButton<String>(
                  key: ValueKey('comment-menu-$commentId'),
                  tooltip: 'Comment actions',
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    PhosphorIconsRegular.dotsThree,
                    size: 16,
                    color: _kTextTertiary,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(color: _kBorderSubtle),
                  ),
                  color: _kSurface,
                  elevation: 3,
                  onSelected: (val) async {
                    switch (val) {
                      case 'copy':
                        await Clipboard.setData(ClipboardData(text: content));
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Comment copied to clipboard'),
                            duration: Duration(seconds: 1),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      case 'report':
                        onReport?.call();
                      case 'remove':
                        onRemove?.call();
                      case 'best':
                        onMarkBest?.call();
                      case 'edit':
                        onEdit?.call();
                    }
                  },
                  itemBuilder: (ctx) => [
                    if (canMarkBest)
                      _menuItem(
                        'best',
                        PhosphorIconsRegular.crown,
                        isBest ? 'Unmark best answer' : 'Mark as best answer',
                      ),
                    if (canEdit)
                      _menuItem(
                        'edit',
                        PhosphorIconsRegular.pencilSimple,
                        'Edit',
                      ),
                    _menuItem('copy', PhosphorIconsRegular.copy, 'Copy Text'),
                    if (canReport)
                      _menuItem(
                        'report',
                        reportedByMe ? Icons.flag : PhosphorIconsRegular.flag,
                        reportedByMe
                            ? AppStrings.withdrawReport
                            : AppStrings.reportComment,
                      ),
                    if (canRemove)
                      _menuItem(
                        'remove',
                        PhosphorIconsRegular.trash,
                        AppStrings.removeComment,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The owner's controls under their own question (Run 158).
class _OwnerActions extends StatelessWidget {
  const _OwnerActions({required this.busy, required this.onDelete});

  final bool busy;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    // Small phones: icons and short labels only, so nothing overflows.
    final narrow = MediaQuery.sizeOf(context).width < 380;
    final buttonStyle = TextButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: EdgeInsets.symmetric(horizontal: narrow ? 6 : 12),
      visualDensity: narrow ? VisualDensity.compact : VisualDensity.standard,
    );
    return Container(
      key: const ValueKey('owner-actions'),
      padding: EdgeInsets.fromLTRB(narrow ? 10 : 14, 6, 4, 6),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Brand.border),
      ),
      child: Row(
        children: [
          Icon(PhosphorIconsRegular.user, size: 16, color: Brand.inkSoft),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              // Questions cannot be edited once posted (the user's rule,
              // Run 160): delete and ask again instead.
              AppStrings.yourQuestionLocked,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Brand.inkSoft,
              ),
            ),
          ),
          TextButton.icon(
            key: const ValueKey('owner-delete-question'),
            onPressed: busy ? null : onDelete,
            style: buttonStyle.copyWith(
              foregroundColor: WidgetStatePropertyAll(Brand.danger),
            ),
            icon: const Icon(PhosphorIconsRegular.trash, size: 17),
            label: const Text(AppStrings.delete),
          ),
        ],
      ),
    );
  }
}
