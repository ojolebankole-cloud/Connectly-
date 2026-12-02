import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/config/app_environment.dart';
import '../design_system/theme/theme_mode_provider.dart';
import 'router/app_router.dart';
import '../features/calls/presentation/call_pages.dart';
import 'theme/app_theme.dart';

class ConnectlyApp extends ConsumerWidget {
  const ConnectlyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GoRouter router = ref.watch(appRouterProvider);
    final ThemeMode themeMode = ref.watch(connectlyThemeModeProvider);
    return MaterialApp.router(
      title: AppEnvironment.appName,
      debugShowCheckedModeBanner: AppEnvironment.showDebugBanner,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        FlutterQuillLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en')],
      routerConfig: router,
      builder: (context, child) => CallNotificationOverlay(child: child ?? const SizedBox.shrink(),router: router),
    );
  }
}
