import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/back_disc.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/depth.dart';

/// Colors for the Stitch "Monochrome Precision" design system, with the
/// black, white and light cream palette from [Brand] for interactive and selected elements.
Color get _black => Brand.ink;
const _pureWhite = Color(0xFFFFFFFF);
Color get _errorLight => Brand.danger;
const _errorDark = Color(0xFFFFB4AB);

/// The app theme for the current palette. Call after setting [Brand.dark]:
/// every colour comes from [Brand], which has real light and dark values
/// (Run 152).
ThemeData buildAppTheme({required bool dark}) {
  Brand.dark = dark;
  return _buildTheme(dark ? Brightness.dark : Brightness.light);
}

ThemeData get lightTheme => buildAppTheme(dark: false);
ThemeData get darkTheme => buildAppTheme(dark: true);

ThemeData _buildTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  const minTap = Size(48, 48);
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );

  final scaffold = Brand.canvas;
  final surface = Brand.card;
  final card = Brand.card;
  final primary = Brand.accent;
  final onPrimary = Brand.onAccent;

  final colorScheme = ColorScheme(
    brightness: brightness,
    primary: primary,
    onPrimary: onPrimary,
    primaryContainer: Brand.accentSoft,
    onPrimaryContainer: Brand.accentInk,
    secondary: Brand.inkSoft,
    onSecondary: onPrimary,
    secondaryContainer: Brand.muted,
    onSecondaryContainer: Brand.ink,
    tertiary: primary,
    onTertiary: onPrimary,
    tertiaryContainer: Brand.muted,
    onTertiaryContainer: Brand.ink,
    error: isDark ? _errorDark : _errorLight,
    onError: isDark ? const Color(0xFF690005) : _pureWhite,
    surface: surface,
    onSurface: Brand.ink,
    onSurfaceVariant: Brand.inkSoft,
    outline: Brand.inkSoft,
    outlineVariant: Brand.border,
    surfaceContainerLowest: Brand.canvas,
    surfaceContainerLow: Brand.soft,
    surfaceContainer: card,
    surfaceContainerHigh: Brand.muted,
    surfaceContainerHighest: Brand.border,
  );

  return ThemeData(
    useMaterial3: true,
    // Inter, bundled (pubspec.yaml); falls back to the platform font.
    fontFamily: 'Inter',
    brightness: brightness,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: scaffold,
    visualDensity: VisualDensity.standard,
    cardColor: card,
    cardTheme: CardThemeData(
      elevation: 0,
      color: card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      margin: EdgeInsets.zero,
    ),
    // Inner screens: the clean editorial bar from the Stitch export
    // (Run 132): white, a hairline below, a bold dark title, and a round
    // grey back button.
    appBarTheme: AppBarTheme(
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: Brand.card,
      surfaceTintColor: Colors.transparent,
      foregroundColor: Brand.ink,
      iconTheme: IconThemeData(color: Brand.ink),
      actionsIconTheme: IconThemeData(color: Brand.ink),
      centerTitle: false,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      shape: Border(bottom: BorderSide(color: Brand.border)),
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: Brand.ink,
      ),
    ),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (context) => const BackDisc(),
      closeButtonIconBuilder: (context) =>
          const BackDisc(icon: PhosphorIconsRegular.x),
    ),

    navigationBarTheme: NavigationBarThemeData(
      elevation: 0,
      height: 68,
      backgroundColor: surface,
      indicatorColor: primary.withValues(alpha: isDark ? 0.2 : 0.08),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? primary : colorScheme.onSurfaceVariant,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 24,
          color: selected ? primary : colorScheme.onSurfaceVariant,
        );
      }),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: minTap,
        backgroundColor: primary,
        foregroundColor: onPrimary,
        shape: buttonShape,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: minTap,
        shape: buttonShape,
        side: BorderSide(color: colorScheme.outline),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: minTap,
        foregroundColor: primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: minTap),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: primary,
      foregroundColor: onPrimary,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colorScheme.surfaceContainerLow,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colorScheme.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colorScheme.error, width: 1.5),
      ),
      hintStyle: TextStyle(fontSize: 14, color: colorScheme.outline),
      labelStyle: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
    ),
    dividerTheme: DividerThemeData(
      color: colorScheme.outline.withValues(alpha: 0.4),
      thickness: 1,
      space: 1,
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      side: BorderSide(color: colorScheme.outline, width: 1.5),
    ),
    // Every route fades and rises slightly into place (Run 117).
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        // Run 152: pages arrive with a small 3D lift. iOS keeps its native
        // slide so swipe-back still works.
        TargetPlatform.android: DepthPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: DepthPageTransitionsBuilder(),
        TargetPlatform.windows: DepthPageTransitionsBuilder(),
        TargetPlatform.linux: DepthPageTransitionsBuilder(),
        TargetPlatform.fuchsia: DepthPageTransitionsBuilder(),
      },
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Brand.accent,
      contentTextStyle: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: Brand.onAccent,
      ),
      actionTextColor: Brand.onAccent,
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: colorScheme.outlineVariant,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titleTextStyle: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: colorScheme.onSurface,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: card,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: _black,
        borderRadius: BorderRadius.circular(6),
      ),
      // Text in the page colour: white on black (light), dark on cream (dark).
      textStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: Brand.canvas,
      ),
      waitDuration: const Duration(milliseconds: 400),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: colorScheme.surfaceContainerLow,
      selectedColor: primary,
      side: BorderSide(color: colorScheme.outlineVariant),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(fontSize: 13, color: colorScheme.onSurface),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: primary,
      linearTrackColor: colorScheme.outlineVariant,
    ),
  );
}
