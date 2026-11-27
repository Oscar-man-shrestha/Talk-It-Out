import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:talk_it_out/core/voice/transcript_cleanup.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/models/enums.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/labels.dart';
import 'package:talk_it_out/core/ui/screen_async.dart';
import 'package:talk_it_out/core/widgets/async_body.dart';
import 'package:talk_it_out/features/auth/session_controller.dart';
import 'package:talk_it_out/features/groups/voice_typing_sheet.dart';
import 'package:talk_it_out/core/utils/image_drop.dart';
import 'package:talk_it_out/features/groups/data/message_reactions.dart';
import 'package:talk_it_out/features/groups/data/my_message_status.dart';
import 'package:talk_it_out/features/groups/data/published_message.dart';
import 'package:talk_it_out/features/groups/group_providers.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/features/groups/chat_image.dart';
import 'package:talk_it_out/features/groups/chat_extras.dart';
import 'package:talk_it_out/features/groups/emoji_picker.dart';
import 'package:talk_it_out/features/discovery/add_members_sheet.dart';
import 'package:talk_it_out/features/groups/tone_hint.dart';
import 'package:talk_it_out/features/discovery/person_profile_screen.dart';
import 'package:talk_it_out/features/invites/invite_sheet.dart';
import 'package:talk_it_out/features/groups/catch_up.dart';
import 'package:talk_it_out/features/groups/composer_helpers.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/features/groups/chat_header.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/emoji_text.dart';
import 'package:talk_it_out/features/premium/member_premium_screens.dart';
import 'package:talk_it_out/features/premium/chat_prefs.dart';
import 'package:talk_it_out/features/premium/premium_providers.dart';

class GroupChatScreen extends ConsumerStatefulWidget {
  const GroupChatScreen({
    required this.groupId,
    this.embedded = false,
    super.key,
  });

  final String groupId;

  /// Shown beside the groups list on wide screens: no back button.
  final bool embedded;

  @override
  ConsumerState<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends ConsumerState<GroupChatScreen> {
  PublishedMessage? _replyingTo;
  final _keys = <String, GlobalKey>{};
  final _scroll = ScrollController();
  var _awayFromLatest = false;

  /// When you last had this chat open, read once on arrival, so the "New
  /// messages" divider stays put while you read (WhatsApp, Slack).
  late final DateTime? _lastReadAtOpen = ref.read(
    groupReadProvider,
  )[widget.groupId];

  @override
  void initState() {
    super.initState();
    // The list is reversed, so offset 0 is the newest message.
    _scroll.addListener(() {
      final away = _scroll.hasClients && _scroll.offset > 320;
      if (away != _awayFromLatest) setState(() => _awayFromLatest = away);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _jumpToLatest() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  GlobalKey _keyFor(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  /// Scrolls to a loaded message and flashes nothing; says so if it is
  /// further back than what is loaded.
  void _scrollTo(String messageId) {
    final ctx = _keys[messageId]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 350),
        alignment: 0.3,
        curve: Curves.easeOut,
      );
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text(AppStrings.olderMessageHint)));
  }

  Future<void> _openSearch() async {
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Brand.card,
      builder: (_) => ChatSearchSheet(groupId: widget.groupId),
    );
    if (id != null && mounted) _scrollTo(id);
  }

  void _setReplyingTo(PublishedMessage message) {
    setState(() => _replyingTo = message);
  }

  void _clearReply() {
    setState(() => _replyingTo = null);
  }

