import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/design/theme.dart';
import 'core/router/app_router.dart';
import 'features/settings/application/settings_providers.dart';
import 'gps/application/recorder_controller.dart';
import 'sync/sync_providers.dart';

class GotiApp extends ConsumerStatefulWidget {
  const GotiApp({super.key});

  @override
  ConsumerState<GotiApp> createState() => _GotiAppState();
}

class _GotiAppState extends ConsumerState<GotiApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        switch (state) {
          case AppLifecycleState.hidden ||
              AppLifecycleState.paused ||
              AppLifecycleState.detached:
            // Persist buffered GPS samples before the OS may stop the app.
            ref.read(recorderProvider.notifier).flush().ignore();
          case AppLifecycleState.resumed:
            ref.read(activitySyncServiceProvider).syncPending().ignore();
          case AppLifecycleState.inactive:
            break;
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Long-lived services: settings and activity sync on sign-in, and the
    // recorder (created at launch so an interrupted ride is recovered).
    ref.watch(settingsSyncProvider);
    ref.watch(activitySyncOnSignInProvider);
    ref.watch(recorderProvider.select((s) => s.phase));
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'GOTI',
      debugShowCheckedModeBanner: false,
      theme: buildGotiTheme(),
      darkTheme: buildGotiTheme(),
      themeMode: ThemeMode.dark,
      routerConfig: router,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en'), Locale('bn')],
      builder: (context, child) =>
          // Lets dependencies that still import package:flutter/material.dart
          // (e.g. fl_chart, maplibre) resolve theme and localizations.
          // ignore: deprecated_member_use
          MaterialUiCompatibilityBridge(child: child!),
    );
  }
}
