import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/brand.dart';

/// Wide screens (Run 160): the page's column and a right rail side by side,
/// as on X and LinkedIn, so big screens are filled with useful things
/// instead of empty sides. Below [breakpoint] only [main] shows.
///
/// [main] gets its own width through `MediaQuery`, so pages that size
/// their padding from the screen width keep working unchanged.
class RailLayout extends StatelessWidget {
  const RailLayout({required this.main, required this.rail, super.key});

  final Widget main;
  final Widget rail;

  /// Content width (beside the sidebar) from which the rail shows.
  static const breakpoint = 1100.0;

  static bool active(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= breakpoint;

  static double _railWidth(double width) => width >= 1500 ? 360 : 320;
  static const _gap = 24.0;
  static double _mainMax(double width) => width >= 1500 ? 820 : 760;

  static double _side(double width) {
    final total = _mainMax(width) + _gap + _railWidth(width);
    final side = (width - total) / 2;
    return side < 16 ? 16 : side;
  }

  /// The width [main] lays out in (the whole width when the rail is off).
  static double mainWidth(double width) {
    if (width < breakpoint) return width;
    return width - 2 * _side(width) - _gap - _railWidth(width);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (size.width < breakpoint) return main;
    final side = _side(size.width);
    final mainW = mainWidth(size.width);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: side),
        SizedBox(
          width: mainW,
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(size: Size(mainW, size.height)),
            child: main,
          ),
        ),
        const SizedBox(width: _gap),
        SizedBox(width: _railWidth(size.width), child: rail),
        SizedBox(width: side),
      ],
    );
  }
}

/// A titled card for a rail (Run 160).
class RailCard extends StatelessWidget {
  const RailCard({
    required this.title,
    required this.child,
    this.icon,
    this.trailing,
    super.key,
  });

  final String title;
  final IconData? icon;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: Brand.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Brand.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: Brand.ink),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: Brand.ink,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}
