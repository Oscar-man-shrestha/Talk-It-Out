import 'package:flutter/material.dart';

/// Talk It Out's palette: black and white with warm cream and warm greys
/// (Run 152, the user's choice), in two real themes. Dark is the default; light is one tap away.
///
/// Every token has a light and a dark value, so the whole app switches
/// properly: photos, emoji and stickers are never inverted. [dark] is set
/// by the app from the Appearance setting (`core/ui/appearance.dart`),
/// which then rebuilds every screen.
///
///   - [accent] marks what you can act on or what is active: black in
///     light mode, cream-white in dark mode. Text on it uses [onAccent].
///   - Cards sit on a slightly different page colour, with hairline borders.
///
/// Use these tokens instead of raw hex values.
abstract final class Brand {
  /// True while the dark theme is showing.
  static bool dark = false;

  static Color _pick(int light, int darkValue) =>
      Color(dark ? darkValue : light);

  // Accent ---------------------------------------------------------------

  /// Filled buttons, selected states, active indicators, your bubbles.
  static Color get accent => _pick(0xFF0A0A0A, 0xFFF1ECE2);

  /// Text and icons on [accent].
  static Color get onAccent => _pick(0xFFFFFFFF, 0xFF0E0E0F);

  /// Pressed / hover shade of [accent].
  static Color get accentStrong => _pick(0xFF262626, 0xFFE2DBCD);

  /// Quiet highlight surfaces: info boxes, prompts, soft chips.
  static Color get accentSoft => _pick(0xFFF4F1EA, 0xFF1E1D1B);

  /// Border for [accentSoft] surfaces.
  static Color get accentBorder => _pick(0xFFE3DDD1, 0xFF34322E);

  /// Text and icons placed on [accentSoft].
  static Color get accentInk => _pick(0xFF1A1814, 0xFFF1ECE2);

  /// The accent used on dark backgrounds (always white).
  static const accentOnDark = Color(0xFFFFFFFF);

  // Kept from Run 152 so callers compile; monochrome now.
  static Color get sageLight => _pick(0xFF52525B, 0xFFA1A1AA);
  static Color get peach => _pick(0xFFC9BBA0, 0xFF8E8676);
  static Color get peachSoft => _pick(0xFFF6F0E4, 0xFF221F1A);
  static Color get peachInk => _pick(0xFF6B5A3A, 0xFFE6DAC0);

  /// The ring around Premium avatars: a black-to-grey sweep (white-to-grey
  /// in dark mode).
  static List<Color> get ringGradient => dark
      ? const [
          Color(0xFFF1ECE2),
          Color(0xFF6F6C66),
          Color(0xFFCFC9BE),
          Color(0xFFF1ECE2),
        ]
      : const [
          Color(0xFF0A0A0A),
          Color(0xFF71717A),
          Color(0xFF3F3F46),
          Color(0xFF0A0A0A),
        ];

  /// Your own chat bubble.
  static List<Color> get bubbleGradient => dark
      ? const [Color(0xFFF4EFE6), Color(0xFFE3DBCC)]
      : const [Color(0xFF2B2B30), Color(0xFF0B0B0C)];

  // Gold (Premium) and danger, both themes ------------------------------

  /// Soft gold surface for Premium touches.
  static Color get goldSoft => _pick(0xFFFBF7EA, 0xFF221E14);

  /// Gold text and icons.
  static Color get goldInk => _pick(0xFF7A5F0A, 0xFFE9C25A);

  /// Soft red surface: errors, reports, unlike.
  static Color get dangerSoft => _pick(0xFFFEF2F2, 0xFF2A1516);

  /// Red text and icons.
  static Color get danger => _pick(0xFFBA1A1A, 0xFFFF8A80);

  // Neutrals -------------------------------------------------------------

  /// Page background.
  static Color get canvas => _pick(0xFFFBFAF7, 0xFF0B0B0C);

  /// Cards and sheets.
  static Color get card => _pick(0xFFFFFFFF, 0xFF151517);

  /// Muted fills: inputs, inactive chips.
  static Color get muted => _pick(0xFFF3F1EC, 0xFF1F1F22);

  /// Hairline borders.
  static Color get border => _pick(0xFFE8E5DF, 0xFF2A2A2E);

  /// Strong borders (inputs).
  static Color get borderStrong => _pick(0xFF27272A, 0xFFCFC9BE);

  /// Primary text.
  static Color get ink => _pick(0xFF0B0B0C, 0xFFF4F1EA);

  /// Secondary text.
  static Color get inkSoft => _pick(0xFF6F6C66, 0xFFA8A49C);

  /// Tertiary text, placeholders, disabled icons.
  static Color get inkFaint => _pick(0xFFA9A59D, 0xFF6F6C66);

  /// Soft sections: the chat background, unread rows, quiet panels.
  static Color get soft => _pick(0xFFF7F5F0, 0xFF101012);
}
