import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/database/app_database.dart';
import 'core/licenses.dart';
import 'core/platform/secure_session_storage.dart';
import 'core/providers.dart';

final _log = Logger('bootstrap');

Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerGotiLicenses();

  Logger.root.level = kReleaseMode ? Level.WARNING : Level.FINE;
  Logger.root.onRecord.listen((r) {
    // Never log coordinates, tokens or emails (docs/SECURITY_PRIVACY.md).
    debugPrint('${r.level.name} ${r.loggerName}: ${r.message}');
  });

  final config = AppConfig.fromEnvironment();
  final problems = config.validate(isReleaseBuild: kReleaseMode);
  if (problems.isNotEmpty) {
    // A misconfigured build must not silently fall back to guest mode.
    runApp(_ConfigErrorApp(problems: problems));
    return;
  }

  final database = AppDatabase.open();

  SupabaseClient? client;
  if (config.hasBackend) {
    // No network is needed here: the persisted session is restored locally and
    // refreshed in the background when the server is reachable.
    final supabase = await Supabase.initialize(
      url: config.supabaseUrl,
      publishableKey: config.supabasePublishableKey,
      authOptions: FlutterAuthClientOptions(
        localStorage: SecureSessionStorage(),
      ),
    );
    client = supabase.client;
  } else {
    _log.info('No Supabase configuration: running in local-only mode.');
  }

  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        databaseProvider.overrideWithValue(database),
        supabaseClientProvider.overrideWithValue(client),
      ],
      child: const GotiApp(),
    ),
  );
}

class _ConfigErrorApp extends StatelessWidget {
  const _ConfigErrorApp({required this.problems});

  final List<String> problems;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Text(
              'GOTI configuration error:\n\n${problems.join('\n')}',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
