import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:talk_it_out/app/providers.dart';
import 'package:talk_it_out/app/router.dart';
import 'package:talk_it_out/app/theme.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/appearance.dart';

class TalkItOutApp extends ConsumerWidget {
  const TalkItOutApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final router = ref.watch(routerProvider);
    // Dark by default (Run 152); the sun/moon button switches.
    final dark = isDarkMode(
      ref.watch(appearanceProvider),
      MediaQuery.platformBrightnessOf(context),
    );
    return MaterialApp.router(
      key: ValueKey('${config.useMock}|${config.apiBaseUrl}'),
      title: AppStrings.appName,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(dark: dark),
      routerConfig: router,
      // Sets the palette and rebuilds every screen when the theme flips.
      builder: (context, child) =>
          AppearanceFilter(child: child ?? const SizedBox.shrink()),
    );
  }
}
