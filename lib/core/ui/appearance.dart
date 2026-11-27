import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';

/// Light, dark, or follow the device (Run 149; real themes since Run 152).
enum AppearanceMode {
  system('System'),
  light('Light'),
  dark('Dark');

  const AppearanceMode(this.label);
  final String label;
}

/// Device storage for the choice. Tests override it with null.
final appearanceStorageProvider = Provider<FlutterSecureStorage?>(
  (ref) => const FlutterSecureStorage(),
);

/// The mode used until the person picks one: light (the user's choice,
/// Run 152). Tests override it to keep their light expectations.
final defaultAppearanceProvider = Provider<AppearanceMode>(
  (ref) => AppearanceMode.light,
);

final appearanceProvider = NotifierProvider<AppearanceNotifier, AppearanceMode>(
  AppearanceNotifier.new,
);

class AppearanceNotifier extends Notifier<AppearanceMode> {
  static const _key = 'appearance';

  @override
  AppearanceMode build() {
    _load();
    return ref.read(defaultAppearanceProvider);
  }

  Future<void> _load() async {
    try {
      final raw = await ref.read(appearanceStorageProvider)?.read(key: _key);
      final mode = AppearanceMode.values.asNameMap()[raw];
      if (mode != null) state = mode;
    } catch (_) {
      // Unreadable storage: keep the default.
    }
  }

  Future<void> choose(AppearanceMode mode) async {
    state = mode;
    try {
      await ref
          .read(appearanceStorageProvider)
          ?.write(key: _key, value: mode.name);
    } catch (_) {
      // Kept for this session.
    }
  }

  /// The sun/moon button: flips between light and dark.
  Future<void> toggle(Brightness platform) => choose(
    isDarkMode(state, platform) ? AppearanceMode.light : AppearanceMode.dark,
  );
}

/// Whether the app shows dark right now.
bool isDarkMode(AppearanceMode mode, Brightness platform) =>
    mode == AppearanceMode.dark ||
    (mode == AppearanceMode.system && platform == Brightness.dark);

Brightness _platform(BuildContext context) =>
    MediaQuery.maybePlatformBrightnessOf(context) ??
    SchedulerBinding.instance.platformDispatcher.platformBrightness;

/// Whether dark mode is showing, for widgets that need to know.
class DarkScope extends InheritedWidget {
  const DarkScope({super.key, required this.dark, required super.child});

  final bool dark;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DarkScope>()?.dark ?? false;

  @override
  bool updateShouldNotify(DarkScope old) => old.dark != dark;
}

/// Sets the palette ([Brand.dark]) and rebuilds every screen when the
/// theme changes, keeping navigation and scroll state.
class AppearanceFilter extends ConsumerStatefulWidget {
  const AppearanceFilter({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppearanceFilter> createState() => _AppearanceFilterState();
}

class _AppearanceFilterState extends ConsumerState<AppearanceFilter> {
  bool? _shown;

  @override
  Widget build(BuildContext context) {
    final dark = isDarkMode(ref.watch(appearanceProvider), _platform(context));
    Brand.dark = dark;
    if (_shown != null && _shown != dark) {
      // Every widget reads its colours from Brand in build: rebuild all.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        void rebuild(Element e) {
          e.markNeedsBuild();
          e.visitChildren(rebuild);
        }

        (context as Element).visitChildren(rebuild);
      });
    }
    _shown = dark;
    return DarkScope(dark: dark, child: widget.child);
  }
}

/// Kept for callers from Run 149: photos need no correcting any more,
/// since dark mode is a real theme.
class TrueColors extends StatelessWidget {
  const TrueColors({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Kept for callers from Run 149; nothing to correct any more.
ColorFilter? trueColorsFilter(BuildContext context) => null;

/// The always-visible sun/moon button (top bar of every main tab, and the
/// sidebar).
class ThemeToggleButton extends ConsumerWidget {
  const ThemeToggleButton({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final platform = _platform(context);
    final dark = isDarkMode(ref.watch(appearanceProvider), platform);
    return Tooltip(
      message: dark ? 'Switch to light mode' : 'Switch to dark mode',
      child: Semantics(
        button: true,
        label: dark ? 'Light mode' : 'Dark mode',
        child: Material(
          key: const ValueKey('theme-toggle'),
          color: Brand.muted,
          shape: CircleBorder(side: BorderSide(color: Brand.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => ref.read(appearanceProvider.notifier).toggle(platform),
            child: SizedBox(
              width: size,
              height: size,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                transitionBuilder: (child, anim) => RotationTransition(
                  turns: Tween(begin: 0.6, end: 1.0).animate(anim),
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: Icon(
                  dark ? PhosphorIconsFill.sun : PhosphorIconsFill.moon,
                  key: ValueKey(dark),
                  size: size * 0.45,
                  color: dark ? const Color(0xFFF1D9A6) : Brand.ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
