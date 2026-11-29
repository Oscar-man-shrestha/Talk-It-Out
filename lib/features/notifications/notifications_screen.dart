import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/core/models/enums.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/screen_async.dart';
import 'package:talk_it_out/core/utils/relative_time.dart';
import 'package:talk_it_out/core/widgets/async_body.dart';
import 'package:talk_it_out/features/notifications/data/app_notification.dart';
import 'package:talk_it_out/features/notifications/notification_providers.dart';
import 'package:talk_it_out/features/notifications/notification_text.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/empty_state.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/large_title_header.dart';

// Stitch Monochrome Precision tokens
Color get _kPrimary => Brand.accent;
Color get _kSurface => Brand.card;
Color get _kBorderSubtle => Brand.border;
Color get _kTextPrimary => Brand.ink;
Color get _kTextSecondary => Brand.inkSoft;
Color get _kTextTertiary => Brand.inkFaint;

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  String _filter = 'all'; // 'all', 'submissions', 'moderation', 'community'

  /// Submissions are outcomes of your own messages; moderation is review work
  /// waiting for you as a controller.
  bool _inFilter(AppNotification item, String filter) {
    switch (filter) {
      case 'submissions':
        return item.type == NotificationType.messageRejected ||
            item.type == NotificationType.messagePublished;
      case 'moderation':
        return item.type == NotificationType.messagePendingReview;
      case 'community':
        return item.type == NotificationType.groupInvitation ||
            item.type == NotificationType.questionAnswered ||
            item.type == NotificationType.answerBest ||
            item.type == NotificationType.mentioned ||
            item.type == NotificationType.memberJoined ||
            item.type == NotificationType.questionLiked;
      default:
        return true;
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errorText(error) ?? AppStrings.errorGeneric)),
      );
    }
  }

  /// Opens a bundle's target and marks every notification in it read.
  void _openBundle(NotificationBundle bundle) {
    for (final other in bundle.items.skip(1)) {
      if (other.isUnread) {
        _guard(
          () => ref.read(notificationsProvider.notifier).markRead(other.id),
        );
      }
    }
    _open(bundle.lead);
  }

  void _open(AppNotification item) {
    _guard(() => ref.read(notificationsProvider.notifier).markRead(item.id));
    switch (item.type) {
      case NotificationType.messagePendingReview:
        // The router sends anyone who is not this group's controller back.
        if (item.group case final g?) context.go('/groups/${g.id}/review');
      case NotificationType.messageRejected:
        if (item.group case final g?) context.go('/groups/${g.id}/mine');
      case NotificationType.mentioned:
        if (item.group case final g?) context.go('/groups/${g.id}');
      case NotificationType.groupInvitation:
        // Answered on the Groups screen, where the invitation is shown.
        context.go('/groups');
      case NotificationType.questionAnswered:
      case NotificationType.answerBest:
      case NotificationType.questionLiked:
        if (item.post case final p?) context.push('/feed/${p.id}');
      case NotificationType.messagePublished:
        if (item.group case final g?) context.go('/groups/${g.id}');
      case NotificationType.memberJoined:
        if (item.group case final g?) context.push('/groups/${g.id}/members');
      case NotificationType.reminder:
        if (item.group case final g?) context.go('/groups/${g.id}');
      case NotificationType.scheduledSent:
        if (item.group case final g?) context.go('/groups/${g.id}/mine');
      case NotificationType.unknown:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final notifications = ref.watch(notificationsProvider);
    final items = notifications.value ?? const <AppNotification>[];
    final unread = items.where((item) => item.isUnread).length;
    final visible = items.where((item) => _inFilter(item, _filter)).toList();
    int count(String filter) =>
        items.where((item) => _inFilter(item, filter)).length;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktop = screenWidth >= 900;
    final isMobile = screenWidth < 600;
    final hPad = isDesktop ? (screenWidth - 860) / 2 : (isMobile ? 12.0 : 20.0);

    return Scaffold(
      backgroundColor: Brand.canvas,
      appBar: LargeTitleHeader(
        title: 'Alerts',
        subtitle: '$unread new',
        actions: [
          TextButton.icon(
            onPressed: unread == 0
                ? null
                : () => _guard(
                    ref.read(notificationsProvider.notifier).markAllRead,
                  ),
            style: TextButton.styleFrom(
              foregroundColor: Brand.ink,
              disabledForegroundColor: HeroInk.inkSoft,
              backgroundColor: HeroInk.fill,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(0, HeaderIconButton.size),
              shape: StadiumBorder(side: BorderSide(color: HeroInk.line)),
            ),
            icon: const Icon(PhosphorIconsRegular.checks, size: 15),
            label: const Text(
              'Mark all read',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      body: AsyncBody(
        status: asyncStatus(notifications, isEmpty: false),
        errorMessage: errorText(notifications.error),
        onRetry: () {
          ref.invalidate(notificationsProvider);
          ref.invalidate(unreadCountProvider);
        },
        empty: const SizedBox.shrink(),
        child: ListView(
          padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 40),
          children: [
            // Filter Chips Navigation
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _AlertChip(
                    label: 'All (${count('all')})',
                    active: _filter == 'all',
                    onTap: () => setState(() => _filter = 'all'),
                  ),
                  const SizedBox(width: 8),
                  _AlertChip(
                    label: 'Submissions (${count('submissions')})',
                    active: _filter == 'submissions',
                    onTap: () => setState(() => _filter = 'submissions'),
                  ),
                  const SizedBox(width: 8),
                  _AlertChip(
                    label: 'Moderation (${count('moderation')})',
                    active: _filter == 'moderation',
                    onTap: () => setState(() => _filter = 'moderation'),
                  ),
                  const SizedBox(width: 8),
                  _AlertChip(
                    label: 'Community (${count('community')})',
                    active: _filter == 'community',
                    onTap: () => setState(() => _filter = 'community'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            if (visible.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: EmptyState(
                  key: ValueKey('notifications-empty'),
                  inList: true,
                  icon: Icons.notifications_none,
                  title: "You're all caught up",
                  body: AppStrings.notificationsEmpty,
                  points: [
                    (
                      PhosphorIconsRegular.listChecks,
                      'When a message you sent is published or not published',
                    ),
                    (
                      PhosphorIconsRegular.chatsCircle,
                      'When someone answers your question',
                    ),
                    (
                      PhosphorIconsRegular.userPlus,
                      'When you are added to a group',
                    ),
                  ],
                ),
              ),
            for (final (i, bundle) in bundleNotifications(visible).indexed) ...[
              Reveal(
                index: i,
                child: PressScale(
                  child: _NotificationCard(
                    item: bundle.lead,
                    text: bundleText(bundle),
                    unread: bundle.isUnread,
                    count: bundle.count,
                    onOpen: () => _openBundle(bundle),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 4),

            // Bottom caught-up state
            Center(
              child: Column(
                children: [
                  Icon(
                    PhosphorIconsRegular.checkCircle,
                    size: 20,
                    color: _kTextTertiary,
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Caught up on recent group activity',
                    style: TextStyle(fontSize: 11.5, color: _kTextTertiary),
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

class _AlertChip extends StatelessWidget {
  const _AlertChip({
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
      color: active ? _kPrimary : Brand.soft,
      borderRadius: BorderRadius.circular(999),
      elevation: 0,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: active ? _kPrimary : _kBorderSubtle),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: active ? Brand.onAccent : _kTextPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// One notification, drawn in the same Stitch card style as before.
///
/// It says only what happened and in which group: never message text, a
/// rewrite, or a rejection reason.
class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.item,
    required this.onOpen,
    this.text,
    this.unread,
    this.count = 1,
  });

  final AppNotification item;
  final VoidCallback onOpen;

  /// Bundles (Run 156): the combined text, unread state and size.
  final String? text;
  final bool? unread;
  final int count;

  @override
  Widget build(BuildContext context) {
    final (icon, label, action) = switch (item.type) {
      NotificationType.messagePendingReview => (
        Icons.rate_review_outlined,
        'Review requested',
        AppStrings.openReview,
      ),
      NotificationType.messageRejected => (
        Icons.cancel_outlined,
        'Not approved',
        AppStrings.openMyMessages,
      ),
      NotificationType.groupInvitation => (
        PhosphorIconsRegular.userPlus,
        'Group invitation',
        'Accept or decline',
      ),
      NotificationType.mentioned => (
        PhosphorIconsRegular.at,
        'Mentioned',
        'Open the chat',
      ),
      NotificationType.questionAnswered => (
        PhosphorIconsRegular.chatsCircle,
        'New answer',
        'Read the answer',
      ),
      NotificationType.answerBest => (
        PhosphorIconsRegular.crown,
        'Best answer',
        'See your answer',
      ),
      NotificationType.messagePublished => (
        PhosphorIconsRegular.checkCircle,
        'Published',
        'Open the chat',
      ),
      NotificationType.memberJoined => (
        PhosphorIconsRegular.userPlus,
        'New member',
        'See members',
      ),
      NotificationType.questionLiked => (
        Icons.favorite_border,
        'New likes',
        'See your question',
      ),
      NotificationType.reminder => (
        PhosphorIconsRegular.bell,
        'Reminder',
        'Open the chat',
      ),
      NotificationType.scheduledSent => (
        PhosphorIconsRegular.paperPlaneRight,
        'Scheduled message sent',
        AppStrings.openMyMessages,
      ),
      NotificationType.unknown => (
        Icons.notifications_none,
        'Notification',
        null,
      ),
    };
    final unread = this.unread ?? item.isUnread;
    // Tinted disc per kind, as in the Stitch alerts export (Run 132).
    final (discBg, discFg) = switch (item.type) {
      NotificationType.messagePublished => (
        const Color(0xFFDCFCE7),
        const Color(0xFF14532D),
      ),
      NotificationType.messageRejected => (
        Brand.dangerSoft,
        const Color(0xFF7F1D1D),
      ),
      NotificationType.messagePendingReview => (
        Brand.goldSoft,
        const Color(0xFF78350F),
      ),
      NotificationType.answerBest => (Brand.goldSoft, Brand.goldInk),
      _ => (_kPrimary, Brand.card),
    };

    return Material(
      color: unread ? Brand.soft : _kSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: _kBorderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: action == null ? null : onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: discBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 19, color: discFg),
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
                            label,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.4,
                              color: _kTextTertiary,
                            ),
                          ),
                        ),
                        if (count > 1) ...[
                          const SizedBox(width: 6),
                          Container(
                            key: const ValueKey('notification-count'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: Brand.accent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '$count',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Brand.onAccent,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      text ?? notificationText(item),
                      style: TextStyle(
                        fontSize: 15,
                        height: 22 / 15,
                        color: _kTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          relativeTime(item.createdAt),
                          style: TextStyle(
                            fontSize: 13,
                            color: _kTextSecondary,
                          ),
                        ),
                        if (action != null) ...[
                          const SizedBox(width: 12),
                          // All the free space (a Spacer would take half).
                          Expanded(
                            child: Text(
                              action,
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: _kTextPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            PhosphorIconsRegular.caretRight,
                            size: 13,
                            color: _kTextPrimary,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (unread) ...[
                const SizedBox(width: 8),
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: _kPrimary,
                    shape: BoxShape.circle,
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
