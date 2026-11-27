import 'package:flutter_test/flutter_test.dart';
import 'package:talk_it_out/core/models/enums.dart';
import 'package:talk_it_out/features/notifications/data/app_notification.dart';
import 'package:talk_it_out/features/notifications/notification_text.dart';

/// Grouped notifications (Run 156): one row per thing, never a name.
AppNotification _n(
  String id,
  NotificationType type, {
  String? post,
  String? group,
  int hoursAgo = 0,
  bool read = false,
}) => AppNotification(
  id: id,
  type: type,
  refId: id,
  post: post == null
      ? null
      : NotificationPost(id: post, title: 'How to prepare?'),
  group: group == null
      ? null
      : NotificationGroup(id: group, agenda: 'Sprint retro'),
  createdAt: DateTime.utc(2026, 11, 29, 12).subtract(Duration(hours: hoursAgo)),
  readAt: read ? DateTime.utc(2026, 11, 29) : null,
);

void main() {
  test('same type and target within a day become one row', () {
    final bundles = bundleNotifications([
      _n('1', NotificationType.questionAnswered, post: 'p1'),
      _n('2', NotificationType.questionLiked, post: 'p1', hoursAgo: 1),
      _n(
        '3',
        NotificationType.questionAnswered,
        post: 'p1',
        hoursAgo: 2,
        read: true,
      ),
      _n('4', NotificationType.questionAnswered, post: 'p2', hoursAgo: 3),
      _n('5', NotificationType.questionAnswered, post: 'p1', hoursAgo: 30),
      _n('6', NotificationType.messagePublished, group: 'g1', hoursAgo: 4),
      _n('7', NotificationType.messagePublished, group: 'g1', hoursAgo: 5),
    ]);
    expect(bundles.map((b) => b.count).toList(), [2, 1, 1, 1, 2]);
    expect(bundleText(bundles[0]), '2 new answers on "How to prepare?".');
    expect(bundles[0].isUnread, isTrue);
    expect(
      bundleText(bundles[4]),
      '2 of your messages in Sprint retro were published.',
    );
    expect(bundleText(bundles[1]), contains('How to prepare?'));
  });

  test('rejections and invitations are never bundled', () {
    final bundles = bundleNotifications([
      _n('1', NotificationType.messageRejected, group: 'g1'),
      _n('2', NotificationType.messageRejected, group: 'g1'),
      _n('3', NotificationType.groupInvitation, group: 'g2'),
      _n('4', NotificationType.groupInvitation, group: 'g2'),
    ]);
    expect(bundles.length, 4);
  });
}
