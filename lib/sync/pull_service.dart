import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../analytics/domain/best_efforts.dart';
import '../core/database/app_database.dart';
import '../gps/domain/geo.dart';
import 'sync_remote.dart';

class PullReport {
  int added = 0;
  int updated = 0;
  int removed = 0;
  int conflicts = 0;
  int goals = 0;
  int routes = 0;

  @override
  String toString() =>
      'PullReport(added: $added, updated: $updated, removed: $removed, '
      'conflicts: $conflicts, goals: $goals, routes: $routes)';
}

/// Brings changes made on the user's other devices to this one
/// (docs/OFFLINE_SYNC.md §4). Activity summaries are pulled eagerly; tracks
/// are downloaded when an activity is opened ([ensureTrack]).
///
/// Local work always wins until it has been pushed: a row with a queued job
/// is never overwritten, and a ride deleted elsewhere while it still has
/// unsent changes here becomes a conflict for the user to resolve.
class PullService {
  PullService({
    required this._db,
    required this._remote,
    required this._currentUserId,
    this.pageSize = 200,
  });

  static final _log = Logger('pull');

  /// Rows per request (smaller in tests to exercise the cursor).
  final int pageSize;

  final AppDatabase _db;
  final SyncRemote? _remote;
  final String? Function() _currentUserId;
  Future<PullReport>? _running;

  static String activityCursorKey(String userId) => 'pull.activities.$userId';
  static String goalCursorKey(String userId) => 'pull.goals.$userId';
  static String routeCursorKey(String userId) => 'pull.routes.$userId';

  /// Pulls activities, then goals. Concurrent calls share one run.
  Future<PullReport> pull() => _running ??= _run().whenComplete(() {
    _running = null;
  });

  Future<PullReport> _run() async {
    final report = PullReport();
    final remote = _remote;
    final userId = _currentUserId();
    if (remote == null || userId == null) return report;
    await _pullActivities(remote, userId, report);
    await _pullGoals(remote, userId, report);
    await _pullRoutes(remote, userId, report);
    if (report.added +
            report.updated +
            report.removed +
            report.goals +
            report.routes >
        0) {
      _log.info('$report');
    }
    return report;
  }

  Future<SyncCursor?> _cursor(String key) async => SyncCursor.decode(
    (await (_db.select(
      _db.keyValues,
    )..where((t) => t.key.equals(key))).getSingleOrNull())?.value,
  );

  Future<void> _saveCursor(String key, SyncCursor c) => _db
      .into(_db.keyValues)
      .insertOnConflictUpdate(
        KeyValuesCompanion.insert(key: key, value: c.encode()),
      );

  Future<Set<String>> _queued(String type, Iterable<String> ids) async {
    final rows =
        await (_db.selectOnly(_db.syncQueue)
              ..addColumns([_db.syncQueue.entityId])
              ..where(
                _db.syncQueue.entityType.equals(type) &
                    _db.syncQueue.entityId.isIn(ids.toList()),
              ))
            .map((r) => r.read(_db.syncQueue.entityId)!)
            .get();
    return rows.toSet();
  }

  static DateTime _ts(Object? v) => DateTime.parse(v! as String).toUtc();
  static double _d(Object? v) => (v as num?)?.toDouble() ?? 0;
  static int _i(Object? v) => (v as num?)?.toInt() ?? 0;

  Future<void> _pullActivities(
    SyncRemote remote,
    String userId,
    PullReport report,
  ) async {
    final key = activityCursorKey(userId);
    var cursor = await _cursor(key);
    while (true) {
      final rows = await remote.activityChanges(
        userId: userId,
        after: cursor,
        limit: pageSize,
      );
      if (rows.isEmpty) break;
      final ids = [for (final r in rows) r['id'] as String];
      final newIds = <String>[];
      final existing = {
        for (final a in await (_db.select(
          _db.activities,
        )..where((t) => t.id.isIn(ids))).get())
          a.id: a,
      };
      for (final r in rows) {
        if (r['deleted_at'] == null && !existing.containsKey(r['id'])) {
          newIds.add(r['id'] as String);
        }
      }
      final stats = {
        for (final s in await remote.statistics(newIds))
          s['activity_id'] as String: s,
      };
      final queued = await _queued('activity', ids);

      await _db.transaction(() async {
        for (final r in rows) {
          final id = r['id'] as String;
          final local = existing[id];
          if (r['deleted_at'] != null) {
            await _applyTombstone(id, local, queued.contains(id), report);
          } else if (local == null) {
            await _insertRemote(r, stats[id]);
            report.added++;
          } else if (!queued.contains(id) &&
              local.deletedAt == null &&
              _ts(r['client_updated_at']).isAfter(local.clientUpdatedAt)) {
            await (_db.update(
              _db.activities,
            )..where((t) => t.id.equals(id))).write(
              ActivitiesCompanion(
                title: Value(r['title'] as String),
                description: Value(r['description'] as String?),
                visibility: Value(r['visibility'] as String),
                clientUpdatedAt: Value(_ts(r['client_updated_at'])),
                remoteUpdatedAt: Value(_ts(r['updated_at'])),
              ),
            );
            report.updated++;
          }
        }
        cursor = SyncCursor(
          rows.last['updated_at'] as String,
          rows.last['id'] as String,
        );
        await _saveCursor(key, cursor!);
      });
      if (rows.length < pageSize) break;
    }
  }