  Future<void> _leaveGroup() async {
    final isController =
        ref.read(groupDetailProvider(widget.groupId)).value?.myRole ==
        GroupRole.controller;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave Group?'),
        content: Text(
          isController
              ? 'Are you sure you want to leave this deliberation? You will no longer receive updates or be able to contribute. The member who joined earliest will become the controller.'
              : 'Are you sure you want to leave this deliberation? You will no longer receive updates or be able to contribute.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Leave Group'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        await ref.read(groupRepositoryProvider).leaveGroup(widget.groupId);
      } on RepositoryException catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error.message)));
        }
        return;
      }
      ref.invalidate(groupsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('You left the group.'),
            backgroundColor: Brand.accent,
          ),
        );
        context.go('/groups');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = ref.watch(groupDetailProvider(widget.groupId));
    final messages = ref.watch(groupMessagesProvider(widget.groupId));
    final items = messages.value ?? const <PublishedMessage>[];
    final isController = group.value?.myRole == GroupRole.controller;
    final currentUserId = ref.watch(sessionProvider).value?.id;
    final controllerId = group.value?.controllerId;
    // The first message that arrived since you last read this chat (not
    // your own); -1 when there is none or this is your first visit.
    final lastRead = _lastReadAtOpen;
    final firstUnread = lastRead == null
        ? -1
        : items.indexWhere(
            (m) =>
                m.publishedAt.isAfter(lastRead) &&
                m.displaySender?.id != currentUserId,
          );

    final members = ref.watch(membersProvider(widget.groupId)).value?.length;
    final mine = ref.watch(myMessagesProvider(widget.groupId)).value;
    final pendingMine = isController
        ? const <MyMessageStatus>[]
        : (mine ?? const <MyMessageStatus>[])
              .where((item) => item.status == MessageStatus.pending)
              .toList();
    DateTime? waitingSince;
    for (final item in pendingMine) {
      final since = waitingSince;
      if (since == null || item.createdAt.isBefore(since)) {
        waitingSince = item.createdAt;
      }
    }
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktop = screenWidth >= 900;
    final isMobile = screenWidth < 600;
    // Run 153: the chat uses the full width on laptops, like WhatsApp
    // Desktop, with modest side margins instead of a narrow centred column.
    final hPad = isDesktop
        ? (screenWidth * 0.04).clamp(24.0, 72.0)
        : (isMobile ? 12.0 : 20.0);

    return Scaffold(
      backgroundColor: Brand.canvas,
      appBar: ChatHeader(
        title: group.value?.agenda ?? AppStrings.groupChatTitle,
        subtitle: [
          if (members != null) members == 1 ? '1 member' : '$members members',
          if (group.value != null)
            isController ? "You're the controller" : "You're a contributor",
        ].join(' · '),
        onBack: widget.embedded ? null : () => context.pop(),
        onTitleTap: () => context.push('/groups/${widget.groupId}/members'),
        actions: [
          IconButton(
            key: const ValueKey('chat-search'),
            tooltip: AppStrings.searchHint,
            icon: const Icon(PhosphorIconsRegular.magnifyingGlass),
            onPressed: _openSearch,
          ),
          IconButton(
            key: const ValueKey('catch-up'),
            tooltip: 'Catch up',
            onPressed: () => showCatchUpSheet(context, widget.groupId),
            icon: const Icon(PhosphorIconsRegular.sparkle),
          ),
          if (isController)
            IconButton(
              tooltip: AppStrings.reviewTitle,
              onPressed: () => context.push('/groups/${widget.groupId}/review'),
              icon: const Icon(PhosphorIconsRegular.listChecks),
            ),
          PopupMenuButton<String>(
            tooltip: 'Session options',
            // Ink on the header's card colour (onAccent made it invisible).
            iconColor: Brand.ink,
            icon: const Icon(PhosphorIconsRegular.dotsThreeVertical),
            onSelected: (value) {
              if (value == 'info') {
                context.push('/groups/${widget.groupId}/info');
              } else if (value == 'members') {
                context.push('/groups/${widget.groupId}/members');
              } else if (value == 'invite') {
                showAddMembersSheet(context, widget.groupId);
              } else if (value == 'invite_link') {
                showInviteSheet(
                  context,
                  groupId: widget.groupId,
                  agenda: group.value?.agenda ?? '',
                );
              } else if (value == 'starred') {
                context.push('/starred');
              } else if (value == 'mine') {
                context.push('/groups/${widget.groupId}/mine');
              } else if (value == 'leave') {
                _leaveGroup();
              } else if (value == 'shield') {
                showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Row(
                      children: [
                        Icon(
                          PhosphorIconsRegular.shield,
                          size: 20,
                          color: Brand.ink,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Peer Anonymity Shield',
                          style: TextStyle(fontSize: 16),
                        ),
                      ],
                    ),
                    content: const Text(
                      'Anonymous messages are hidden from the group but visible to the controller.\n\nEvery message is rewritten for tone, then the controller reviews the original next to the rewrite and decides whether to publish it. Other members never see your original wording.',
                      style: TextStyle(fontSize: 13, height: 1.4),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Understood'),
                      ),
                    ],
                  ),
                );
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                key: ValueKey('menu-group-info'),
                value: 'info',
                child: Row(
                  children: [
                    Icon(PhosphorIconsRegular.info, size: 16),
                    SizedBox(width: 8),
                    Text('Group info'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'members',
                child: Text(AppStrings.membersTitle),
              ),
              if (isController)
                const PopupMenuItem(
                  value: 'invite',
                  child: Row(
                    children: [
                      Icon(PhosphorIconsRegular.userPlus, size: 16),
                      SizedBox(width: 8),
                      Text('Invite members'),
                    ],
                  ),
                ),
              if (isController)
                const PopupMenuItem(
                  key: ValueKey('menu-invite-link'),
                  value: 'invite_link',
                  child: Row(
                    children: [
                      Icon(PhosphorIconsRegular.link, size: 16),
                      SizedBox(width: 8),
                      Text('Invite with a link'),
                    ],
                  ),
                ),
              PopupMenuItem(value: 'mine', child: Text(AppStrings.myMessages)),
              const PopupMenuItem(
                value: 'starred',
                child: Text(AppStrings.starredTitle),
              ),
              PopupMenuItem(
                value: 'shield',
                child: Row(
                  children: [
                    Icon(
                      PhosphorIconsRegular.shield,
                      size: 16,
                      color: Brand.inkSoft,
                    ),
                    SizedBox(width: 8),
                    Text('Safety Shield Info'),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'leave',
                child: Row(
                  children: [
                    Icon(
                      PhosphorIconsRegular.signOut,
                      size: 16,
                      color: Colors.redAccent,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Leave Group',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: ChatWallpaper(
        style: ref.watch(chatThemeProvider).wallpaper,
        child: Column(
          children: [
            _MarkGroupOpened(groupId: widget.groupId),
            // Only while one of your messages waits for review.
            if (group.value != null && waitingSince != null)
              Padding(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 0),
                child: _SessionBanner(
                  agenda: group.value!.agenda,
                  role: roleLabel(group.value!.myRole),
                  memberCount: members,
                  onMembers: () =>
                      context.push('/groups/${widget.groupId}/members'),
                  onMine: () => context.push('/groups/${widget.groupId}/mine'),
                  waitingSince: waitingSince,
                ),
              ),
            if (items.any((m) => m.pinned))
              Padding(
                padding: EdgeInsets.fromLTRB(hPad, 6, hPad, 0),
                child: PinnedBar(
                  message: items.lastWhere((m) => m.pinned),
                  onTap: _scrollTo,
                ),
              ),
            Expanded(
              child: AsyncBody(
                status: asyncStatus(
                  messages,
                  isEmpty: items.isEmpty && pendingMine.isEmpty,
                ),
                errorMessage: errorText(messages.error),
                onRetry: () =>
                    ref.invalidate(groupMessagesProvider(widget.groupId)),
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
                            color: Brand.card,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            PhosphorIconsRegular.chatsCircle,
                            size: 32,
                            color: Brand.ink,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'No messages yet. Start the conversation.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: Brand.inkSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Starts at the newest message; every loaded message is
                // built so a reply quote or search result can jump to it.
                child: Stack(
                  children: [
                    SingleChildScrollView(
                      key: const ValueKey('chat-scroll'),
                      controller: _scroll,
                      reverse: true,
                      padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (ref
                              .watch(
                                groupMessagesProvider(widget.groupId).notifier,
                              )
                              .hasEarlier)
                            Center(
                              child: TextButton.icon(
                                key: const ValueKey('load-earlier'),
                                onPressed: () => ref
                                    .read(
                                      groupMessagesProvider(widget.groupId)
                                          .notifier,
                                    )
                                    .loadEarlier(),
                                icon: const Icon(Icons.history, size: 16),
                                label: const Text(AppStrings.loadEarlier),
                              ),
                            ),
                          for (var i = 0; i < items.length; i++) ...[
                            if (i == 0 ||
                                !sameDay(
                                  items[i - 1].publishedAt,
                                  items[i].publishedAt,
                                ))
                              DateDivider(date: items[i].publishedAt),
                            if (i == firstUnread) const _NewMessagesDivider(),
                            KeyedSubtree(
                              key: _keyFor(items[i].id),
                              child: SwipeToReply(
                                key: ValueKey('swipe-${items[i].id}'),
                                onReply: () => _setReplyingTo(items[i]),
                                child: PublishedMessageTile(
                                  message: items[i],
                                  firstInRun:
                                      i == 0 ||
                                      !continuesRun(items[i - 1], items[i]),
                                  lastInRun:
                                      i == items.length - 1 ||
                                      !continuesRun(items[i], items[i + 1]),
                                  groupId: widget.groupId,
                                  isController: isController,
                                  currentUserId: currentUserId,
                                  controllerId: controllerId,
                                  onReply: () => _setReplyingTo(items[i]),
                                  onQuoteTap: _scrollTo,
                                ),
                              ),
                            ),
                          ],
                          for (final p in pendingMine)
                            _PendingWithWithdraw(item: p),
                        ],
                      ),
                    ),
                    if (_awayFromLatest)
                      Positioned(
                        right: 16,
                        bottom: 12,
                        child: FloatingActionButton.small(
                          key: const ValueKey('jump-latest'),
                          heroTag: null,
                          tooltip: AppStrings.jumpToLatest,
                          backgroundColor: Brand.card,
                          foregroundColor: Brand.ink,
                          elevation: 2,
                          onPressed: _jumpToLatest,
                          child: const Icon(PhosphorIconsRegular.caretDown),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (group.value != null)
              Container(
                decoration: BoxDecoration(
                  color: Brand.card,
                  border: Border(top: BorderSide(color: Brand.border)),
                ),
                padding: EdgeInsets.symmetric(
                  horizontal: isDesktop ? hPad : (isMobile ? 0 : 8.0),
                ),
                child: isController
                    ? _ControllerMessageComposer(
                        groupId: widget.groupId,
                        replyingTo: _replyingTo,
                        onClearReply: _clearReply,
                      )
                    : MessageComposer(
                        groupId: widget.groupId,
                        replyingTo: _replyingTo,
                        onClearReply: _clearReply,
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── Agenda anchor pin ────────────────────────────────────────────────────────

class PublishedMessageTile extends ConsumerStatefulWidget {
  const PublishedMessageTile({
    required this.message,
    this.groupId = '',
    this.isController = false,
    this.currentUserId,
    this.controllerId,
    this.onReply,
    this.onQuoteTap,
    this.firstInRun = true,
    this.lastInRun = true,
    super.key,
  });

  /// Grouping of consecutive messages from one named sender: the name
  /// shows on the first, the avatar on the last (messaging-app style).
  final bool firstInRun;
  final bool lastInRun;

  /// Jumps to the message a reply quotes.
  final ValueChanged<String>? onQuoteTap;

  final PublishedMessage message;
  final String groupId;
  final bool isController;

  /// The signed-in user: their own messages sit on the right.
  final String? currentUserId;

  /// The group's controller: their messages carry the Controller badge.
  final String? controllerId;
  final VoidCallback? onReply;

  @override
  ConsumerState<PublishedMessageTile> createState() =>
      _PublishedMessageTileState();
}

class _PublishedMessageTileState extends ConsumerState<PublishedMessageTile> {
  bool _showReactionsBar = false;

  /// True while the pointer is over the message (desktop actions).
  var _hovering = false;

  void _toggleReactionsBar() {
    setState(() => _showReactionsBar = !_showReactionsBar);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_hasProviderScope) return;
      ref
          .read(messageReactionsProvider.notifier)
          .load(widget.message.groupId, widget.message.id);
    });
  }

  /// The tile is also rendered on its own in widget tests, with no providers.
  bool get _hasProviderScope =>
      context.findAncestorWidgetOfExactType<ProviderScope>() != null ||
      context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() !=
          null;

  Future<void> _toggleReaction(String emoji) async {
    try {
      await ref
          .read(messageReactionsProvider.notifier)
          .toggleReaction(widget.message.groupId, widget.message.id, emoji);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errorText(error) ?? AppStrings.errorGeneric)),
      );
    }
  }

  void _reactWith(String emoji) {
    _toggleReaction(emoji);
    setState(() => _showReactionsBar = false);
  }

  /// The full emoji keyboard; the picked emoji becomes a reaction.
  Future<void> _showAllEmojis() async {
    final emoji = await pickEmoji(context);
    if (emoji != null && mounted) _reactWith(emoji);
  }

  Color _authorColor(String name) {
    if (name.contains('Anonymous')) return Brand.inkSoft;
    final hash = name.codeUnits.fold(0, (acc, c) => acc + c);
    // Sender names in distinct, quiet tones that work in both themes.
    final colors = [Brand.ink, Brand.peachInk, Brand.inkSoft, Brand.accentInk];
    return colors[hash % colors.length];
  }

  Future<void> _togglePin() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(groupRepositoryProvider)
          .setPinned(
            widget.groupId,
            widget.message.id,
            pinned: !widget.message.pinned,
          );
      ref.invalidate(groupMessagesProvider(widget.groupId));
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _deleteMessage() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Message?'),
        content: const Text(
          'This will permanently delete this published message from the group chat for all participants.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await ref
          .read(groupRepositoryProvider)
          .deleteMessage(widget.groupId, widget.message.id);
      ref.invalidate(groupMessagesProvider(widget.groupId));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Message deleted by Controller.'),
            backgroundColor: Brand.accent,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAnonymous = widget.message.displaySender == null;
    final senderName =
        widget.message.displaySender?.name ?? AppStrings.anonymousUser;
    // Decided by id, never by name: anyone can be called "Priya".
    final senderId = widget.message.displaySender?.id;
    final isMe = senderId != null && senderId == widget.currentUserId;
    final isOfficialController =
        senderId != null && senderId == widget.controllerId;

    // Parse potential reply quote
    String? quoteSender;
    String? quoteSnippet;
    String messageBody = widget.message.text;

    if (messageBody.startsWith('> Replying to ')) {
      final lines = messageBody.split('\n\n');
      if (lines.length >= 2) {
        final quoteHeader = lines[0];
        final match = RegExp(r'^> Replying to (.*?):\s*"(.*?)"')
            .firstMatch(quoteHeader);
        if (match != null) {
          quoteSender = match.group(1);
          quoteSnippet = match.group(2);
          messageBody = lines.sublist(1).join('\n\n');
        }
      }
    }
    // Real replies (API.md 50) carry the quote as data.
    final reply = widget.message.replyTo;
    if (reply != null) {
      quoteSender = reply.displaySender?.name ?? AppStrings.anonymousUser;
      quoteSnippet = reply.text;
    }

    final authorColor = _authorColor(senderName);
    final hasScope =
        context.findAncestorWidgetOfExactType<ProviderScope>() != null ||
        context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() !=
            null;
    final reactions = hasScope ? ref.watch(messageReactionsProvider) : null;
    final reactionCounts =
        reactions?.getCounts(widget.message.id) ?? const <String, int>{};
    final screenW = MediaQuery.sizeOf(context).width;
    final isNarrow = screenW < 600;
    final bubbleMaxWidth = isNarrow
        ? screenW * 0.84
        : (screenW < 900 ? 560.0 : math.min(screenW * 0.62, 760.0));

    final emojiOnly =
        isEmojiOnly(messageBody) &&
        widget.message.attachmentId == null &&
        widget.message.poll == null &&
        quoteSender == null;
    final hoverable = !isNarrow;
    // Premium chat themes colour your own bubbles (default: ink).
    final myBubbleColors = hasScope
        ? ref.watch(chatThemeProvider).accent.colors
        : BubbleAccent.ink.colors;
    final starred =
        hasScope &&
        ref.watch(starredProvider).any((m) => m.id == widget.message.id);
    final bubbleColor = isMe ? Brand.accent : Brand.card;
    final metaColor = isMe
        ? Brand.onAccent.withValues(alpha: 0.62)
        : Brand.inkFaint;

    // Time, anonymity shield and "sent" ticks, sized to sit at the end of
    // the last line of text (WhatsApp style).
    final meta = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (starred) ...[
          Icon(PhosphorIconsFill.star, size: 11, color: metaColor),
          const SizedBox(width: 3),
        ],
        if (isAnonymous) ...[
          Icon(PhosphorIconsRegular.shield, size: 11, color: metaColor),
          const SizedBox(width: 3),
        ],
        Text(
          _clock(widget.message.publishedAt),
          style: TextStyle(
            fontSize: 10.5,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: emojiOnly ? Brand.inkFaint : metaColor,
          ),
        ),
        if (isMe) ...[
          const SizedBox(width: 3),
          Icon(
            PhosphorIconsRegular.checks,
            size: 14,
            color: emojiOnly ? Brand.inkFaint : metaColor,
          ),
        ],
      ],
    );

    final header = !isMe && widget.firstInRun
        ? Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  // Named senders open their profile; anonymous ones have
                  // nothing to open.
                  child: GestureDetector(
                    onTap: widget.message.displaySender == null
                        ? null
                        : () => openPerson(
                            context,
                            ref,
                            widget.message.displaySender!.id,
                          ),
                    child: Text(
                      senderName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.1,
                        color: authorColor,
                      ),
                    ),
                  ),
                ),
                if (isAnonymous) ...[
                  const SizedBox(width: 6),
                  const _ShieldedChip(),
                ],
                if (isOfficialController) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Brand.accentSoft,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: Brand.accentBorder),
                    ),
                    child: Text(
                      'CONTROLLER',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        color: Brand.accentInk,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          )
        : null;

    final quote = (quoteSender != null && quoteSnippet != null)
        ? GestureDetector(
            key: ValueKey('quote-${widget.message.id}'),
            onTap: reply == null
                ? null
                : () => widget.onQuoteTap?.call(reply.id),
            child: Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              decoration: BoxDecoration(
                color: isMe
                    ? Brand.onAccent.withValues(alpha: 0.1)
                    : Brand.muted,
                borderRadius: BorderRadius.circular(10),
                border: Border(
                  left: BorderSide(
                    color: isMe ? Brand.onAccent : Brand.ink,
                    width: 3,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    quoteSender,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: isMe ? Brand.onAccent : Brand.ink,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    quoteSnippet,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: isMe
                          ? Brand.onAccent.withValues(alpha: 0.75)
                          : Brand.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
          )
        : null;

    final textStyle = TextStyle(
      fontSize: emojiOnly ? 44 : 15,
      height: emojiOnly ? 1.1 : 1.38,
      letterSpacing: -0.1,
      color: isMe ? Brand.onAccent : Brand.ink,
    );

    final Widget bubble;
    if (emojiOnly) {
      // Big emoji float free, like the messaging apps people know.
      bubble = Column(
        crossAxisAlignment: isMe
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          ?header,
          EmojiText(messageBody, style: textStyle),
          meta,
        ],
      );
    } else {
      // Run 153: a photo fills its bubble edge to edge, like Instagram,
      // and the bubble is exactly as wide as the photo.
      final hasPhoto = widget.message.attachmentId != null;
      final photoWidth = math.min(
        bubbleMaxWidth,
        isNarrow ? screenW * 0.78 : 420.0,
      );
      bubble = Container(
        constraints: BoxConstraints(
          maxWidth: hasPhoto ? photoWidth : bubbleMaxWidth,
        ),
        clipBehavior: hasPhoto ? Clip.antiAlias : Clip.none,
        padding: hasPhoto
            ? const EdgeInsets.only(bottom: 7)
            : const EdgeInsets.fromLTRB(12, 8, 10, 6),
        decoration: BoxDecoration(
          color: bubbleColor,
          gradient: isMe
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: myBubbleColors,
                )
              : null,
          // Rounded, with a tail on the sender's side.
          // Corners on the sender's side tighten inside a run, and the
          // last bubble of a run carries the tail.
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(!isMe && !widget.firstInRun ? 6 : 20),
            topRight: Radius.circular(isMe && !widget.firstInRun ? 6 : 20),
            bottomLeft: Radius.circular(isMe ? 20 : 6),
            bottomRight: Radius.circular(isMe ? 6 : 20),
          ),
          border: isMe ? null : Border.all(color: Brand.border, width: 0.7),
          boxShadow: [
            BoxShadow(
              color: isMe ? const Color(0x1A000000) : const Color(0x0A000000),
              blurRadius: isMe ? 12 : 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (header != null)
              Padding(
                padding: EdgeInsets.only(
                  left: widget.message.attachmentId != null ? 12 : 0,
                  top: widget.message.attachmentId != null ? 8 : 0,
                  bottom: widget.message.attachmentId != null ? 6 : 0,
                ),
                child: header,
              ),
            ?quote,
            if (widget.message.attachmentId != null) ...[
              // Instagram-size photos (Run 153): the full photo, edge to edge.
              ChatImage(
                groupId: widget.groupId,
                attachmentId: widget.message.attachmentId!,
                width: photoWidth,
                square: true,
              ),
              const SizedBox(height: 7),
            ],
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: widget.message.attachmentId != null ? 12 : 0,
              ),
              // Text with the time tucked after its last line.
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 10,
                runSpacing: 2,
                children: [
                  if (messageBody.trim().isNotEmpty)
                    EmojiText(messageBody, style: textStyle),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 1),
                    child: meta,
                  ),
                ],
              ),
            ),
            if (widget.message.poll != null) ...[
              const SizedBox(height: 8),
              PollCard(
                groupId: widget.groupId,
                poll: widget.message.poll!,
                onDark: isMe,
              ),
            ],
          ],
        ),
      );
    }

    // Reactions sit on the bubble's lower edge (iMessage / WhatsApp).
    final reactionBadges = reactionCounts.isEmpty
        ? null
        : Transform.translate(
            offset: const Offset(0, -6),
            child: Padding(
              padding: EdgeInsets.only(
                left: isMe ? 0 : 10,
                right: isMe ? 10 : 0,
              ),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final entry in reactionCounts.entries)
                    _ReactionBadge(
                      emoji: entry.key,
                      count: entry.value,
                      mine:
                          reactions?.hasReacted(widget.message.id, entry.key) ??
                          false,
                      onTap: () => _toggleReaction(entry.key),
                    ),
                ],
              ),
            ),
          );

    final hoverBar = hoverable && _hovering
        ? _HoverActions(
            onReact: _toggleReactionsBar,
            onReply: widget.onReply,
            onMore: () => _openActions(isMe: isMe),
          )
        : SizedBox(width: hoverable ? 96 : 0);

    return Semantics(
      label: '$senderName. ${widget.message.text}',
      child: MouseRegion(
        onEnter: hoverable ? (_) => setState(() => _hovering = true) : null,
        onExit: hoverable ? (_) => setState(() => _hovering = false) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          // Long press on phones opens reactions and actions.
          onLongPress: () {
            tapFeedback();
            _openActions(isMe: isMe);
          },
          child: Padding(
            padding: EdgeInsets.only(
              top: widget.firstInRun ? 5 : 1,
              bottom: reactionBadges == null ? 1 : 0,
            ),
            child: Column(
              crossAxisAlignment: isMe
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: isMe
                      ? MainAxisAlignment.end
                      : MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (!isMe) ...[
                      if (widget.lastInRun)
                        _SenderMark(name: senderName, anonymous: isAnonymous)
                      else
                        const SizedBox(width: 28),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Column(
                        crossAxisAlignment: isMe
                            ? CrossAxisAlignment.end
                            : CrossAxisAlignment.start,
                        children: [
                          // Hover actions sit beside the bubble, centred
                          // on it (Instagram web).
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              if (isMe) hoverBar,
                              Flexible(child: bubble),
                              if (!isMe) hoverBar,
                            ],
                          ),
                          ?reactionBadges,
                        ],
                      ),
                    ),
                  ],
                ),
                // The emoji bar opens under the message (Instagram).
                if (_showReactionsBar)
                  Padding(
                    padding: EdgeInsets.only(
                      left: isMe ? 0 : 36,
                      right: isMe ? 4 : 0,
                      top: 4,
                      bottom: 6,
                    ),
                    child: _ReactionPicker(
                      onPick: _reactWith,
                      onMore: _showAllEmojis,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Remind me about this message (Premium, API.md 80).
  Future<void> _remind() async {
    if (!ref.read(isPremiumProvider)) {
      await showPremiumUpsell(
        context,
        feature: AppStrings.remindMe,
        body: 'Get a reminder about any message, so a decision or a deadline never slips.',
      );
      return;
    }
    final at = await pickLaterTime(context, title: AppStrings.remindMe);
    if (at == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(memberPremiumRepositoryProvider)
          .remind(widget.message.groupId, widget.message.id, at: at);
      ref.invalidate(remindersProvider);
      messenger.showSnackBar(
        const SnackBar(content: Text(AppStrings.remindDone)),
      );
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// Reactions and actions in one sheet (long press on phones, "More" on
  /// desktop).
  Future<void> _openActions({required bool isMe}) async {
    final starred = ref
        .read(starredProvider)
        .any((m) => m.id == widget.message.id);
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ReactionPicker(
                onPick: (emoji) => Navigator.of(ctx).pop('emoji:$emoji'),
                onMore: () => Navigator.of(ctx).pop('emoji-more'),
              ),
              const SizedBox(height: 12),
              _SheetAction(
                icon: PhosphorIconsRegular.arrowBendUpLeft,
                label: 'Reply',
                onTap: () => Navigator.of(ctx).pop('reply'),
              ),
              _SheetAction(
                icon: starred
                    ? PhosphorIconsFill.star
                    : PhosphorIconsRegular.star,
                label: starred
                    ? AppStrings.unstarMessage
                    : AppStrings.starMessage,
                onTap: () => Navigator.of(ctx).pop('star'),
              ),
              _SheetAction(
                icon: PhosphorIconsRegular.alarm,
                label: AppStrings.remindMe,
                onTap: () => Navigator.of(ctx).pop('remind'),
              ),
              _SheetAction(
                icon: PhosphorIconsRegular.copy,
                label: 'Copy text',
                onTap: () => Navigator.of(ctx).pop('copy'),
              ),
              if (widget.isController)
                _SheetAction(
                  icon: widget.message.pinned
                      ? PhosphorIconsFill.pushPin
                      : PhosphorIconsRegular.pushPin,
                  label: widget.message.pinned
                      ? AppStrings.unpin
                      : AppStrings.pin,
                  onTap: () => Navigator.of(ctx).pop('pin'),
                ),
              if (widget.isController)
                _SheetAction(
                  icon: PhosphorIconsRegular.trash,
                  label: 'Delete message',
                  danger: true,
                  onTap: () => Navigator.of(ctx).pop('delete'),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action.startsWith('emoji:')) {
      _toggleReaction(action.substring(6));
    } else if (action == 'emoji-more') {
      _showAllEmojis();
    } else if (action == 'reply') {
      widget.onReply?.call();
    } else if (action == 'star') {
      if (!ref.read(isPremiumProvider)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.starNeedsPremium)),
        );
        context.push('/premium');
        return;
      }
      await ref
          .read(starredProvider.notifier)
          .toggle(
            widget.message,
            widget.message.displaySender?.name ?? AppStrings.anonymousUser,
          );
    } else if (action == 'remind') {
      await _remind();
    } else if (action == 'copy') {
      Clipboard.setData(ClipboardData(text: widget.message.text));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Message copied'),
          duration: Duration(seconds: 1),
        ),
      );
    } else if (action == 'pin') {
      _togglePin();
    } else if (action == 'delete') {
      _deleteMessage();
    }
  }
}

