import 'package:talk_it_out/core/models/enums.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/features/notifications/data/app_notification.dart';

String _short(String? title) {
  final t = (title ?? '').trim();
  if (t.isEmpty) return 'your question';
  return t.length > 70 ? '${t.substring(0, 67)}...' : t;
}

String notificationText(AppNotification item) {
  switch (item.type) {
    case NotificationType.messageRejected:
      return AppStrings.messageRejected(item.group?.agenda ?? 'a group');
    case NotificationType.messagePendingReview:
      return AppStrings.messagePendingReview(item.group?.agenda ?? 'a group');
    case NotificationType.groupInvitation:
      return AppStrings.groupInvitation(item.group?.agenda ?? 'a group');
    case NotificationType.mentioned:
      return AppStrings.mentioned(item.group?.agenda ?? 'a group');
    case NotificationType.questionAnswered:
      return AppStrings.questionAnswered(_short(item.post?.title));
    case NotificationType.answerBest:
      return AppStrings.answerBest(_short(item.post?.title));
    case NotificationType.messagePublished:
      return AppStrings.messagePublished(item.group?.agenda ?? 'a group');
    case NotificationType.memberJoined:
      return AppStrings.memberJoined(item.group?.agenda ?? 'your group');
    case NotificationType.questionLiked:
      return AppStrings.questionLiked(_short(item.post?.title));
    case NotificationType.reminder:
      return '${AppStrings.reminderNotification} in ${item.group?.agenda ?? 'your group'}.';
    case NotificationType.scheduledSent:
      return '${AppStrings.scheduledSentNotification} in ${item.group?.agenda ?? 'your group'}.';
    case NotificationType.unknown:
      return AppStrings.notificationGeneric;
  }
}

/// Notifications about the same thing, shown as one row (Run 156), like
/// "3 new answers on ..." instead of three rows. Bundles never name the
/// people involved: notifications carry no names by design.
class NotificationBundle {
  NotificationBundle(this.items);

  /// Newest first.
  final List<AppNotification> items;

  AppNotification get lead => items.first;
  int get count => items.length;
  bool get isUnread => items.any((item) => item.isUnread);
}

const _bundled = {
  NotificationType.questionAnswered,
  NotificationType.questionLiked,
  NotificationType.messagePublished,
  NotificationType.memberJoined,
  NotificationType.messagePendingReview,
  NotificationType.mentioned,
};

/// Groups [items] (newest first) by type and target within a day.
List<NotificationBundle> bundleNotifications(List<AppNotification> items) {
  final out = <NotificationBundle>[];
  final open = <String, NotificationBundle>{};
  for (final item in items) {
    final target = item.post?.id ?? item.group?.id;
    if (!_bundled.contains(item.type) || target == null) {
      out.add(NotificationBundle([item]));
      continue;
    }
    final key = '${item.type.name}:$target';
    final bundle = open[key];
    if (bundle != null &&
        bundle.lead.createdAt.difference(item.createdAt).abs() <
            const Duration(hours: 24)) {
      bundle.items.add(item);
    } else {
      final fresh = NotificationBundle([item]);
      open[key] = fresh;
      out.add(fresh);
    }
  }
  return out;
}

/// The row text for a bundle.
String bundleText(NotificationBundle bundle) {
  final item = bundle.lead;
  final n = bundle.count;
  if (n == 1) return notificationText(item);
  final agenda = item.group?.agenda ?? 'your group';
  switch (item.type) {
    case NotificationType.questionAnswered:
      return '$n new answers on "${_short(item.post?.title)}".';
    case NotificationType.questionLiked:
      return 'Your question "${_short(item.post?.title)}" got $n likes.';
    case NotificationType.messagePublished:
      return '$n of your messages in $agenda were published.';
    case NotificationType.memberJoined:
      return '$n new members joined $agenda.';
    case NotificationType.messagePendingReview:
      return '$n messages are waiting for your review in $agenda.';
    case NotificationType.mentioned:
      return 'You were mentioned $n times in $agenda.';
    default:
      return notificationText(item);
  }
}
