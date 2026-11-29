import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/app/side_nav.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/features/groups/group_providers.dart';
import 'package:talk_it_out/features/notifications/notification_providers.dart';

/// Pages opened on top of the tabs (a question, a profile, settings, Find
/// people...) keep the app's sidebar on wide screens (Run 160), like X and
/// LinkedIn, so a laptop never shows a lone column between empty sides.
/// The tab a page belongs to stays highlighted. Phones are unchanged.
class WidePageFrame extends ConsumerWidget {
  const WidePageFrame({required this.location, required this.child, super.key});

  final String location;
  final Widget child;

  static const _tabs = ['/groups', '/feed', '/notifications', '/profile'];

  /// The sidebar section a page belongs to.
  static int sectionFor(String path) {
    if (path.startsWith('/groups') || path.startsWith('/join')) return 0;
    if (path.startsWith('/notifications')) return 2;
    const profile = [
      '/profile',
      '/settings',
      '/premium',
      '/blocked',
      '/labs',
      '/stickers',
      '/digest',
      '/voice',
      '/later',
      '/starred',
      '/chat-theme',
    ];
    if (profile.any(path.startsWith)) return 3;
    return 1; // The feed, questions, Find people and profiles.
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < SideNav.breakpoint || SidebarScope.visible(context)) {
      return child;
    }
    final unread = ref.watch(unreadCountProvider).value ?? 0;
    final groupUnread = ref.watch(groupsUnreadTotalProvider);
    // Material: the sidebar's buttons and menus need one above them.
    return Material(
      color: Brand.canvas,
      child: Row(
        children: [
          SideNav(
            index: sectionFor(location),
            location: location,
            groupUnread: groupUnread,
            alertsUnread: unread,
            onSelect: (index) {
              tapFeedback();
              context.go(_tabs[index]);
            },
          ),
          // The page sizes itself from the space beside the sidebar.
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(size: Size(box.maxWidth, box.maxHeight)),
                child: SidebarScope(child: child),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
