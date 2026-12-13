import 'package:drift/drift.dart';

import '../core/database/app_database.dart';
import '../core/streams.dart';

class SyncOverview {
  const SyncOverview({
    required this.pending,
    required this.failed,
    required this.conflicts,
  });

  static const empty = SyncOverview(pending: 0, failed: 0, conflicts: 0);

  final int pending;
  final int failed;
  final int conflicts;

  int get issues => failed + conflicts;
}

enum SyncIssueKind { failedUpload, failedGoal, deletedElsewhere }

class SyncIssue {
  const SyncIssue({
    required this.kind,
    required this.entityId,
    required this.title,
    this.jobId,
    this.error,
    this.attempts = 0,
  });

  final SyncIssueKind kind;
  final String entityId;
  final String title;
  final int? jobId;
  final String? error;
  final int attempts;
}

/// What is waiting to sync and what needs the user's attention. Failed jobs
/// are never retried on their own; the user retries or gives up on them here.
class SyncStatusRepository {
  SyncStatusRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  Stream<SyncOverview> watchOverview() {
    final jobs = _db.select(_db.syncQueue).watch();
    final conflicts = (_db.select(
      _db.activities,
    )..where((t) => t.syncState.equals('deleted_elsewhere'))).watch();
    return combineLatest2(
      jobs,
      conflicts,
      (j, c) => SyncOverview(
        pending: j.where((x) => x.state == 'pending').length,
        failed: j.where((x) => x.state == 'failed').length,
        conflicts: c.length,
      ),
    );
  }

  Stream<List<SyncIssue>> watchIssues() {
    final failed = (_db.select(
      _db.syncQueue,
    )..where((t) => t.state.equals('failed'))).watch();
    final conflictsChanged = (_db.select(
      _db.activities,
    )..where((t) => t.syncState.equals('deleted_elsewhere'))).watch();
    return switchMap(
      combineLatest2(failed, conflictsChanged, (j, _) => j),
      (jobs) => Stream.fromFuture(_issues(jobs)),
    );
  }

  Future<List<SyncIssue>> _issues(List<SyncJobRow> jobs) async {
    {
      final issues = <SyncIssue>[];
      for (final j in jobs) {
        String title;
        if (j.entityType == 'activity') {
          final a = await (_db.select(
            _db.activities,
          )..where((t) => t.id.equals(j.entityId))).getSingleOrNull();
          title = a?.title ?? 'Deleted activity';
        } else {
          title = 'Goal';
        }
        issues.add(
          SyncIssue(
            kind: j.entityType == 'activity'
                ? SyncIssueKind.failedUpload
                : SyncIssueKind.failedGoal,
            entityId: j.entityId,
            title: title,
            jobId: j.id,
            error: j.lastError,
            attempts: j.attempts,
          ),
        );
      }
      final conflicts = await (_db.select(
        _db.activities,
      )..where((t) => t.syncState.equals('deleted_elsewhere'))).get();
      for (final a in conflicts) {
        issues.add(
          SyncIssue(
            kind: SyncIssueKind.deletedElsewhere,
            entityId: a.id,
            title: a.title,
          ),
        );
      }
      return issues;
    }
  }

  /// Puts a failed job back in the queue, due now.
  Future<void> retry(int jobId) => _db.transaction(() async {
    final job = await (_db.select(
      _db.syncQueue,
    )..where((t) => t.id.equals(jobId))).getSingleOrNull();
    if (job == null) return;
    await (_db.update(_db.syncQueue)..where((t) => t.id.equals(jobId))).write(
      SyncQueueCompanion(
        state: const Value('pending'),
        attempts: const Value(0),
        nextAttemptAt: Value(_clock().toUtc()),
      ),
    );
    if (job.entityType == 'activity') {
      await (_db.update(_db.activities)
            ..where((t) => t.id.equals(job.entityId)))
          .write(const ActivitiesCompanion(syncState: Value('pending')));
    }
  });

  /// Gives up on a failed job. The ride stays on this device, marked as not
  /// in the account.
  Future<void> giveUp(int jobId) => _db.transaction(() async {
    final job = await (_db.select(
      _db.syncQueue,
    )..where((t) => t.id.equals(jobId))).getSingleOrNull();
    if (job == null) return;
    await (_db.delete(_db.syncQueue)..where((t) => t.id.equals(jobId))).go();
    if (job.entityType == 'activity') {
      await (_db.update(_db.activities)
            ..where((t) => t.id.equals(job.entityId)))
          .write(const ActivitiesCompanion(syncState: Value('local_only')));
    }
  });

  /// A ride deleted on another device while it had unsent changes here:
  /// keep it as a device-only ride, or delete it here too.
  Future<void> resolveDeletedElsewhere(
    String activityId, {
    required bool keep,
  }) => keep
      ? (_db.update(
          _db.activities,
        )..where((t) => t.id.equals(activityId))).write(
          const ActivitiesCompanion(
            userId: Value(null),
            syncState: Value('local_only'),
            pointsState: Value('local'),
          ),
        )
      : (_db.delete(
          _db.activities,
        )..where((t) => t.id.equals(activityId))).go();
}
