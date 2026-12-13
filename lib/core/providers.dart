import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/app_config.dart';
import 'database/app_database.dart';

/// Overridden in `bootstrap()`. Tests override them with fakes.
final appConfigProvider = Provider<AppConfig>(
  (ref) => throw UnimplementedError('appConfigProvider must be overridden'),
);

final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('databaseProvider must be overridden'),
);

/// Null when the build has no Supabase configuration (guest-only mode).
final supabaseClientProvider = Provider<SupabaseClient?>((ref) => null);

/// Injectable clock so tests can pin "now".
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