  Future<void> _applyTombstone(
    String id,
    LocalActivity? local,
    bool queued,
    PullReport report,
  ) async {
    if (local == null) return;
    final jobs = queued
        ? await (_db.select(_db.syncQueue)..where(
                (t) => t.entityType.equals('activity') & t.entityId.equals(id),
              ))
              .get()
        : const <SyncJobRow>[];
    final onlyDelete = jobs.every((j) => j.operation == 'delete');
    if (jobs.isEmpty || onlyDelete) {
      // Deleted on another device (or our own delete already reached the
      // server): the server has confirmed it, so the local copy goes.
      await (_db.delete(_db.activities)..where((t) => t.id.equals(id))).go();
      await (_db.delete(_db.syncQueue)..where(
            (t) => t.entityType.equals('activity') & t.entityId.equals(id),
          ))
          .go();
      report.removed++;
      return;
    }
    // Unsent changes here: keep the ride and let the user decide.
    await (_db.delete(_db.syncQueue)..where(
          (t) => t.entityType.equals('activity') & t.entityId.equals(id),
        ))
        .go();
    await (_db.update(_db.activities)..where((t) => t.id.equals(id))).write(
      const ActivitiesCompanion(syncState: Value('deleted_elsewhere')),
    );
    report.conflicts++;
  }

  Future<void> _insertRemote(
    Map<String, dynamic> r,
    Map<String, dynamic>? s,
  ) async {
    final id = r['id'] as String;
    final efforts = (s?['best_efforts'] as Map<String, dynamic>?) ?? const {};
    await _db
        .into(_db.activities)
        .insert(
          ActivitiesCompanion.insert(
            id: id,
            userId: Value(r['user_id'] as String),
            title: r['title'] as String,
            description: Value(r['description'] as String?),
            activityType: Value(r['activity_type'] as String),
            source: Value(r['source'] as String),
            status: 'finished',
            startTime: _ts(r['start_time']),
            endTime: Value(_ts(r['end_time'])),
            elapsedMs: Value(_i(r['elapsed_time_s']) * 1000),
            movingMs: Value(_i(r['moving_time_s']) * 1000),
            distanceM: Value(_d(r['distance_m'])),
            averageSpeedMps: Value(_d(r['average_speed_mps'])),
            maxSpeedMps: Value(_d(r['max_speed_mps'])),
            elevationGainM: Value(_d(r['elevation_gain_m'])),
            visibility: Value(r['visibility'] as String),
            syncState: const Value('synced'),
            clientUpdatedAt: _ts(r['client_updated_at']),
            pointsState: const Value('remote'),
            remoteUpdatedAt: Value(_ts(r['updated_at'])),
            acceptedPoints: Value(
              _i(s?['accepted_points'] ?? r['point_count']),
            ),
            rejectedPoints: Value(_i(s?['rejected_points'])),
            accuracyP50M: Value((s?['accuracy_p50_m'] as num?)?.toDouble()),
            accuracyP95M: Value((s?['accuracy_p95_m'] as num?)?.toDouble()),
            interruptions: Value(_i(s?['interruptions'])),
            longestGapMs: Value(_i(s?['longest_gap_s']) * 1000),
            gpsConfigVersion: Value((s?['algorithm_version'] as num?)?.toInt()),
            // The recording device computed the efforts; keep its figures.
            bestEffortsVersion: Value(
              efforts.isEmpty ? null : bestEffortsAlgorithmVersion,
            ),
          ),
          mode: InsertMode.insertOrIgnore,
        );
    for (final e in efforts.entries) {
      final distance = int.tryParse(e.key);
      final seconds = (e.value as num?)?.toDouble();
      if (distance == null || seconds == null || seconds <= 0) continue;
      await _db
          .into(_db.bestEfforts)
          .insertOnConflictUpdate(
            BestEffortsCompanion.insert(
              activityId: id,
              distanceM: distance,
              elapsedMs: (seconds * 1000).round(),
            ),
          );
    }
  }