/// The quick reaction row (also inside the long-press sheet).
class _ReactionPicker extends StatelessWidget {
  const _ReactionPicker({required this.onPick, required this.onMore});

  final ValueChanged<String> onPick;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Brand.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final emoji in kReactionEmojis)
            PressScale(
              scale: 0.85,
              child: InkWell(
                onTap: () => onPick(emoji),
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: EmojiGlyph(emoji, size: 24),
                ),
              ),
            ),
          InkWell(
            onTap: onMore,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              margin: const EdgeInsets.only(left: 2),
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Brand.muted,
                shape: BoxShape.circle,
              ),
              child: Icon(
                PhosphorIconsRegular.plus,
                size: 18,
                color: Brand.inkSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReactionBadge extends StatelessWidget {
  const _ReactionBadge({
    required this.emoji,
    required this.count,
    required this.mine,
    required this.onTap,
  });

  final String emoji;
  final int count;
  final bool mine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: mine ? Brand.ink : Brand.card,
      shape: StadiumBorder(
        side: BorderSide(color: mine ? Brand.ink : Brand.border),
      ),
      elevation: 1,
      shadowColor: const Color(0x22000000),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              EmojiGlyph(emoji, size: 13),
              if (count > 1) ...[
                const SizedBox(width: 3),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: mine ? Brand.onAccent : Brand.ink,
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

/// Small round buttons beside a message while the pointer is over it.
class _HoverActions extends StatelessWidget {
  const _HoverActions({
    required this.onReact,
    required this.onReply,
    required this.onMore,
  });

  final VoidCallback onReact;
  final VoidCallback? onReply;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String tip, VoidCallback? onTap) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: Brand.card,
        shape: CircleBorder(side: BorderSide(color: Brand.border)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Tooltip(
            message: tip,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(icon, size: 16, color: Brand.inkSoft),
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(PhosphorIconsRegular.smiley, 'React', onReact),
          button(PhosphorIconsRegular.arrowBendUpLeft, 'Reply', onReply),
          button(PhosphorIconsRegular.dotsThree, 'More', onMore),
        ],
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? const Color(0xFFB42318) : Brand.ink;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(
        label,
        style: TextStyle(fontWeight: FontWeight.w600, color: color),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onTap: onTap,
    );
  }
}

// ─── Controller Message Composer ──────────────────────────────────────────────

class _ControllerMessageComposer extends ConsumerStatefulWidget {
  const _ControllerMessageComposer({
    required this.groupId,
    this.replyingTo,
    this.onClearReply,
  });

  final String groupId;
  final PublishedMessage? replyingTo;
  final VoidCallback? onClearReply;

  @override
  ConsumerState<_ControllerMessageComposer> createState() =>
      _ControllerMessageComposerState();
}

class _ControllerMessageComposerState
    extends ConsumerState<_ControllerMessageComposer> {
  final _text = TextEditingController();
  var _busy = false;
  void Function() _stopDrop = () {};
  PickedImage? _image;

  @override
  void initState() {
    super.initState();
    // Web: drop a photo on the page or paste it (Run 143).
    _stopDrop = watchDroppedImages((img) {
      if (!mounted) return;
      final bytes = Uint8List.fromList(img.bytes);
      if (bytes.length > maxChatImageBytes) return;
      setState(() => _image = (bytes: bytes, filename: img.filename));
    });
    bindDraft(ref, 'ctrl:${widget.groupId}', _text);
  }

  /// Voice typing (Run 134) for announcements too.
  Future<void> _voiceType() async {
    final words = await showVoiceTyping(context);
    if (words == null || words.isEmpty || !mounted) return;
    final next = appendSpoken(_text.text, words);
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  Future<void> _pickImage() async {
    try {
      final picked = await pickChatImageFrom(context);
      if (picked != null && mounted) setState(() => _image = picked);
    } on RepositoryException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  void dispose() {
    _stopDrop();
    _text.dispose();
    super.dispose();
  }

  Future<void> _sendControllerNote() async {
    final rawText = _text.text.trim();
    if (rawText.isEmpty) {
      if (_image != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.imageCaptionNeeded)),
        );
      }
      return;
    }

    setState(() => _busy = true);
    try {
      // Replies are sent as a link to the message (API.md 50), not pasted
      // into the text, so the AI only rewrites what the sender wrote.
      final fullText = rawText;
      final replyToId = widget.replyingTo?.id;

      final repo = ref.read(groupRepositoryProvider);
      final image = _image;
      final attachmentId = image == null
          ? null
          : await repo.uploadAttachment(
              widget.groupId,
              bytes: image.bytes,
              filename: image.filename,
            );
      await repo.sendControllerMessage(
        widget.groupId,
        text: fullText,
        attachmentId: attachmentId,
        replyToId: replyToId,
      );
      _text.clear();
      _image = null;
      widget.onClearReply?.call();
      ref.invalidate(groupMessagesProvider(widget.groupId));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Controller message published to group.'),
            backgroundColor: Brand.accent,
          ),
        );
      }
    } on RepositoryException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(AppStrings.errorGeneric)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          isMobile ? 10 : 16,
          6,
          isMobile ? 10 : 16,
          isMobile ? 8 : 12,
        ),
        child: Container(
          padding: EdgeInsets.all(isMobile ? 8 : 12),
          decoration: BoxDecoration(
            color: Brand.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Brand.border),
            boxShadow: const [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 16,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Quoted reply bar (if active)
              if (widget.replyingTo != null) ...[
                _QuotedReplyBar(
                  replyingTo: widget.replyingTo!,
                  onClear: widget.onClearReply,
                ),
                const SizedBox(height: 8),
              ],

              if (_image != null) ...[
                PendingImagePreview(
                  image: _image!,
                  anonymous: false,
                  onRemove: _busy ? null : () => setState(() => _image = null),
                ),
                const SizedBox(height: 8),
              ],
              MentionSuggestions(groupId: widget.groupId, controller: _text),
              // Chat Input Row (Message Pill + Black Send Button) - Identical to Contributor
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Brand.muted,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Brand.border),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 40,
                            ),
                            icon: const Icon(
                              PhosphorIconsRegular.smiley,
                              color: Color(0xFF8696A0),
                              size: 22,
                            ),
                            tooltip: AppStrings.emojiTooltip,
                            onPressed: () => showEmojiPicker(context, _text),
                          ),
                          Expanded(
                            child: EnterToSend(
                              controller: _text,
                              onSend: _busy ? null : _sendControllerNote,
                              child: TextField(
                                controller: _text,
                                minLines: 1,
                                maxLines: 5,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                // The keyboard's action key sends too.
                                textInputAction: TextInputAction.send,
                                onSubmitted: (_) =>
                                    (_busy ? null : _sendControllerNote)
                                        ?.call(),
                                decoration: const InputDecoration(
                                  hintText: 'Message',
                                  filled: false,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  disabledBorder: InputBorder.none,
                                  isDense: true,
                                  hintStyle: TextStyle(
                                    fontSize: 15,
                                    color: Color(0xFF8696A0),
                                  ),
                                  border: InputBorder.none,
                                  contentPadding: EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 40,
                            ),
                            key: const ValueKey('new-poll'),
                            icon: const Icon(
                              PhosphorIconsRegular.chartBar,
                              color: Color(0xFF8696A0),
                              size: 20,
                            ),
                            tooltip: AppStrings.newPoll,
                            onPressed: _busy
                                ? null
                                : () => showCreatePollDialog(
                                    context,
                                    widget.groupId,
                                  ),
                          ),
                          IconButton(
                            key: const ValueKey('controller-voice-button'),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 40,
                            ),
                            icon: const Icon(
                              PhosphorIconsRegular.microphone,
                              color: Color(0xFF8696A0),
                              size: 21,
                            ),
                            tooltip: AppStrings.voiceTyping,
                            onPressed: _busy ? null : _voiceType,
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 40,
                            ),
                            icon: const Icon(
                              Icons.attach_file_rounded,
                              color: Color(0xFF8696A0),
                              size: 20,
                            ),
                            tooltip: AppStrings.attachImage,
                            onPressed: _busy ? null : _pickImage,
                          ),
                          const SizedBox(width: 4),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Brand.accent,
                      foregroundColor: Brand.onAccent,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      elevation: 1,
                    ),
                    onPressed: _busy ? null : _sendControllerNote,
                    child: _busy
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Brand.onAccent,
                            ),
                          )
                        : const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Send',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(width: 5),
                              Icon(PhosphorIconsFill.paperPlaneRight, size: 16),
                            ],
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── WhatsApp Quoted Reply Bar ────────────────────────────────────────────────

