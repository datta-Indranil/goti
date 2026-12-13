import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../features/auth/application/auth_providers.dart';
import 'activity_remote.dart';
import 'activity_sync_service.dart';

final activityRemoteProvider = Provider<ActivityRemote?>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseActivityRemote(client);
});

final activitySyncServiceProvider = Provider<ActivitySyncService>(
  (ref) => ActivitySyncService(
    db: ref.watch(databaseProvider),
    remote: ref.watch(activityRemoteProvider),
    currentUserId: () => ref.read(currentUserIdProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Runs the outbox whenever a user signs in (and at startup with a session).
/// Kept alive by the app root, which also calls it when the app resumes.
final activitySyncOnSignInProvider = Provider<void>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return;
  ref.read(activitySyncServiceProvider).syncPending().ignore();
});
