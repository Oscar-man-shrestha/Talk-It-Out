import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/appearance.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/motion.dart';
import 'package:talk_it_out/features/premium/member_premium_screens.dart';
import 'package:talk_it_out/features/auth/session_controller.dart';
import 'package:talk_it_out/features/profile/profile_state.dart';
import 'package:talk_it_out/features/premium/premium_providers.dart';

/// The desktop sidebar (Run 119; made premium in Run 136): brand, the four
/// sections with a sliding black selection pill and live counts, the
/// primary action, a Premium card with a moving gold sheen, the Premium
/// tools, and who is signed in. Endless motion only where
/// [Motion.ambientAllowed] (never in widget tests or with reduced motion).
class SideNav extends ConsumerWidget {
  const SideNav({
    required this.index,
    required this.onSelect,
    required this.groupUnread,
    required this.alertsUnread,
    super.key,
  });

  /// Wider than this, the app shows the sidebar instead of the tab bar.
  static const breakpoint = 1000.0;

  static const _itemHeight = 46.0;
  static const _itemGap = 6.0;

  final int index;
  final ValueChanged<int> onSelect;
  final int groupUnread;
  final int alertsUnread;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).value;
    final profile = ref.watch(userProfileProvider);
    final premium = ref.watch(isPremiumProvider);
    final items = [
      (
        PhosphorIconsRegular.chatsCircle,
        PhosphorIconsFill.chatsCircle,
        AppStrings.navGroups,
        groupUnread,
      ),
      (
        PhosphorIconsRegular.compass,
        PhosphorIconsFill.compass,
        AppStrings.navFeed,
        0,
      ),
      (
        PhosphorIconsRegular.bell,
        PhosphorIconsFill.bell,
        'Alerts',
        alertsUnread,
      ),
      (
        PhosphorIconsRegular.userCircle,
        PhosphorIconsFill.userCircle,
        AppStrings.navProfile,
        0,
      ),
    ];
    return Container(
      width: 280,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Brand.card, Brand.soft],
        ),
        border: Border(right: BorderSide(color: Brand.border)),
      ),
      child: SafeArea(
        right: false,
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Brand(premium: premium),
                      const _Divider(),
                      const _SectionLabel('Workspace'),
                      // The selection pill slides between sections.
                      SizedBox(
                        height:
                            items.length * (_itemHeight + _itemGap) - _itemGap,
                        child: Stack(
                          children: [
                            AnimatedPositioned(
                              duration: const Duration(milliseconds: 320),
                              curve: Curves.easeOutCubic,
                              left: 0,
                              right: 0,
                              top:
                                  index.clamp(0, items.length - 1) *
                                  (_itemHeight + _itemGap),
                              height: _itemHeight,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Brand.accent,
                                  borderRadius: BorderRadius.circular(13),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x33000000),
                                      blurRadius: 14,
                                      offset: Offset(0, 6),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Column(
                              children: [
                                for (final (i, item) in items.indexed) ...[
                                  if (i > 0) const SizedBox(height: _itemGap),
                                  _NavItem(
                                    key: ValueKey('side-nav-$i'),
                                    icon: index == i ? item.$2 : item.$1,
                                    label: item.$3,
                                    count: item.$4,
                                    selected: index == i,
                                    height: _itemHeight,
                                    onTap: () => onSelect(i),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      _NewGroupButton(onTap: () => context.push('/groups/new')),
                      const SizedBox(height: 8),
                      _NewGroupButton(
                        label: 'Find people',
                        icon: PhosphorIconsRegular.usersThree,
                        keyName: 'sidebar-find-people',
                        onTap: () => context.push('/find'),
                      ),
                      const _Divider(),
                      // Free: one card that sells Premium. Premium: one
                      // calm gold panel that holds the Premium tools, so
                      // the sidebar is three quiet blocks, not six.
                      if (premium)
                        const _PremiumPanel()
                      else
                        const _PremiumCard(premium: false),
                      const Spacer(),
                      const _Divider(),
                      _Account(
                        name: user?.name ?? '',
                        email: user?.email ?? '',
                        avatarUrl: profile.avatarUrl,
                        premium: premium,
                        onTap: () => onSelect(3),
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

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
        color: Brand.inkFaint,
      ),
    ),
  );
}

/// The logo with a soft glow that breathes, the name, and a Pro chip.
class _Brand extends StatefulWidget {
  const _Brand({required this.premium});
  final bool premium;

  @override
  State<_Brand> createState() => _BrandState();
}

class _BrandState extends State<_Brand> with SingleTickerProviderStateMixin {
  late final AnimationController _glow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.ambientAllowed(context)) {
      if (!_glow.isAnimating) _glow.repeat(reverse: true);
    } else {
      _glow.stop();
    }
  }

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _glow,
            builder: (context, child) => Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Brand.sageLight, Brand.accent],
                ),
                boxShadow: [
                  BoxShadow(
                    color: (widget.premium ? _gold : Brand.ink).withValues(
                      alpha: 0.18 + 0.22 * _glow.value,
                    ),
                    blurRadius: 10 + 8 * _glow.value,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: child,
            ),
            child: Icon(
              PhosphorIconsFill.chatsTeardrop,
              size: 19,
              color: Brand.onAccent,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.appName,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    color: Brand.ink,
                  ),
                ),
                Text(
                  'Say it kindly',
                  style: TextStyle(fontSize: 11.5, color: Brand.inkFaint),
                ),
              ],
            ),
          ),
          if (widget.premium)
            Container(
              key: const ValueKey('sidebar-pro'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFE9C25A), _gold],
                ),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text(
                'PRO',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: Color(0xFF3B2B00),
                ),
              ),
            ),
          const SizedBox(width: 6),
          const ThemeToggleButton(size: 32),
        ],
      ),
    );
  }
}