class _QuotedReplyBar extends StatelessWidget {
  const _QuotedReplyBar({required this.replyingTo, this.onClear});

  final PublishedMessage replyingTo;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final sender = replyingTo.displaySender?.name ?? AppStrings.anonymousUser;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Brand.muted,
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: Brand.accent, width: 3.5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Replying to $sender',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Brand.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  replyingTo.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: Brand.inkSoft),
                ),
              ],
            ),
          ),
          if (onClear != null)
            IconButton(
              icon: const Icon(PhosphorIconsRegular.x, size: 16),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: onClear,
            ),
        ],
      ),
    );
  }
}

// ─── Message composer (Contributor) ───────────────────────────────────────────

class MessageComposer extends ConsumerStatefulWidget {
  const MessageComposer({
    required this.groupId,
    this.replyingTo,
    this.onClearReply,
    super.key,
  });

  final String groupId;
  final PublishedMessage? replyingTo;
  final VoidCallback? onClearReply;

  @override
  ConsumerState<MessageComposer> createState() => _MessageComposerState();
}

class _MessageComposerState extends ConsumerState<MessageComposer> {
  final _text = TextEditingController();
  var _anonymous = false;
  void Function() _stopDrop = () {};
  PickedImage? _image;
  var _busy = false;
  String? _error;
  ToneHint? _tone;