  Future<void> _pullGoals(
    SyncRemote remote,
    String userId,
    PullReport report,
  ) async {
    final key = goalCursorKey(userId);
    var cursor = await _cursor(key);
    while (true) {
      final rows = await remote.goalChanges(
        userId: userId,
        after: cursor,
        limit: pageSize,
      );
      if (rows.isEmpty) break;
      final ids = [for (final r in rows) r['id'] as String];
      final queued = await _queued('goal', ids);
      final existing = {
        for (final g in await (_db.select(
          _db.goals,
        )..where((t) => t.id.isIn(ids))).get())
          g.id: g,
      };
      await _db.transaction(() async {
        for (final r in rows) {
          final id = r['id'] as String;
          if (queued.contains(id)) continue; // local change not pushed yet
          final local = existing[id];
          if (r['deleted_at'] != null) {
            if (local != null) {
              await (_db.delete(_db.goals)..where((t) => t.id.equals(id))).go();
              report.goals++;
            }
            continue;
          }
          final remoteTime = _ts(r['client_updated_at']);
          if (local != null && !remoteTime.isAfter(local.clientUpdatedAt)) {
            continue;
          }
          await _db
              .into(_db.goals)
              .insertOnConflictUpdate(
                GoalsCompanion.insert(
                  id: id,
                  userId: Value(r['user_id'] as String),
                  goalType: r['goal_type'] as String,
                  period: r['period'] as String,
                  targetValue: _d(r['target_value']),
                  activityType: Value(r['activity_type'] as String?),
                  startsOn: r['starts_on'] as String,
                  endsOn: Value(r['ends_on'] as String?),
                  archivedAt: Value(
                    r['archived_at'] == null ? null : _ts(r['archived_at']),
                  ),
                  clientUpdatedAt: remoteTime,
                  syncState: const Value('synced'),
                ),
              );
          report.goals++;
        }
        cursor = SyncCursor(
          rows.last['updated_at'] as String,
          rows.last['id'] as String,
        );
        await _saveCursor(key, cursor!);
      });
      if (rows.length < pageSize) break;
    }
  }

  Future<void> _pullRoutes(
    SyncRemote remote,
    String userId,
    PullReport report,
  ) async {
    final key = routeCursorKey(userId);
    var cursor = await _cursor(key);
    while (true) {
      final rows = await remote.routeChanges(
        userId: userId,
        after: cursor,
        limit: pageSize,
      );
      if (rows.isEmpty) break;
      final ids = [for (final r in rows) r['id'] as String];
      final queued = await _queued('route', ids);
      final existing = {
        for (final r in await (_db.select(
          _db.savedRoutes,
        )..where((t) => t.id.isIn(ids))).get())
          r.id: r,
      };
      // Points of new routes are fetched before the transaction (routes are
      // small, and a route without its line is useless).
      final newPoints = <String, List<Map<String, dynamic>>>{};
      for (final r in rows) {
        final id = r['id'] as String;
        if (r['deleted_at'] == null &&
            r['point_count'] != null &&
            !existing.containsKey(id)) {
          final pts = <Map<String, dynamic>>[];
          var after = -1;
          while (true) {
            final page = await remote.routePoints(id, afterSeq: after);
            pts.addAll(page);
            if (page.length < 1000) break;
            after = _i(page.last['seq']);
          }
          newPoints[id] = pts;
        }
      }
      await _db.transaction(() async {
        for (final r in rows) {
          final id = r['id'] as String;
          if (queued.contains(id)) continue;
          final local = existing[id];
          if (r['deleted_at'] != null) {
            if (local != null) {
              await (_db.delete(
                _db.savedRoutes,
              )..where((t) => t.id.equals(id))).go();
              report.routes++;
            }
            continue;
          }
          final remoteTime = _ts(r['client_updated_at']);
          if (local != null) {
            if (remoteTime.isAfter(local.clientUpdatedAt)) {
              await (_db.update(
                _db.savedRoutes,
              )..where((t) => t.id.equals(id))).write(
                SavedRoutesCompanion(
                  name: Value(r['name'] as String),
                  description: Value(r['description'] as String?),
                  visibility: Value(r['visibility'] as String),
                  clientUpdatedAt: Value(remoteTime),
                ),
              );
              report.routes++;
            }
            continue;
          }
          final pts = newPoints[id] ?? const [];
          // Still uploading elsewhere: its final write moves it past this
          // cursor again, so it is picked up then.
          if (pts.length < 2 || pts.length != _i(r['point_count'])) continue;
          await _db
              .into(_db.savedRoutes)
              .insert(
                SavedRoutesCompanion.insert(
                  id: id,
                  userId: Value(r['user_id'] as String),
                  name: r['name'] as String,
                  description: Value(r['description'] as String?),
                  source: Value(r['source'] as String),
                  distanceM: _d(r['distance_m']),
                  elevationGainM: Value(
                    (r['elevation_gain_m'] as num?)?.toDouble(),
                  ),
                  elevationLossM: Value(
                    (r['elevation_loss_m'] as num?)?.toDouble(),
                  ),
                  difficulty: Value(r['difficulty'] as String?),
                  visibility: Value(r['visibility'] as String),
                  clientUpdatedAt: remoteTime,
                  syncState: const Value('synced'),
                ),
              );
          await _db.batch((b) {
            b.insertAll(_db.routePoints, [
              for (final p in pts)
                RoutePointsCompanion.insert(
                  routeId: id,
                  seq: _i(p['seq']),
                  latitude: _d(p['latitude']),
                  longitude: _d(p['longitude']),
                  elevation: Value((p['elevation'] as num?)?.toDouble()),
                ),
            ]);
          });
          report.routes++;
        }
        cursor = SyncCursor(
          rows.last['updated_at'] as String,
          rows.last['id'] as String,
        );
        await _saveCursor(key, cursor!);
      });
      if (rows.length < pageSize) break;
    }
  }

