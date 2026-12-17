import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:logging/logging.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../core/database/app_database.dart';
import '../core/errors/app_failure.dart';
import '../analytics/data/best_efforts_store.dart';
import 'sync_remote.dart';

class SyncReport {
  int uploaded = 0;
  int updated = 0;
  int deleted = 0;
  int retried = 0;
  int failed = 0;

  /// True when the session was rejected; sync waits for the user to sign in.
  bool authRequired = false;

  @override
  String toString() =>
      'SyncReport(uploaded: $uploaded, updated: $updated, deleted: $deleted, '
      'retried: $retried, failed: $failed, authRequired: $authRequired)';
}

enum _Outcome { retry, fail, stop }

/// Drains the outbox (`sync_queue`): uploads finished activities, pushes
/// metadata edits, goals and deletes. Every step is idempotent, so a crash or
/// a lost response at any point just repeats the job (docs/OFFLINE_SYNC.md
/// §2).
///
/// A local activity is never removed because of sync; only a user's own
/// delete, confirmed by the server, removes it.
class ActivitySyncService {
  ActivitySyncService({
    required this._db,
    required this._remote,
    required this._currentUserId,
    DateTime Function()? clock,
    math.Random? random,
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? math.Random();

  static final _log = Logger('sync');
  static const pointChunk = 1000;
  static const maxAttempts = 10;
  static const baseBackoff = Duration(seconds: 30);
  static const maxBackoff = Duration(hours: 1);

  final AppDatabase _db;
  final SyncRemote? _remote;
  final String? Function() _currentUserId;
  final DateTime Function() _clock;
  final math.Random _random;
  Future<SyncReport>? _running;

  /// Runs due jobs one at a time. Concurrent calls share the same run.
  Future<SyncReport> syncPending() => _running ??= _run().whenComplete(() {
    _running = null;
  });

  Future<SyncReport> _run() async {
    final report = SyncReport();
    final remote = _remote;
    final userId = _currentUserId();
    if (remote == null || userId == null) return report;

    final now = _clock().toUtc();
    // A photo waits for its ride; when that ride uploads later in the same
    // run, one more pass sends the photo right away.
    for (var pass = 0; pass < 2; pass++) {
      final before = report.uploaded;
      final waited = await _pass(remote, userId, now, report);
      if (report.authRequired || !waited || report.uploaded == before) break;
    }
    return report;
  }

  /// Runs every due job once. Returns true when some job had to wait.
  Future<bool> _pass(
    SyncRemote remote,
    String userId,
    DateTime now,
    SyncReport report,
  ) async {
    var waited = false;
    final jobs =
        await (_db.select(_db.syncQueue)
              ..where(
                (t) =>
                    t.state.equals('pending') &
                    t.nextAttemptAt.isSmallerOrEqualValue(now),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();

    for (final job in jobs) {
      try {
        final done = await _runJob(remote, userId, job);
        if (done == null) waited = true;
        if (done != null) {
          await (_db.delete(
            _db.syncQueue,
          )..where((t) => t.id.equals(job.id))).go();
          switch (done) {
            case 'upload':
              report.uploaded++;
            case 'update':
              report.updated++;
            case 'delete':
              report.deleted++;
          }
        }
      } on Object catch (error, stack) {
        final outcome = _classify(error);
        if (outcome == _Outcome.stop) {
          report.authRequired = true;
          return false;
        }
        final attempts = job.attempts + 1;
        final giveUp = outcome == _Outcome.fail || attempts >= maxAttempts;
        _log.warning(
          'Sync job ${job.id} failed (${giveUp ? 'giving up' : 'will retry'})',
          error,
          stack,
        );
        await (_db.update(
          _db.syncQueue,
        )..where((t) => t.id.equals(job.id))).write(
          SyncQueueCompanion(
            attempts: Value(attempts),
            lastError: Value(_describe(error)),
            state: Value(giveUp ? 'failed' : 'pending'),
            nextAttemptAt: Value(now.add(_backoff(attempts))),
          ),
        );
        if (giveUp) {
          report.failed++;
          if (job.entityType == 'activity') {
            await _setSyncState(job.entityId, 'failed');
          }
        } else {
          report.retried++;
        }
      }
    }
    return waited;
  }

  /// Returns the operation name when the job is complete (or obsolete), or
  /// null to leave it queued (e.g. it belongs to another account).
  Future<String?> _runJob(
    SyncRemote remote,
    String userId,
    SyncJobRow job,
  ) async {
    if (job.entityType == 'goal') return _runGoalJob(remote, userId, job);
    if (job.entityType == 'route') return _runRouteJob(remote, userId, job);
    if (job.entityType == 'photo') return _runPhotoJob(remote, userId, job);
    final activity = await (_db.select(
      _db.activities,
    )..where((t) => t.id.equals(job.entityId))).getSingleOrNull();

    if (job.operation == 'delete') {
      if (activity != null && activity.userId != userId) return null;
      // Stored photo files aren't removed by the database, so they go first
      // (rows from the server, which include other devices' photos, and
      // ours). If the delete below fails, the retry finds them again.
      final paths = <String>{
        for (final r in await remote.activityPhotos(job.entityId))
          r['storage_path']! as String,
        for (final p in await (_db.select(
          _db.activityPhotos,
        )..where((t) => t.activityId.equals(job.entityId))).get())
          ?p.storagePath,
      };
      if (paths.isNotEmpty) await remote.removePhotoObjects(paths.toList());
      await remote.deleteActivity(job.entityId);
      await (_db.delete(
        _db.activities,
      )..where((t) => t.id.equals(job.entityId))).go();
      return 'delete';
    }

    if (activity == null || activity.deletedAt != null) return job.operation;
    if (activity.userId != userId) return null; // another account's ride

    if (job.operation == 'update') {
      await remote.updateActivity(activity.id, {
        'title': activity.title,
        'description': activity.description,
        'visibility': activity.visibility,
        'client_updated_at': activity.clientUpdatedAt.toUtc().toIso8601String(),
      });
      return 'update';
    }

    // upload
    final points =
        await (_db.select(_db.processedPoints)
              ..where((t) => t.activityId.equals(activity.id))
              ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
            .get();
    await remote.upsertActivity(activityRow(activity, points.length));
    for (var i = 0; i < points.length; i += pointChunk) {
      final end = math.min(i + pointChunk, points.length);
      await remote.upsertPoints([
        for (final p in points.sublist(i, end)) pointRow(activity, p),
      ]);
    }
    final efforts = await (_db.select(
      _db.bestEfforts,
    )..where((t) => t.activityId.equals(activity.id))).get();
    await remote.upsertStatistics(statisticsRow(activity, efforts));
    await remote.finalize(activity.id, points.length);
    await (_db.update(
      _db.activities,
    )..where((t) => t.id.equals(activity.id))).write(
      ActivitiesCompanion(
        syncState: const Value('synced'),
        syncedAt: Value(_clock().toUtc()),
      ),
    );
    return 'upload';
  }

  /// `public.activities` row for [a]. Times are whole seconds, and moving time
  /// never exceeds elapsed time (a database CHECK constraint).
  static Map<String, Object?> activityRow(LocalActivity a, int pointCount) {
    final elapsedS = a.elapsedMs ~/ 1000;
    final movingS = math.min(a.movingMs ~/ 1000, elapsedS);
    return {
      'id': a.id,
      'user_id': a.userId,
      'title': a.title,
      'description': a.description,
      'activity_type': a.activityType,
      'source': a.source,
      'start_time': a.startTime.toUtc().toIso8601String(),
      'end_time': (a.endTime ?? a.startTime).toUtc().toIso8601String(),
      'elapsed_time_s': elapsedS,
      'moving_time_s': movingS,
      'distance_m': a.distanceM,
      'average_speed_mps': a.averageSpeedMps,
      'max_speed_mps': a.maxSpeedMps,
      'elevation_gain_m': a.elevationGainM,
      'calories_estimate': a.caloriesEstimate,
      'visibility': a.visibility,
      'point_count': pointCount,
      'client_updated_at': a.clientUpdatedAt.toUtc().toIso8601String(),
    };
  }

  static Map<String, Object?> pointRow(LocalActivity a, ProcessedPointRow p) =>
      {
        'activity_id': a.id,
        'user_id': a.userId,
        'seq': p.seq,
        'recorded_at': DateTime.fromMillisecondsSinceEpoch(
          p.timestampMs,
          isUtc: true,
        ).toIso8601String(),
        'latitude': p.latitude,
        'longitude': p.longitude,
        'altitude': p.altitude,
        'horizontal_accuracy': p.horizontalAccuracy,
        'speed': p.speedMps,
        'processing_status': p.status,
        'segment': p.segment,
      };

  static Map<String, Object?> statisticsRow(
    LocalActivity a, [
    List<BestEffortRow> efforts = const [],
  ]) => {
    'activity_id': a.id,
    'user_id': a.userId,
    'accepted_points': a.acceptedPoints,
    'rejected_points': a.rejectedPoints,
    'accuracy_p50_m': a.accuracyP50M,
    'accuracy_p95_m': a.accuracyP95M,
    'interruptions': a.interruptions,
    'longest_gap_s': a.longestGapMs ~/ 1000,
    'algorithm_version': a.gpsConfigVersion ?? 1,
    'best_efforts': BestEffortsStore.toServerJson(efforts),
  };

  Future<String?> _runGoalJob(
    SyncRemote remote,
    String userId,
    SyncJobRow job,
  ) async {
    final goal = await (_db.select(
      _db.goals,
    )..where((t) => t.id.equals(job.entityId))).getSingleOrNull();
    if (job.operation == 'delete') {
      if (goal != null) return 'delete'; // recreated since; nothing to delete
      await remote.deleteGoal(job.entityId, _clock().toUtc());
      return 'delete';
    }
    if (goal == null) return 'update'; // deleted meanwhile; the delete job runs
    if (goal.userId != userId) return null;
    await remote.upsertGoal(goalRow(goal));
    await (_db.update(_db.goals)..where((t) => t.id.equals(goal.id))).write(
      const GoalsCompanion(syncState: Value('synced')),
    );
    return 'update';
  }

  Future<String?> _runRouteJob(
    SyncRemote remote,
    String userId,
    SyncJobRow job,
  ) async {
    final route = await (_db.select(
      _db.savedRoutes,
    )..where((t) => t.id.equals(job.entityId))).getSingleOrNull();
    if (job.operation == 'delete') {
      if (route != null && route.userId != userId) return null;
      await remote.deleteRoute(job.entityId, _clock().toUtc());
      // The server confirmed: the local tombstone can go.
      await (_db.delete(
        _db.savedRoutes,
      )..where((t) => t.id.equals(job.entityId))).go();
      return 'delete';
    }
    if (route == null || route.deletedAt != null) return 'update';
    if (route.userId != userId) return null;
    await remote.upsertRoute(routeRow(route));
    final points =
        await (_db.select(_db.routePoints)
              ..where((t) => t.routeId.equals(route.id))
              ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
            .get();
    for (var i = 0; i < points.length; i += pointChunk) {
      await remote.upsertRoutePoints([
        for (final p in points.skip(i).take(pointChunk))
          {
            'route_id': p.routeId,
            'user_id': userId,
            'seq': p.seq,
            'latitude': p.latitude,
            'longitude': p.longitude,
            'elevation': p.elevation,
          },
      ]);
    }
    // Last: the point count tells other devices the route is complete.
    await remote.upsertRoute({
      ...routeRow(route),
      'point_count': points.length,
    });
    await (_db.update(_db.savedRoutes)..where((t) => t.id.equals(route.id)))
        .write(const SavedRoutesCompanion(syncState: Value('synced')));
    return 'update';
  }

  /// Uploads a photo once its ride is on the server, or removes it there.
  Future<String?> _runPhotoJob(
    SyncRemote remote,
    String userId,
    SyncJobRow job,
  ) async {
    final photo = await (_db.select(
      _db.activityPhotos,
    )..where((t) => t.id.equals(job.entityId))).getSingleOrNull();
    if (photo == null) return job.operation; // already gone
    final activity = await (_db.select(
      _db.activities,
    )..where((t) => t.id.equals(photo.activityId))).getSingleOrNull();
    if (activity != null &&
        activity.userId != null &&
        activity.userId != userId) {
      return null; // another account's ride
    }
    final path =
        photo.storagePath ?? '$userId/${photo.activityId}/${photo.id}.jpg';

    if (job.operation == 'delete') {
      await remote.deletePhoto(photo.id, path);
      await (_db.delete(
        _db.activityPhotos,
      )..where((t) => t.id.equals(photo.id))).go();
      return 'delete';
    }

    if (photo.deletedAt != null || photo.syncState == 'synced') return 'upload';
    if (activity == null || activity.deletedAt != null) return 'upload';
    // Wait (without counting a failure) until the ride itself is uploaded.
    if (activity.userId == null || activity.syncState != 'synced') return null;
    final blob = await (_db.select(
      _db.photoBlobs,
    )..where((t) => t.photoId.equals(photo.id))).getSingleOrNull();
    if (blob == null) return 'upload';
    await remote.uploadPhoto(path, blob.jpeg);
    await remote.insertPhoto({
      'id': photo.id,
      'activity_id': photo.activityId,
      'user_id': userId,
      'storage_path': path,
      'width': photo.width,
      'height': photo.height,
    });
    await (_db.update(
      _db.activityPhotos,
    )..where((t) => t.id.equals(photo.id))).write(
      ActivityPhotosCompanion(
        storagePath: Value(path),
        syncState: const Value('synced'),
      ),
    );
    return 'upload';
  }

  static Map<String, Object?> routeRow(LocalRoute r) => {
    'id': r.id,
    'user_id': r.userId,
    'name': r.name,
    'description': r.description,
    'source': r.source,
    'distance_m': r.distanceM,
    'elevation_gain_m': r.elevationGainM,
    'elevation_loss_m': r.elevationLossM,
    'difficulty': r.difficulty,
    'visibility': r.visibility,
    'client_updated_at': r.clientUpdatedAt.toUtc().toIso8601String(),
  };

  static Map<String, Object?> goalRow(LocalGoal g) => {
    'id': g.id,
    'user_id': g.userId,
    'goal_type': g.goalType,
    'period': g.period,
    'target_value': g.targetValue,
    'activity_type': g.activityType,
    'starts_on': g.startsOn,
    'ends_on': g.endsOn,
    'archived_at': g.archivedAt?.toUtc().toIso8601String(),
    'client_updated_at': g.clientUpdatedAt.toUtc().toIso8601String(),
  };

  Future<void> _setSyncState(String activityId, String value) =>
      (_db.update(_db.activities)..where((t) => t.id.equals(activityId))).write(
        ActivitiesCompanion(syncState: Value(value)),
      );

  /// Exponential backoff with full jitter: random in [1 s, min(cap, base·2ⁿ⁻¹)).
  /// At least one second because the database stores times to the second; a
  /// shorter delay would round to "now".
  Duration _backoff(int attempts) {
    final ceilingMs = math.min(
      maxBackoff.inMilliseconds,
      baseBackoff.inMilliseconds * (1 << math.min(attempts - 1, 20)),
    );
    return Duration(
      milliseconds: 1000 + _random.nextInt(math.max(1, ceilingMs - 1000)),
    );
  }

  static _Outcome _classify(Object error) {
    if (mapDataError(error) is NetworkFailure) return _Outcome.retry;
    if (error is PostgrestException) {
      final code = error.code ?? '';
      if (code == 'PGRST301' ||
          code == '401' ||
          code == 'PGRST303' ||
          error.message.toLowerCase().contains('jwt')) {
        return _Outcome.stop;
      }
      // Constraint and data errors won't fix themselves.
      if (code.startsWith('22') || code.startsWith('23') || code == '42501') {
        return _Outcome.fail;
      }
    }
    return _Outcome.retry; // incomplete upload, rate limit, 5xx, unknown
  }

  static String _describe(Object error) => switch (error) {
    PostgrestException(:final code, :final message) => '$code: $message',
    _ => error.toString(),
  };
}