  @override
  void initState() {
    super.initState();
    // Web: drop a photo on the page or paste it (Run 143).
    _stopDrop = watchDroppedImages((img) {
      if (!mounted) return;
      final bytes = Uint8List.fromList(img.bytes);
      if (bytes.length > maxChatImageBytes) return;
      setState(() => _image = (bytes: bytes, filename: img.filename));
    });
    // On-device only: the draft is checked as it is typed, never sent.
    bindDraft(ref, 'msg:${widget.groupId}', _text);
    _text.addListener(() {
      final hint = checkTone(_text.text);
      if (hint?.kind != _tone?.kind) setState(() => _tone = hint);
    });
  }

  @override
  void dispose() {
    _stopDrop();
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final picked = await pickChatImageFrom(context);
      if (picked != null && mounted) setState(() => _image = picked);
    } on RepositoryException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Shows how the AI will word the draft; sends it from there if asked.
  Future<void> _preview() async {
    final rawText = _text.text.trim();
    if (rawText.isEmpty) return;
    final result = await showRewritePreview(
      context,
      groupId: widget.groupId,
      text: rawText,
      anonymous: _anonymous,
    );
    if (result?.choice == PreviewChoice.send && result?.previewId != null) {
      await _send(previewId: result!.previewId);
    }
  }

