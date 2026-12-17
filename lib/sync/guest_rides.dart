import 'package:drift/drift.dart';

import '../core/database/app_database.dart';
import '../core/streams.dart';
import '../gps/data/recording_repository.dart' show SyncOp;

/// Rides and goals saved on this device without an account. After sign-in
/// the user is asked whether to add them to the account; nothing is uploaded
/// without that answer (docs/OFFLINE_SYNC.md §6).
class GuestRides {
  GuestRides(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  static String dismissedKey(String userId) => 'guest_rides.kept_local.$userId';

  /// Number of finished device-only rides, or 0 when [userId] already
  /// answered "keep on this device".
  Stream<int> watchPending(String userId) {
    final dismissed = (_db.select(
      _db.keyValues,
    )..where((t) => t.key.equals(dismissedKey(userId)))).watchSingleOrNull();
    final count = _db.activities.id.count();
    final rides =
        (_db.selectOnly(_db.activities)
              ..addColumns([count])
              ..where(
                _db.activities.userId.isNull() &
                    _db.activities.status.equals('finished') &
                    _db.activities.deletedAt.isNull(),
              ))
            .watchSingle()
            .map((r) => r.read(count) ?? 0);
    return combineLatest2(dismissed, rides, (d, n) => d != null ? 0 : n);
  }

  /// Adds every device-only ride and goal to [userId] and queues the
  /// uploads, in one transaction.
  Future<int> attach(String userId) => _db.transaction(() async {
    final now = _clock().toUtc();
    final rides =
        await (_db.select(_db.activities)..where(
              (t) =>
                  t.userId.isNull() &
                  t.status.equals('finished') &
                  t.deletedAt.isNull(),
            ))
            .get();
    for (final a in rides) {
      await (_db.update(_db.activities)..where((t) => t.id.equals(a.id))).write(
        ActivitiesCompanion(
          userId: Value(userId),
          syncState: const Value('pending'),
          clientUpdatedAt: Value(now),
        ),
      );
      // Their photos' upload jobs were queued when added; they now have
      // somewhere to go.
      await (_db.update(_db.activityPhotos)..where(
            (t) => t.activityId.equals(a.id) & t.syncState.equals('local_only'),
          ))
          .write(const ActivityPhotosCompanion(syncState: Value('pending')));
      await _db
          .into(_db.syncQueue)
          .insert(
            SyncQueueCompanion.insert(
              entityType: 'activity',
              entityId: a.id,
              operation: SyncOp.upload,
              nextAttemptAt: now,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
    final goals = await (_db.select(
      _db.goals,
    )..where((t) => t.userId.isNull())).get();
    for (final g in goals) {
      await (_db.update(_db.goals)..where((t) => t.id.equals(g.id))).write(
        GoalsCompanion(
          userId: Value(userId),
          syncState: const Value('pending'),
          clientUpdatedAt: Value(now),
        ),
      );
      await _db
          .into(_db.syncQueue)
          .insert(
            SyncQueueCompanion.insert(
              entityType: 'goal',
              entityId: g.id,
              operation: 'upsert',
              nextAttemptAt: now,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
    return rides.length;
  });

  /// Remembers "keep them on this device" for [userId].
  Future<void> keepLocal(String userId) => _db
      .into(_db.keyValues)
      .insertOnConflictUpdate(
        KeyValuesCompanion.insert(
          key: dismissedKey(userId),
          value: _clock().toUtc().toIso8601String(),
        ),
      );
}
