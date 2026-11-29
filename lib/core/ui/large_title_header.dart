import 'package:flutter/material.dart';
import 'package:talk_it_out/app/side_nav.dart';
import 'package:talk_it_out/core/ui/appearance.dart';
import 'package:talk_it_out/core/ui/depth.dart';
import 'package:flutter/services.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/page_padding.dart';

/// The header for top-level screens (Groups, Feed, Alerts, Profile): the
/// clean editorial header from the Stitch export (Run 132). White, a
/// hairline below, a small grey caption above a large dark title, and
/// actions on the right. Static: no endless motion.
class LargeTitleHeader extends StatelessWidget implements PreferredSizeWidget {
  const LargeTitleHeader({
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.background,
    this.maxContent = 860,
    super.key,
  });

  /// The width of the page's content column on wide screens, so the
  /// header lines up with it (the profile uses 1280, Run 153).
  final double maxContent;

  /// Height of the header below the status bar.
  static const height = 88.0;

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// Kept for older callers; the header is always white.
  final Color? background;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final side = maxContent > 860 && width >= 1100
        ? ((width - maxContent) / 2).clamp(32.0, double.infinity)
        : pageHPad(width);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      // Run 152: a soft gradient from the card colour into a faint cream
      // (light) or charcoal (dark), with the theme toggle always visible.
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Brand.card, Brand.soft, Brand.accentSoft],
          ),
          border: Border(bottom: BorderSide(color: Brand.border)),
        ),
        child: DriftingLight(
          child: SafeArea(
            bottom: false,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              child: SizedBox(
                height: height,
                child: Padding(
                  // Lines up with the page's centred column on wide screens.
                  padding: EdgeInsets.fromLTRB(
                    side < 20 ? 20 : side,
                    6,
                    side < 14 ? 14 : side,
                    12,
                  ),
                  child: IconTheme.merge(
                    data: IconThemeData(color: Brand.ink),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (subtitle != null)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text(
                                    subtitle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 18 / 13,
                                      color: Brand.inkSoft,
                                    ),
                                  ),
                                ),
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 28,
                                  height: 34 / 28,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.8,
                                  color: Brand.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // One row of same-size round buttons, evenly
                        // spaced and centred on each other (Run 156).
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 8,
                          children: [
                            // One toggle only: wide screens have it in the
                            // sidebar (Run 157).
                            if (!SidebarScope.visible(context))
                              const ThemeToggleButton(
                                size: HeaderIconButton.size,
                              ),
                            ...actions,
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
      ),
    );
  }
}

/// Colours for content placed in the header (light since Run 132).
abstract final class HeroInk {
  static Color get ink => Brand.card;
  static Color get inkSoft => Brand.inkSoft;
  static Color get line => Brand.border;
  static Color get fill => Brand.soft;
}

/// A round icon button for the header. It matches the theme toggle and
/// the avatar (same size, fill and hairline), so the header's actions
/// read as one tidy row (Run 156).
class HeaderIconButton extends StatelessWidget {
  const HeaderIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    super.key,
  });

  static const size = 40.0;

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Material(
          color: Brand.muted,
          shape: CircleBorder(side: BorderSide(color: Brand.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox.square(
              dimension: size,
              child: Icon(icon, size: 19, color: Brand.ink),
            ),
          ),
        ),
      ),
    );
  }
}

/// A round avatar button for the header, the same size as the other
/// header buttons.
class HeroAvatarButton extends StatelessWidget {
  const HeroAvatarButton({
    required this.onTap,
    this.avatarUrl,
    this.tooltip = 'Profile',
    super.key,
  });

  final VoidCallback onTap;
  final String? avatarUrl;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(Icons.person_outline, size: 19, color: Brand.ink);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Brand.muted,
        shape: CircleBorder(side: BorderSide(color: Brand.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: HeaderIconButton.size,
            height: HeaderIconButton.size,
            child: avatarUrl != null
                ? TrueColors(
                    child: Image.network(
                      avatarUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => fallback,
                    ),
                  )
                : fallback,
          ),
        ),
      ),
    );
  }
}