  /// Voice typing (Run 134): spoken words go into the message box, where
  /// they can be edited; sending stays the normal path.
  Future<void> _voiceType() async {
    final words = await showVoiceTyping(context);
    if (words == null || words.isEmpty || !mounted) return;
    final next = appendSpoken(_text.text, words);
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    setState(() => _error = null);
  }

  /// Writing coach (Premium, API.md 77): the draft in four tones.
  Future<void> _coach() async {
    final rawText = _text.text.trim();
    if (rawText.isEmpty) {
      setState(() => _error = AppStrings.coachEmpty);
      return;
    }
    if (!ref.read(isPremiumProvider)) {
      await showPremiumUpsell(
        context,
        feature: AppStrings.coachTitle,
        body: AppStrings.coachBody,
      );
      return;
    }
    if (_anonymous) {
      // A chosen tone could hint at who wrote an anonymous message.
      setState(() => _error = AppStrings.coachAnonymous);
      return;
    }
    final choice = await showWritingCoach(
      context,
      groupId: widget.groupId,
      text: rawText,
    );
    if (choice != null && mounted) await _send(previewId: choice.previewId);
  }

  /// Schedule send (Premium, API.md 79).
  Future<void> _schedule() async {
    final rawText = _text.text.trim();
    if (rawText.isEmpty) {
      setState(() => _error = AppStrings.coachEmpty);
      return;
    }
    if (!ref.read(isPremiumProvider)) {
      await showPremiumUpsell(
        context,
        feature: AppStrings.scheduleTitle,
        body: AppStrings.scheduleBody,
      );
      return;
    }
    final at = await pickLaterTime(
      context,
      title: AppStrings.scheduleTitle,
      body: AppStrings.scheduleBody,
    );
    if (at == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(memberPremiumRepositoryProvider)
          .schedule(
            widget.groupId,
            text: rawText,
            isAnonymous: _anonymous,
            sendAt: at,
          );
      _text.clear();
      _anonymous = false;
      ref.invalidate(scheduledProvider);
      if (mounted) {
        _toastAboveComposer(AppStrings.scheduleDone);
      }
    } on RepositoryException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A note that floats just above the composer, so it never covers Send
  /// (Run 155).
  void _toastAboveComposer(String text) {
    final composer = context.size?.height ?? 0;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        margin: EdgeInsets.fromLTRB(16, 0, 16, composer + 8),
      ),
    );
  }

  Future<void> _send({String? previewId}) async {
    final rawText = _text.text.trim();
    if (rawText.isEmpty) {
      if (_image != null) {
        setState(() => _error = AppStrings.imageCaptionNeeded);
      }
      return;
    }

    Haptics.light();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Replies are sent as a link to the message (API.md 50), not pasted
      // into the text, so the AI only rewrites what the sender wrote.
      final fullText = rawText;
      final replyToId = widget.replyingTo?.id;

      final repo = ref.read(groupRepositoryProvider);
      final image = _image;
      final attachmentId = image == null
          ? null
          : await repo.uploadAttachment(
              widget.groupId,
              bytes: image.bytes,
              filename: image.filename,
            );
      if (previewId != null) {
        await repo.sendPreview(
          widget.groupId,
          previewId,
          isAnonymous: _anonymous,
          attachmentId: attachmentId,
          replyToId: replyToId,
        );
      } else {
        await repo.sendMessage(
          widget.groupId,
          text: fullText,
          isAnonymous: _anonymous,
          attachmentId: attachmentId,
          replyToId: replyToId,
        );
      }
      _text.clear();
      _anonymous = false;
      _image = null;
      widget.onClearReply?.call();
      ref.invalidate(myMessagesProvider(widget.groupId));
      if (mounted) {
        _toastAboveComposer(AppStrings.statusPending);
      }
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
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;
    final isDesktop = screenWidth >= 900;

    // Flat, like the Stitch composer (Run 138): the white bar around it
    // is the frame, so no card inside a card. On wide screens it lines up
    // with the message column; on phones it keeps a small gutter.
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          isDesktop ? 0 : (isMobile ? 10 : 12),
          isMobile ? 8 : 10,
          isDesktop ? 0 : (isMobile ? 10 : 12),
          isMobile ? 6 : 10,
        ),
        child: Container(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // What happens to a message, with the preview beside it
              // (stacked when space or large text needs it).
              // One compact row of tools (Run 137): preview, the writing
              // coach and send later, with the "what happens" note at the
              // end when there is room.
              LayoutBuilder(
                builder: (context, box) {
                  final roomy =
                      box.maxWidth >= 640 &&
                      MediaQuery.textScalerOf(context).scale(1) <= 1.15;
                  final tools = [
                    _ComposerTool(
                      key: const ValueKey('preview-button'),
                      icon: PhosphorIconsRegular.magicWand,
                      label: roomy ? AppStrings.previewAction : 'Preview',
                      free: true,
                      onTap: _busy ? null : _preview,
                    ),
                    _ComposerTool(
                      key: const ValueKey('coach-button'),
                      icon: PhosphorIconsRegular.sparkle,
                      label: AppStrings.coachTitle,
                      onTap: _busy ? null : _coach,
                    ),
                    _ComposerTool(
                      key: const ValueKey('schedule-button'),
                      icon: PhosphorIconsRegular.clock,
                      label: 'Send later',
                      onTap: _busy ? null : _schedule,
                    ),
                  ];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        // One line on every device: it scrolls sideways
                        // on narrow phones instead of wrapping.
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final (i, t) in tools.indexed) ...[
                                  if (i > 0) const SizedBox(width: 6),
                                  t,
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (roomy) const SizedBox(width: 12),
                        if (roomy)
                          Text(
                            'Rewritten for tone, then reviewed',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Brand.inkFaint,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),

              // WhatsApp Quoted Reply Bar (if active)
              if (widget.replyingTo != null) ...[
                _QuotedReplyBar(
                  replyingTo: widget.replyingTo!,
                  onClear: widget.onClearReply,
                ),
                const SizedBox(height: 8),
              ],

              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),

              if (_image != null) ...[
                PendingImagePreview(
                  image: _image!,
                  anonymous: _anonymous,
                  onRemove: _busy ? null : () => setState(() => _image = null),
                ),
                const SizedBox(height: 8),
              ],
              if (_tone != null)
                Container(
                  key: const ValueKey('tone-hint'),
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  decoration: BoxDecoration(
                    color: Brand.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Brand.accentBorder),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.spa_outlined,
                          size: 16,
                          color: Brand.accentInk,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${_tone!.message} Preview AI wording can help.',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: Brand.accentInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              MentionSuggestions(groupId: widget.groupId, controller: _text),
              // Chat Input Row (Message Pill + Black Send Button)
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Brand.muted,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Brand.border),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 40,
                            ),
                            icon: const Icon(
                              PhosphorIconsRegular.smiley,
                              color: Color(0xFF8696A0),
                              size: 22,
                            ),
                            tooltip: AppStrings.emojiTooltip,
                            onPressed: () => showEmojiPicker(context, _text),
                          ),
                          Expanded(
                            child: EnterToSend(
                              controller: _text,
                              onSend: _busy ? null : () => _send(),
                              child: TextField(
                                controller: _text,
                                minLines: 1,
                                maxLines: 5,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                // The keyboard's action key sends too.
                                textInputAction: TextInputAction.send,
                                onSubmitted: (_) =>
                                    (_busy ? null : () => _send())?.call(),
                                decoration: const InputDecoration(
                                  hintText: 'Message',
                                  filled: false,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  disabledBorder: InputBorder.none,
                                  isDense: true,
                                  hintStyle: TextStyle(
                                    fontSize: 15,
                                    color: Color(0xFF8696A0),
                                  ),
                                  border: InputBorder.none,
                                  contentPadding: EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('voice-button'),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 40,
                            ),
                            icon: const Icon(
                              PhosphorIconsRegular.microphone,
                              color: Color(0xFF8696A0),
                              size: 21,
                            ),
                            tooltip: AppStrings.voiceTyping,
                            onPressed: _busy ? null : _voiceType,
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 40,
                            ),
                            icon: const Icon(
                              Icons.attach_file_rounded,
                              color: Color(0xFF8696A0),
                              size: 20,
                            ),
                            tooltip: AppStrings.attachImage,
                            onPressed: _busy ? null : _pickImage,
                          ),
                          const SizedBox(width: 4),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              // The Stitch order (Run 132): the disclosure, then the
              // "Anonymous message" checkbox immediately before Send.
              Padding(
                padding: EdgeInsets.fromLTRB(4, 6, 4, 0),
                child: Text(
                  AppStrings.anonymousDisclosure,
                  style: TextStyle(
                    fontSize: 12,
                    color: Brand.inkSoft,
                    height: 1.35,
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: _busy
                          ? null
                          : () => setState(() => _anonymous = !_anonymous),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(
                          children: [
                            Checkbox(
                              value: _anonymous,
                              onChanged: _busy
                                  ? null
                                  : (value) => setState(
                                      () => _anonymous = value ?? false,
                                    ),
                              activeColor: Brand.accent,
                              side: BorderSide(
                                color: Brand.inkFaint,
                                width: 1.5,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                            Flexible(
                              child: Text(
                                AppStrings.anonymousCheckbox,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Brand.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PressScale(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Brand.accent,
                        foregroundColor: Brand.onAccent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        minimumSize: const Size(96, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        elevation: 0,
                      ),
                      onPressed: _busy
                          ? null
                          : () {
                              tapFeedback();
                              _send();
                            },
                      child: AnimatedSwitcher(
                        duration: Motion.fast,
                        child: _busy
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Brand.onAccent,
                                ),
                              )
                            : const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    AppStrings.send,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  SizedBox(width: 5),
                                  Icon(
                                    PhosphorIconsFill.paperPlaneRight,
                                    size: 16,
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
    );
  }
}

// ─── Pending submission card ──────────────────────────────────────────────────

/// A pending submission with a way to take it back before review.
class _PendingWithWithdraw extends ConsumerStatefulWidget {
  const _PendingWithWithdraw({required this.item});

  final MyMessageStatus item;

  @override
  ConsumerState<_PendingWithWithdraw> createState() =>
      _PendingWithWithdrawState();
}

class _PendingWithWithdrawState extends ConsumerState<_PendingWithWithdraw> {
  var _busy = false;

  Future<void> _withdraw() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: const Text(AppStrings.withdrawConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(AppStrings.withdraw),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(groupRepositoryProvider).withdrawMessage(widget.item.id);
      ref.invalidate(myMessagesProvider(widget.item.groupId));
      messenger.showSnackBar(
        const SnackBar(content: Text(AppStrings.withdrawn)),
      );
    } on RepositoryException catch (e) {
      ref.invalidate(myMessagesProvider(widget.item.groupId));
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _PendingSubmission(item: widget.item),
        TextButton.icon(
          key: ValueKey('withdraw-${widget.item.id}'),
          onPressed: _busy ? null : _withdraw,
          style: TextButton.styleFrom(
            foregroundColor: Brand.inkSoft,
            visualDensity: VisualDensity.compact,
          ),
          icon: const Icon(Icons.undo, size: 15),
          label: const Text(
            AppStrings.withdraw,
            style: TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }
}

class _PendingSubmission extends StatelessWidget {
  const _PendingSubmission({required this.item});

  final MyMessageStatus item;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Brand.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 2,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 4,
              decoration: BoxDecoration(
                color: Brand.accent,
                borderRadius: BorderRadius.horizontal(
                  left: Radius.circular(12),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Your submission  \u2022  ${_clock(item.createdAt)}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Brand.ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Brand.muted,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: Brand.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _SpinningIcon(
                                icon: Icons.hourglass_top,
                                size: 11,
                              ),
                              SizedBox(width: 3),
                              Text(
                                'PENDING REVIEW',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.3,
                                  color: Brand.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Brand.canvas,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Brand.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                PhosphorIconsRegular.magicWand,
                                size: 13,
                                color: Brand.ink,
                              ),
                              SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  'Only you and the controller see this until it is approved.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Brand.inkSoft,
                                  ),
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
          ],
        ),
      ),
    );
  }
}

class _PingDot extends StatelessWidget {
  const _PingDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: Brand.accent, shape: BoxShape.circle),
    );
  }
}

class _SpinningIcon extends StatelessWidget {
  const _SpinningIcon({required this.icon, required this.size});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Icon(icon, size: size, color: Brand.ink);
  }
}

// ─── Session banner ───────────────────────────────────────────────────────────

class _SessionBanner extends StatelessWidget {
  const _SessionBanner({
    required this.agenda,
    required this.role,
    required this.memberCount,
    required this.onMembers,
    required this.onMine,
    required this.waitingSince,
  });

  final String agenda;
  final String role;
  final int? memberCount;
  final VoidCallback onMembers;
  final VoidCallback onMine;
  final DateTime? waitingSince;

  @override
  Widget build(BuildContext context) {
    // One slim row: the app bar already shows the group and its members.
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: Brand.card.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Brand.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 10,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          const _PingDot(),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              waitingSince == null
                  ? 'Waiting for controller review'
                  : 'Waiting for controller review · ${_clock(waitingSince!)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: Brand.ink,
              ),
            ),
          ),
          const SizedBox(width: 6),
          _BannerButton(
            tooltip: AppStrings.myMessages,
            icon: PhosphorIconsRegular.bookmarkSimple,
            label: 'Mine',
            onTap: onMine,
          ),
        ],
      ),
    );
  }
}