const _gold = Color(0xFFC9A227);

/// Premium: a black card with a gold sheen that sweeps across it, or a
/// calm "Premium is on" card once you have it.
class _PremiumCard extends StatefulWidget {
  const _PremiumCard({required this.premium});
  final bool premium;

  @override
  State<_PremiumCard> createState() => _PremiumCardState();
}

class _PremiumCardState extends State<_PremiumCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sheen = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );
  var _hover = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.ambientAllowed(context) && !widget.premium) {
      if (!_sheen.isAnimating) _sheen.repeat();
    } else {
      _sheen.stop();
    }
  }

  @override
  void didUpdateWidget(_PremiumCard old) {
    super.didUpdateWidget(old);
    if (old.premium != widget.premium) didChangeDependencies();
  }

  @override
  void dispose() {
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.premium) {
      return Material(
        key: const ValueKey('sidebar-premium'),
        color: Brand.goldSoft,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: _gold),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/premium'),
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                Icon(PhosphorIconsFill.crown, size: 18, color: _gold),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Premium is on',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Brand.goldInk,
                    ),
                  ),
                ),
                Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 14,
                  color: Brand.goldInk,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedScale(
        scale: _hover ? 1.02 : 1,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: Material(
          key: const ValueKey('sidebar-premium'),
          // Always a black card with a gold sheen, in both themes.
          color: const Color(0xFF111111),
          elevation: _hover ? 10 : 4,
          shadowColor: const Color(0x55000000),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => context.push('/premium'),
            child: Stack(
              children: [
                // Gold glow in the corner.
                Positioned(
                  right: -30,
                  top: -40,
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          _gold.withValues(alpha: 0.45),
                          _gold.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
                // The sweeping sheen.
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _sheen,
                      builder: (context, _) {
                        final t = _sheen.value * 2.4 - 0.7;
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment(-1 + t * 2, -1),
                              end: Alignment(-0.4 + t * 2, 1),
                              colors: const [
                                Color(0x00FFFFFF),
                                Color(0x1FFFE7A8),
                                Color(0x00FFFFFF),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _gold.withValues(alpha: 0.18),
                              border: Border.all(
                                color: _gold.withValues(alpha: 0.6),
                              ),
                            ),
                            child: const Icon(
                              PhosphorIconsFill.crown,
                              size: 15,
                              color: Color(0xFFE9C25A),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              AppStrings.sidebarGetPremium,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Writing coach, daily digest, send later and reminders.',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: Color(0xB3FFFFFF),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          gradient: const LinearGradient(
                            colors: [Color(0xFFE9C25A), _gold],
                          ),
                        ),
                        child: const Text(
                          'Try free for 30 days',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF3B2B00),
                          ),
                        ),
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

class _Account extends StatefulWidget {
  const _Account({
    required this.name,
    required this.email,
    required this.avatarUrl,
    required this.premium,
    required this.onTap,
  });

  final String name;
  final String email;
  final String? avatarUrl;
  final bool premium;
  final VoidCallback onTap;

  @override
  State<_Account> createState() => _AccountState();
}

class _AccountState extends State<_Account> {
  var _hover = false;

  static String _initials(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final letters = words.take(2).map((w) => w[0].toUpperCase()).join();
    return letters.isEmpty ? '?' : letters;
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: Motion.fast,
        decoration: BoxDecoration(
          color: _hover ? Brand.card : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _hover ? Brand.border : Colors.transparent),
          boxShadow: _hover
              ? const [
                  BoxShadow(
                    color: Color(0x0F000000),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: widget.premium
                        ? const LinearGradient(
                            colors: [Color(0xFFE9C25A), _gold],
                          )
                        : null,
                    color: widget.premium ? null : Brand.border,
                  ),
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: Brand.accent,
                    foregroundImage: widget.avatarUrl != null
                        ? NetworkImage(widget.avatarUrl!)
                        : null,
                    child: Text(
                      _initials(widget.name),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Brand.onAccent,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: Brand.ink,
                        ),
                      ),
                      Text(
                        widget.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: Brand.inkSoft),
                      ),
                    ],
                  ),
                ),
                Icon(
                  PhosphorIconsRegular.caretUpDown,
                  size: 16,
                  color: Brand.inkFaint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: 18, horizontal: 6),
    child: Divider(height: 1, thickness: 1, color: Brand.border),
  );
}

