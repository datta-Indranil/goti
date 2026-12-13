import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../domain/goals.dart';
import '../domain/periods.dart';

/// Local-first goals. Changes made while signed in are queued for the server
/// in the same transaction (docs/OFFLINE_SYNC.md).
class GoalsRepository {
  GoalsRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  static Goal toDomain(LocalGoal g) => Goal(
    id: g.id,
    type: GoalType.fromDb(g.goalType),
    period: GoalPeriod.fromDb(g.period),
    target: g.targetValue,
    startsOn: parseDateKey(g.startsOn),
    endsOn: g.endsOn == null ? null : parseDateKey(g.endsOn!),
    activityType: g.activityType,
    archived: g.archivedAt != null,
  );

  Expression<bool> _visible($GoalsTable t, String? userId) => userId == null
      ? t.userId.isNull()
      : (t.userId.equals(userId) | t.userId.isNull());

  /// Goals visible to [userId], active first, then newest.
  Stream<List<Goal>> watch(String? userId) =>
      (_db.select(_db.goals)
            ..where((t) => _visible(t, userId))
            ..orderBy([
              (t) => OrderingTerm.asc(t.archivedAt.isNotNull()),
              (t) => OrderingTerm.desc(t.createdAt),
            ]))
          .watch()
          .map((rows) => rows.map(toDomain).toList());

  Future<String> create({
    required String? userId,
    required GoalType type,
    required GoalPeriod period,
    required double target,
    DateTime? endsOn,
    String? activityType,
  }) {
    final id = const Uuid().v4();
    final now = _clock();
    return _db.transaction(() async {
      await _db
          .into(_db.goals)
          .insert(
            GoalsCompanion.insert(
              id: id,
              userId: Value(userId),
              goalType: type.dbName,
              period: period.dbName,
              targetValue: target,
              activityType: Value(activityType),
              startsOn: dateKey(now),
              endsOn: Value(endsOn == null ? null : dateKey(endsOn)),
              clientUpdatedAt: now.toUtc(),
              createdAt: Value(now.toUtc()),
              syncState: Value(userId == null ? 'local_only' : 'pending'),
            ),
          );
      if (userId != null) await _enqueue(id, 'upsert');
      return id;
    });
  }

  Future<void> updateTarget(String id, double target, {DateTime? endsOn}) =>
      _write(
        id,
        GoalsCompanion(
          targetValue: Value(target),
          endsOn: endsOn == null
              ? const Value.absent()
              : Value(dateKey(endsOn)),
        ),
      );

  Future<void> setArchived(String id, {required bool archived}) => _write(
    id,
    GoalsCompanion(archivedAt: Value(archived ? _clock().toUtc() : null)),
  );

  Future<void> _write(String id, GoalsCompanion changes) =>
      _db.transaction(() async {
        final goal = await (_db.select(
          _db.goals,
        )..where((t) => t.id.equals(id))).getSingle();
        await (_db.update(_db.goals)..where((t) => t.id.equals(id))).write(
          changes.copyWith(
            clientUpdatedAt: Value(_clock().toUtc()),
            syncState: Value(goal.userId == null ? 'local_only' : 'pending'),
          ),
        );
        if (goal.userId != null) await _enqueue(id, 'upsert');
      });

  /// Removes the goal here and, for account goals, queues the server delete.
  Future<void> delete(String id) => _db.transaction(() async {
    final goal = await (_db.select(
      _db.goals,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (goal == null) return;
    await (_db.delete(_db.goals)..where((t) => t.id.equals(id))).go();
    await (_db.delete(_db.syncQueue)..where(
          (t) =>
              t.entityType.equals('goal') &
              t.entityId.equals(id) &
              t.operation.equals('upsert'),
        ))
        .go();
    if (goal.userId != null) await _enqueue(id, 'delete');
  });

  Future<void> _enqueue(String goalId, String op) => _db
      .into(_db.syncQueue)
      .insert(
        SyncQueueCompanion.insert(
          entityType: 'goal',
          entityId: goalId,
          operation: op,
          nextAttemptAt: _clock().toUtc(),
        ),
        // A newer edit replaces a waiting one; the job reads the latest row.
        onConflict: DoUpdate(
          (_) => SyncQueueCompanion(
            attempts: const Value(0),
            state: const Value('pending'),
            nextAttemptAt: Value(_clock().toUtc()),
          ),
          target: [
            _db.syncQueue.entityType,
            _db.syncQueue.entityId,
            _db.syncQueue.operation,
          ],
        ),
      );
}
