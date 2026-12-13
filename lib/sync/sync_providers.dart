import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../features/auth/application/auth_providers.dart';
import 'sync_remote.dart';
import 'activity_sync_service.dart';
import 'pull_service.dart';

final syncRemoteProvider = Provider<SyncRemote?>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseSyncRemote(client);
});

final activitySyncServiceProvider = Provider<ActivitySyncService>(
  (ref) => ActivitySyncService(
    db: ref.watch(databaseProvider),
    remote: ref.watch(syncRemoteProvider),
    currentUserId: () => ref.read(currentUserIdProvider),
    clock: ref.watch(clockProvider),
  ),
);

final pullServiceProvider = Provider<PullService>(
  (ref) => PullService(
    db: ref.watch(databaseProvider),
    remote: ref.watch(syncRemoteProvider),
    currentUserId: () => ref.read(currentUserIdProvider),
  ),
);

/// Push local changes first, then pull other devices' changes, so a pull
/// never meets a change of ours that could have been sent.
class SyncCoordinator {
  SyncCoordinator(this._push, this._pull);

  final ActivitySyncService _push;
  final PullService _pull;

  Future<void> syncAll() async {
    final pushed = await _push.syncPending();
    if (pushed.authRequired) return;
    try {
      await _pull.pull();
    } on Object {
      // Offline or server trouble: the next trigger tries again.
    }
  }
}

final syncCoordinatorProvider = Provider<SyncCoordinator>(
  (ref) => SyncCoordinator(
    ref.watch(activitySyncServiceProvider),
    ref.watch(pullServiceProvider),
  ),
);

/// Syncs whenever a user signs in (and at startup with a session). Kept
/// alive by the app root, which also syncs when the app resumes.
final activitySyncOnSignInProvider = Provider<void>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return;
  ref.read(syncCoordinatorProvider).syncAll().ignore();
});

/// Downloads a pulled ride's track when it is opened. Disposed when the ride
/// is closed, so opening it again (or "Try again") retries.
final trackDownloadProvider = FutureProvider.autoDispose.family<bool, String>(
  (ref, id) => ref.watch(pullServiceProvider).ensureTrack(id),
);