/// A quiet secondary action, so the only heavy black block is the
/// selected section.
class _NewGroupButton extends StatefulWidget {
  const _NewGroupButton({
    required this.onTap,
    this.label = 'New group',
    this.icon = PhosphorIconsRegular.plus,
    this.keyName = 'sidebar-new-group',
  });
  final VoidCallback onTap;
  final String label;
  final IconData icon;
  final String keyName;

  @override
  State<_NewGroupButton> createState() => _NewGroupButtonState();
}

class _NewGroupButtonState extends State<_NewGroupButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: Motion.fast,
        decoration: BoxDecoration(
          color: _hover ? Brand.card : Brand.soft,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: _hover ? Brand.inkFaint : Brand.border),
        ),
        child: InkWell(
          key: ValueKey(widget.keyName),
          borderRadius: BorderRadius.circular(13),
          onTap: widget.onTap,
          child: SizedBox(
            height: 44,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(widget.icon, size: 16, color: Brand.ink),
                const SizedBox(width: 8),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 14,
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

/// Premium members: one gold panel with the Premium tools inside.
class _PremiumPanel extends StatelessWidget {
  const _PremiumPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('sidebar-premium'),
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Brand.goldSoft, Brand.goldSoft],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Brand.goldInk.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => context.push('/premium'),
            child: Padding(
              padding: EdgeInsets.fromLTRB(8, 2, 8, 8),
              child: Row(
                children: [
                  Icon(PhosphorIconsFill.crown, size: 16, color: _gold),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Premium',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Brand.goldInk,
                      ),
                    ),
                  ),
                  Text(
                    'Active',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Brand.goldInk,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SidebarPremiumTools(showTitle: false),
        ],
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.count,
    required this.selected,
    required this.height,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final int count;
  final bool selected;
  final double height;
  final VoidCallback onTap;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final fg = selected ? Brand.card : (_hover ? Brand.ink : Brand.inkSoft);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(13),
          child: AnimatedContainer(
            duration: Motion.fast,
            height: widget.height,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              // The black pill behind slides; hover adds a soft wash.
              color: !selected && _hover
                  ? const Color(0x0A000000)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              children: [
                AnimatedSlide(
                  offset: Offset(_hover && !selected ? 0.08 : 0, 0),
                  duration: Motion.fast,
                  child: Icon(widget.icon, size: 20, color: fg),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AnimatedDefaultTextStyle(
                    duration: Motion.fast,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: fg,
                    ),
                    child: Text(widget.label),
                  ),
                ),
                if (widget.count > 0)
                  AnimatedContainer(
                    duration: Motion.fast,
                    constraints: const BoxConstraints(minWidth: 22),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? Brand.card : Brand.ink,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      widget.count > 99 ? '99+' : '${widget.count}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: selected ? Brand.ink : Brand.onAccent,
                      ),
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

/// Present above the screens while the sidebar is showing, so a screen can
/// leave out what the sidebar already offers (such as the profile avatar).
class SidebarScope extends InheritedWidget {
  const SidebarScope({required super.child, super.key});

  static bool visible(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SidebarScope>() != null;

  @override
  bool updateShouldNotify(SidebarScope oldWidget) => false;
}
