import 'package:drift/drift.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/app_database.dart';

/// What happens to this device's copy of the rides after the server account
/// is deleted.
enum LocalDataChoice {
  /// Rides stay on this device without an account (guest rides).
  keep,

  /// Rides, goals and the cached profile are erased from this device too.
  erase,
}

class AccountDeletionException implements Exception {
  const AccountDeletionException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Server account deletion goes through the `delete-account` Edge Function,
/// which holds the only server-side secret key. The app never sees it.
class AccountRepository {
  AccountRepository(this._db, this._client);

  final AppDatabase _db;
  final SupabaseClient? _client;

  /// Deletes the signed-in account on the server. Local data is untouched
  /// until this returns, so a failure never loses anything.
  Future<void> deleteServerAccount() async {
    final client = _client;
    if (client == null) {
      throw const AccountDeletionException('No server is configured.');
    }
    try {
      final res = await client.functions.invoke(
        'delete-account',
        body: {'confirm': 'DELETE'},
      );
      if (res.status != 200) {
        throw AccountDeletionException(
          'The server refused the request (${res.status}).',
        );
      }
    } on FunctionException catch (e) {
      throw AccountDeletionException(
        e.status == 401
            ? 'Your session has expired. Sign in again, then retry.'
            : "The account couldn't be deleted (error ${e.status}). Nothing "
                  'was removed.',
      );
    } on AccountDeletionException {
      rethrow;
    } on Object {
      throw const AccountDeletionException(
        "GOTI couldn't reach the server. Check your connection; nothing was "
        'removed.',
      );
    }
  }

  /// Applies [choice] to everything stored here for [userId], after the
  /// server confirmed the deletion.
  Future<void> handleLocalData(
    String userId,
    LocalDataChoice choice,
  ) => _db.transaction(() async {
    final activityIds =
        await (_db.selectOnly(_db.activities)
              ..addColumns([_db.activities.id])
              ..where(_db.activities.userId.equals(userId)))
            .map((r) => r.read(_db.activities.id)!)
            .get();
    final goalIds =
        await (_db.selectOnly(_db.goals)
              ..addColumns([_db.goals.id])
              ..where(_db.goals.userId.equals(userId)))
            .map((r) => r.read(_db.goals.id)!)
            .get();
    // The account is gone: nothing may be sent for it any more.
    await (_db.delete(_db.syncQueue)..where(
          (t) =>
              (t.entityType.equals('activity') & t.entityId.isIn(activityIds)) |
              (t.entityType.equals('goal') & t.entityId.isIn(goalIds)),
        ))
        .go();
    await (_db.delete(
      _db.cachedProfiles,
    )..where((t) => t.id.equals(userId))).go();

    switch (choice) {
      case LocalDataChoice.keep:
        // Server-only rides whose track was never downloaded have
        // nothing left to keep, and pending deletes are now moot.
        await (_db.delete(_db.activities)..where(
              (t) =>
                  t.userId.equals(userId) &
                  (t.pointsState.equals('remote') | t.deletedAt.isNotNull()),
            ))
            .go();
        await (_db.update(
          _db.activities,
        )..where((t) => t.userId.equals(userId))).write(
          const ActivitiesCompanion(
            userId: Value(null),
            syncState: Value('local_only'),
            syncedAt: Value(null),
            remoteUpdatedAt: Value(null),
            pointsState: Value('local'),
          ),
        );
        await (_db.update(
          _db.goals,
        )..where((t) => t.userId.equals(userId))).write(
          const GoalsCompanion(
            userId: Value(null),
            syncState: Value('local_only'),
          ),
        );
      case LocalDataChoice.erase:
        await (_db.delete(
          _db.activities,
        )..where((t) => t.userId.equals(userId))).go();
        await (_db.delete(
          _db.goals,
        )..where((t) => t.userId.equals(userId))).go();
    }
  });

  /// Erases rides and goals recorded on this device without an account.
  Future<int> eraseGuestData() => _db.transaction(() async {
    await (_db.delete(_db.goals)..where((t) => t.userId.isNull())).go();
    return (_db.delete(_db.activities)..where((t) => t.userId.isNull())).go();
  });
}
