import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../../core/database/activity_scope.dart';
import '../../core/database/app_database.dart';
import '../domain/best_efforts.dart';

/// Computes and stores best efforts. New rides get them when they finish;
/// rides from before Phase 3 (or an older algorithm version) are backfilled
/// lazily from their stored processed points.
class BestEffortsStore {
  BestEffortsStore(this._db);

  static final _log = Logger('records');
  final AppDatabase _db;

  /// Replaces the stored efforts of [activityId] with [efforts]. Call inside
  /// the caller's transaction when there is one.
  Future<void> save(String activityId, List<BestEffort> efforts) async {
    await (_db.delete(
      _db.bestEfforts,
    )..where((t) => t.activityId.equals(activityId))).go();
    await _db.batch((b) {
      b.insertAll(_db.bestEfforts, [
        for (final e in efforts)
          BestEffortsCompanion.insert(
            activityId: activityId,
            distanceM: e.distanceM,
            elapsedMs: e.elapsedMs,
            startDistanceM: Value(e.startDistanceM),
            endDistanceM: Value(e.endDistanceM),
          ),
      ]);
    });
    await (_db.update(
      _db.activities,
    )..where((t) => t.id.equals(activityId))).write(
      const ActivitiesCompanion(
        bestEffortsVersion: Value(bestEffortsAlgorithmVersion),
      ),
    );
  }

  /// Recomputes efforts for one activity from its processed points.
  Future<List<BestEffort>> compute(String activityId) =>
      _db.transaction(() async {
        final rows =
            await (_db.select(_db.processedPoints)
                  ..where(
                    (t) =>
                        t.activityId.equals(activityId) &
                        t.status.equals('accepted'),
                  )
                  ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
                .get();
        final efforts = computeBestEfforts([
          for (final r in rows)
            EffortPoint(
              timestampMs: r.timestampMs,
              distanceM: r.distanceM,
              segment: r.segment,
            ),
        ]);
        await save(activityId, efforts);
        return efforts;
      });

  /// Computes efforts for finished activities that lack current ones.
  /// Activities whose track hasn't been downloaded keep the server's figures.
  Future<int> backfill(String? userId) async {
    final t = _db.activities;
    final stale =
        await (_db.select(t)..where(
              (a) =>
                  finishedFor(a, userId) &
                  a.pointsState.isNotValue('remote') &
                  (a.bestEffortsVersion.isNull() |
                      a.bestEffortsVersion.isSmallerThanValue(
                        bestEffortsAlgorithmVersion,
                      )),
            ))
            .get();
    for (final a in stale) {
      await compute(a.id);
    }
    if (stale.isNotEmpty) {
      _log.info('Computed best efforts for ${stale.length} activities');
    }
    return stale.length;
  }

  /// Best efforts of every activity visible to [userId], by activity id.
  Stream<Map<String, List<BestEffort>>> watchAll(String? userId) {
    final e = _db.bestEfforts;
    final a = _db.activities;
    final query = _db.select(e).join([
      innerJoin(a, a.id.equalsExp(e.activityId)),
    ])..where(finishedFor(a, userId));
    return query.watch().map((rows) {
      final out = <String, List<BestEffort>>{};
      for (final row in rows) {
        final r = row.readTable(e);
        (out[r.activityId] ??= []).add(_toEffort(r));
      }
      return out;
    });
  }

  Stream<List<BestEffort>> watchFor(String activityId) =>
      (_db.select(_db.bestEfforts)
            ..where((t) => t.activityId.equals(activityId))
            ..orderBy([(t) => OrderingTerm.asc(t.distanceM)]))
          .watch()
          .map((rows) => rows.map(_toEffort).toList());

  static BestEffort _toEffort(BestEffortRow r) => BestEffort(
    distanceM: r.distanceM,
    elapsedMs: r.elapsedMs,
    startDistanceM: r.startDistanceM,
    endDistanceM: r.endDistanceM,
  );

  /// `activity_statistics.best_efforts`: `{"400": seconds, …}`.
  static Map<String, double> toServerJson(List<BestEffortRow> rows) => {
    for (final r in rows) '${r.distanceM}': r.elapsedMs / 1000,
  };
}
