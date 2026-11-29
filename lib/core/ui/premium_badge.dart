import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';

/// The verified tick beside a Premium member's name (Run 145): a seal with a
/// check, as on Meta and X, in the app's deep sage (Run 152: no blue). Shown in the public feed, answers,
/// profiles and people lists; never in group chats or on anonymous
/// messages (docs/PREMIUM_PLAN.md).
class PremiumBadge extends StatelessWidget {
  const PremiumBadge({this.size = 15, super.key});

  final double size;

  /// The tick's colour.
  static Color get blue => Brand.accent;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Verified · Premium member',
      child: Semantics(
        label: 'Verified Premium member',
        child: Icon(PhosphorIconsFill.sealCheck, size: size, color: blue),
      ),
    );
  }
}