  /// Downloads the track of an activity pulled from another device. Returns
  /// false when it can't be fetched now (offline); the summary stays usable.
  ///
  /// The server stores processed points but not the per-point distance, so
  /// the distance along the track is recomputed from accepted positions. It
  /// is used for charts only; the ride's totals and best efforts keep the
  /// recording device's figures.
  Future<bool> ensureTrack(String activityId) async {
    final remote = _remote;
    final a = await (_db.select(
      _db.activities,
    )..where((t) => t.id.equals(activityId))).getSingleOrNull();
    if (a == null) return false;
    if (a.pointsState != 'remote') return true;
    if (remote == null || a.userId == null || a.userId != _currentUserId()) {
      return false;
    }
    final rows = <Map<String, dynamic>>[];
    try {
      var after = -1;
      while (true) {
        final page = await remote.points(activityId, afterSeq: after);
        rows.addAll(page);
        if (page.length < 1000) break;
        after = _i(page.last['seq']);
      }
    } on Object catch (e) {
      _log.info('Track download postponed: $e');
      return false;
    }
    await _db.transaction(() async {
      await (_db.delete(
        _db.processedPoints,
      )..where((t) => t.activityId.equals(activityId))).go();
      var distance = 0.0;
      double? lastLat, lastLon;
      int? lastSegment;
      await _db.batch((b) {
        for (final r in rows) {
          final lat = _d(r['latitude']);
          final lon = _d(r['longitude']);
          final status = r['processing_status'] as String;
          final segment = _i(r['segment']);
          if (status == 'accepted') {
            if (lastLat != null && segment == lastSegment) {
              distance += haversineM(lastLat!, lastLon!, lat, lon);
            }
            lastLat = lat;
            lastLon = lon;
            lastSegment = segment;
          }
          b.insert(
            _db.processedPoints,
            ProcessedPointsCompanion.insert(
              activityId: activityId,
              seq: _i(r['seq']),
              timestampMs: _ts(r['recorded_at']).millisecondsSinceEpoch,
              latitude: lat,
              longitude: lon,
              altitude: Value((r['altitude'] as num?)?.toDouble()),
              horizontalAccuracy: Value(
                (r['horizontal_accuracy'] as num?)?.toDouble(),
              ),
              status: status,
              segment: segment,
              distanceM: distance,
              speedMps: Value((r['speed'] as num?)?.toDouble()),
            ),
          );
        }
      });
      await (_db.update(_db.activities)..where((t) => t.id.equals(activityId)))
          .write(const ActivitiesCompanion(pointsState: Value('downloaded')));
    });
    return true;
  }
}