class _BannerButton extends StatelessWidget {
  const _BannerButton({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Brand.card,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Brand.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: Brand.ink),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Brand.ink,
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

// ─── Sender avatar ────────────────────────────────────────────────────────────

class _SenderMark extends StatelessWidget {
  const _SenderMark({required this.name, required this.anonymous});

  final String name;
  final bool anonymous;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: anonymous ? Brand.muted : Brand.accent,
        shape: BoxShape.circle,
        border: Border.all(color: anonymous ? Brand.border : Brand.accent),
      ),
      child: anonymous
          ? Icon(Icons.visibility_off_outlined, size: 14, color: Brand.ink)
          : Text(
              _initials(name),
              style: TextStyle(
                color: Brand.onAccent,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }
}

// ─── Shielded chip ───────────────────────────────────────────────────────────

class _ShieldedChip extends StatelessWidget {
  const _ShieldedChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: Brand.muted,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Brand.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(PhosphorIconsRegular.lockSimple, size: 10, color: Brand.ink),
          SizedBox(width: 2),
          Text(
            'Shielded',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: Brand.inkSoft,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Mark group opened ────────────────────────────────────────────────────────

class _MarkGroupOpened extends ConsumerStatefulWidget {
  const _MarkGroupOpened({required this.groupId});

  final String groupId;

  @override
  ConsumerState<_MarkGroupOpened> createState() => _MarkGroupOpenedState();
}

class _MarkGroupOpenedState extends ConsumerState<_MarkGroupOpened> {
  DateTime? _marked;

  @override
  Widget build(BuildContext context) {
    final messages = ref.watch(groupMessagesProvider(widget.groupId)).value;
    if (messages != null) {
      final openedAt = messages.isEmpty
          ? DateTime.now().toUtc()
          : messages
                .map((message) => message.publishedAt)
                .reduce((latest, time) => latest.isAfter(time) ? latest : time);
      final marked = _marked;
      if (marked == null || openedAt.isAfter(marked)) {
        _marked = openedAt;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ref
              .read(groupReadProvider.notifier)
              .markOpened(widget.groupId, at: openedAt);
        });
      }
    }
    return const SizedBox.shrink();
  }
}

// ─── Helpers ──────────────────────────────────────────────────────────────────

String _initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) {
    final word = parts.first;
    return word.length == 1
        ? word.toUpperCase()
        : word.substring(0, 2).toUpperCase();
  }
  return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
}

