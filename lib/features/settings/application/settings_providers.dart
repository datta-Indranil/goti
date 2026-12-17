import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../community/application/community_providers.dart';
import '../../../core/providers.dart';
import '../../../core/units/units.dart';
import '../../auth/application/auth_providers.dart';
import '../data/settings_repository.dart';
import '../domain/user_preferences.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(
    ref.watch(databaseProvider),
    ref.watch(supabaseClientProvider),
  ),
);

final preferencesProvider = StreamProvider<UserPreferences>(
  (ref) => ref.watch(settingsRepositoryProvider).watch(),
);

/// Distance unit for formatting, defaulting to metric while loading.
final unitFormatterProvider = Provider<UnitFormatter>((ref) {
  final unit =
      ref.watch(preferencesProvider).value?.distanceUnit ?? DistanceUnit.metric;
  return UnitFormatter(unit);
});

/// Runs whenever a user signs in (and at startup when a session exists):
/// leaves guest mode and pushes/pulls settings. Kept alive by the app root.
/// Rides recorded as a guest stay on the device; Phase 2 offers to attach
/// them to the account.
final settingsSyncProvider = Provider<void>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return;
  final repo = ref.read(settingsRepositoryProvider);
  Future<void> run() async {
    await repo.setGuestMode(false);
    await repo.syncWithServer(userId);
    // Settings pushed from this device may have changed start/end trimming
    // while offline; the server then hides shared maps until rebuilt.
    if (!ref.mounted) return;
    await ref.read(sharedRoutesRebuilderProvider.notifier).run();
  }

  run().ignore();
});