String _clock(DateTime value) {
  final local = value.toLocal();
  final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final suffix = local.hour >= 12 ? 'PM' : 'AM';
  return '$hour12:$minute $suffix';
}

// The analyzer does not know Unicode property names such as
// Extended_Pictographic; test/chat_polish_test.dart checks this pattern.
final _emojiChar = RegExp(
  // ignore: valid_regexps
  r'^(?:[\u{1F1E6}-\u{1F1FF}]{2}|[#*0-9]\uFE0F?\u20E3|\p{Extended_Pictographic}(?:\p{Emoji_Modifier}|\uFE0F)?(?:\u200D\p{Extended_Pictographic}(?:\p{Emoji_Modifier}|\uFE0F)?)*)$',
  unicode: true,
);

/// True for a message of 1 to 3 emoji and nothing else.
bool isEmojiOnly(String text) {
  final chars = text.replaceAll(RegExp(r'\s'), '').characters;
  if (chars.isEmpty || chars.length > 3) return false;
  return chars.every(_emojiChar.hasMatch);
}

bool sameDay(DateTime a, DateTime b) {
  final x = a.toLocal();
  final y = b.toLocal();
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

/// "Today", "Yesterday", a weekday this week, or a date.
String dayLabel(DateTime date, {DateTime? now}) {
  final d = date.toLocal();
  final today = (now ?? DateTime.now()).toLocal();
  final start = DateTime(today.year, today.month, today.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = start.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  const weekdays = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
    'Sunday',
  ];
  if (diff > 1 && diff < 7) return weekdays[d.weekday - 1];
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', //
    'Nov', 'Dec',
  ];
  final year = d.year == today.year ? '' : ' ${d.year}';
  return '${d.day} ${months[d.month - 1]}$year';
}

/// The day label between messages from different days.
class DateDivider extends StatelessWidget {
  const DateDivider({required this.date, super.key});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: Brand.muted,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Brand.border),
          ),
          child: Text(
            dayLabel(date),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Brand.inkSoft,
            ),
          ),
        ),
      ),
    );
  }
}

/// "New messages": where you left off.
class _NewMessagesDivider extends StatelessWidget {
  const _NewMessagesDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: ValueKey('new-messages-divider'),
      padding: EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(child: Divider(color: Brand.ink, thickness: 0.8)),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'New messages',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Brand.ink,
              ),
            ),
          ),
          Expanded(child: Divider(color: Brand.ink, thickness: 0.8)),
        ],
      ),
    );
  }
}

/// Swipe a message to the right to reply, like WhatsApp and Telegram. The
/// bubble follows the finger a little, and a reply icon appears.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({required this.child, required this.onReply, super.key});

  final Widget child;
  final VoidCallback onReply;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply> {
  static const _trigger = 56.0;
  static const _max = 80.0;
  double _dx = 0;
  var _fired = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (d) {
        setState(() => _dx = (_dx + d.delta.dx).clamp(0, _max));
        if (!_fired && _dx >= _trigger) {
          _fired = true;
          HapticFeedback.lightImpact();
        }
      },
      onHorizontalDragEnd: (_) {
        if (_fired) widget.onReply();
        setState(() {
          _dx = 0;
          _fired = false;
        });
      },
      onHorizontalDragCancel: () => setState(() {
        _dx = 0;
        _fired = false;
      }),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_dx > 8)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Opacity(
                opacity: (_dx / _trigger).clamp(0, 1).toDouble(),
                child: Icon(
                  PhosphorIconsRegular.arrowBendUpLeft,
                  size: 20,
                  color: Brand.inkSoft,
                ),
              ),
            ),
          AnimatedContainer(
            duration: Duration(milliseconds: _dx == 0 ? 180 : 0),
            transform: Matrix4.translationValues(_dx, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// Whether [next] continues a run of messages from the same named sender
/// (same day, within 5 minutes). Anonymous messages never form a run:
/// grouping them would show that two came from the same person.
bool continuesRun(PublishedMessage previous, PublishedMessage next) {
  final a = previous.displaySender?.id;
  final b = next.displaySender?.id;
  if (a == null || b == null || a != b) return false;
  if (!sameDay(previous.publishedAt, next.publishedAt)) return false;
  return next.publishedAt.difference(previous.publishedAt).abs() <
      const Duration(minutes: 5);
}

/// A small pill button under the composer note (writing coach, send later).
/// Premium tools show a gold crown to members without Premium.
class _ComposerTool extends ConsumerWidget {
  const _ComposerTool({
    required this.icon,
    required this.label,
    required this.onTap,
    this.free = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// Free tools never show the Premium crown.
  final bool free;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final premium = free || ref.watch(isPremiumProvider);
    return Material(
      color: Brand.soft,
      shape: StadiumBorder(side: BorderSide(color: Brand.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 34),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: Brand.ink),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Brand.ink,
                  ),
                ),
                if (!premium) ...[
                  const SizedBox(width: 6),
                  const Icon(
                    PhosphorIconsFill.crown,
                    size: 12,
                    color: Color(0xFFC9A227),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
