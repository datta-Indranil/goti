import 'package:drift/drift.dart';

import '../../analytics/data/best_efforts_store.dart';
import '../../analytics/domain/best_efforts.dart';
import '../../core/database/app_database.dart';
import '../domain/location_sample.dart';
import '../domain/track_processor.dart';

/// An activity left in `recording` or `paused` state by a crash or OS kill.
class InterruptedSession {
  const InterruptedSession({
    required this.activity,
    required this.samples,
    required this.events,
  });

  final LocalActivity activity;
  final List<LocationSample> samples;
  final List<RecordingEvent> events;

  int get nextSeq => samples.isEmpty ? 0 : samples.last.seq + 1;
}

/// Sync operations queued for an activity.
abstract final class SyncOp {
  static const upload = 'upload';
  static const update = 'update';
  static const delete = 'delete';
}

/// Local persistence for recordings. Raw samples are written as they arrive
/// and never modified; finishing writes the processed result and, for
/// signed-in users, queues the upload in the same transaction.
class RecordingRepository {
  RecordingRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  DateTime get _nowUtc => _clock().toUtc();

  Future<void> createActivity({
    required String id,
    required String? userId,
    required String title,
    required DateTime start,
    required String visibility,
    String activityType = 'ride',
    String source = 'recorded',
  }) => _db
      .into(_db.activities)
      .insert(
        ActivitiesCompanion.insert(
          id: id,
          userId: Value(userId),
          title: title,
          status: 'recording',
          startTime: start.toUtc(),
          clientUpdatedAt: _nowUtc,
          visibility: Value(visibility),
          activityType: Value(activityType),
          source: Value(source),
          syncState: Value(userId == null ? 'local_only' : 'pending'),
        ),
      );

  /// Idempotent: re-writing a sample with the same seq is ignored.
  Future<void> appendSamples(
    String activityId,
    List<LocationSample> samples,
  ) async {
    if (samples.isEmpty) return;
    await _db.batch((b) {
      b.insertAll(_db.rawLocationSamples, [
        for (final s in samples)
          RawLocationSamplesCompanion.insert(
            activityId: activityId,
            seq: s.seq,
            timestampMs: s.timestampMs,
            latitude: s.latitude,
            longitude: s.longitude,
            altitude: Value(s.altitude),
            horizontalAccuracy: Value(s.horizontalAccuracy),
            verticalAccuracy: Value(s.verticalAccuracy),
            speed: Value(s.speed),
            speedAccuracy: Value(s.speedAccuracy),
            receivedAtMs: Value(s.receivedAtMs),
          ),
      ], mode: InsertMode.insertOrIgnore);
    });
  }

  Future<void> addEvent(String activityId, RecordingEvent event) =>
      _db.transaction(() async {
        await _db
            .into(_db.recordingEvents)
            .insert(
              RecordingEventsCompanion.insert(
                activityId: activityId,
                kind: event.kind.name,
                timestampMs: event.timestampMs,
                beforeSeq: event.beforeSeq,
              ),
            );
        await (_db.update(
          _db.activities,
        )..where((t) => t.id.equals(activityId))).write(
          ActivitiesCompanion(
            status: Value(
              event.kind == RecordingEventKind.pause ? 'paused' : 'recording',
            ),
          ),
        );
      });

  Future<List<LocationSample>> loadSamples(String activityId) async {
    final rows =
        await (_db.select(_db.rawLocationSamples)
              ..where((t) => t.activityId.equals(activityId))
              ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
            .get();
    return [
      for (final r in rows)
        LocationSample(
          seq: r.seq,
          timestampMs: r.timestampMs,
          latitude: r.latitude,
          longitude: r.longitude,
          altitude: r.altitude,
          horizontalAccuracy: r.horizontalAccuracy,
          verticalAccuracy: r.verticalAccuracy,
          speed: r.speed,
          speedAccuracy: r.speedAccuracy,
          receivedAtMs: r.receivedAtMs,
        ),
    ];
  }

  Future<List<RecordingEvent>> loadEvents(String activityId) async {
    final rows =
        await (_db.select(_db.recordingEvents)
              ..where((t) => t.activityId.equals(activityId))
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
    return [
      for (final r in rows)
        RecordingEvent(
          kind: r.kind == 'pause'
              ? RecordingEventKind.pause
              : RecordingEventKind.resume,
          timestampMs: r.timestampMs,
          beforeSeq: r.beforeSeq,
        ),
    ];
  }

  /// The most recent activity still marked as recording or paused, if any.
  Future<InterruptedSession?> findInterrupted() async {
    final activity =
        await (_db.select(_db.activities)
              ..where(
                (t) =>
                    t.status.isIn(const ['recording', 'paused']) &
                    t.deletedAt.isNull(),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.startTime)])
              ..limit(1))
            .getSingleOrNull();
    if (activity == null) return null;
    return InterruptedSession(
      activity: activity,
      samples: await loadSamples(activity.id),
      events: await loadEvents(activity.id),
    );
  }

  /// Stores the final statistics and processed points, then queues the upload
  /// (signed-in users only) — all in one transaction.
  Future<void> finish({
    required String activityId,
    required DateTime end,
    required TrackSummary summary,
    required List<ProcessedPoint> points,
    required Map<int, LocationSample> samplesBySeq,
    required int gpsConfigVersion,
  }) => _db.transaction(() async {
    final activity = await (_db.select(
      _db.activities,
    )..where((t) => t.id.equals(activityId))).getSingle();
    await (_db.delete(
      _db.processedPoints,
    )..where((t) => t.activityId.equals(activityId))).go();
    await _db.batch((b) {
      b.insertAll(_db.processedPoints, [
        for (final p in points)
          ProcessedPointsCompanion.insert(
            activityId: activityId,
            seq: p.seq,
            timestampMs: p.timestampMs,
            latitude: p.latitude,
            longitude: p.longitude,
            smoothedLatitude: Value(p.smoothedLatitude),
            smoothedLongitude: Value(p.smoothedLongitude),
            altitude: Value(samplesBySeq[p.seq]?.altitude),
            horizontalAccuracy: Value(samplesBySeq[p.seq]?.horizontalAccuracy),
            status: p.status.dbName,
            segment: p.segment,
            distanceM: p.distanceM,
            speedMps: Value(p.speedMps),
          ),
      ]);
    });
    await BestEffortsStore(_db).save(
      activityId,
      computeBestEfforts([
        for (final p in points)
          if (p.status == PointStatus.accepted)
            EffortPoint(
              timestampMs: p.timestampMs,
              distanceM: p.distanceM,
              segment: p.segment,
            ),
      ]),
    );
    final signedIn = activity.userId != null;
    await (_db.update(
      _db.activities,
    )..where((t) => t.id.equals(activityId))).write(
      ActivitiesCompanion(
        status: const Value('finished'),
        endTime: Value(end.toUtc()),
        elapsedMs: Value(summary.elapsedMs),
        movingMs: Value(summary.movingMs),
        distanceM: Value(summary.distanceM),
        averageSpeedMps: Value(summary.averageSpeedMps),
        maxSpeedMps: Value(summary.maxSpeedMps),
        elevationGainM: Value(summary.elevationGainM),
        elevationLossM: Value(summary.elevationLossM),
        gpsConfigVersion: Value(gpsConfigVersion),
        acceptedPoints: Value(summary.acceptedPoints),
        rejectedPoints: Value(summary.rejectedPoints),
        accuracyP50M: Value(summary.accuracyP50M),
        accuracyP95M: Value(summary.accuracyP95M),
        interruptions: Value(summary.interruptions),
        longestGapMs: Value(summary.longestGapMs),
        clientUpdatedAt: Value(_nowUtc),
        syncState: Value(signedIn ? 'pending' : 'local_only'),
      ),
    );
    if (signedIn) await _enqueue(activityId, SyncOp.upload);
  });

  /// Title, description and visibility edits. Queues a metadata update when
  /// the activity is already on (or headed to) the server.
  Future<void> updateDetails(
    String activityId, {
    required String title,
    String? description,
    required String visibility,
  }) => _db.transaction(() async {
    final activity = await (_db.select(
      _db.activities,
    )..where((t) => t.id.equals(activityId))).getSingle();
    await (_db.update(
      _db.activities,
    )..where((t) => t.id.equals(activityId))).write(
      ActivitiesCompanion(
        title: Value(title.trim()),
        description: Value(
          (description == null || description.trim().isEmpty)
              ? null
              : description.trim(),
        ),
        visibility: Value(visibility),
        clientUpdatedAt: Value(_nowUtc),
      ),
    );
    if (activity.userId != null && activity.status == 'finished') {
      final uploadQueued = await _hasJob(activityId, SyncOp.upload);
      if (!uploadQueued) await _enqueue(activityId, SyncOp.update);
    }
  });

  /// Deletes a finished activity. Local-only activities go immediately; synced
  /// ones become a tombstone until the server confirms the delete.
  Future<void> deleteActivity(String activityId) => _db.transaction(() async {
    final activity = await (_db.select(
      _db.activities,
    )..where((t) => t.id.equals(activityId))).getSingleOrNull();
    if (activity == null) return;
    final onServer =
        activity.userId != null &&
        (activity.syncState == 'synced' ||
            activity.syncedAt != null ||
            await _hasJob(activityId, SyncOp.upload));
    await (_db.delete(_db.syncQueue)..where(
          (t) =>
              t.entityId.equals(activityId) &
              t.operation.isIn(const [SyncOp.upload, SyncOp.update]),
        ))
        .go();
    if (!onServer) {
      await (_db.delete(
        _db.activities,
      )..where((t) => t.id.equals(activityId))).go();
      return;
    }
    await (_db.update(_db.activities)..where((t) => t.id.equals(activityId)))
        .write(ActivitiesCompanion(deletedAt: Value(_nowUtc)));
    await _enqueue(activityId, SyncOp.delete);
  });

  /// Discards an unfinished recording (after the user confirmed).
  Future<void> discard(String activityId) =>
      (_db.delete(_db.activities)..where((t) => t.id.equals(activityId))).go();

  Stream<LocalActivity?> watchActivity(String activityId) => (_db.select(
    _db.activities,
  )..where((t) => t.id.equals(activityId))).watchSingleOrNull();

  Future<List<ProcessedPointRow>> processedPoints(String activityId) =>
      (_db.select(_db.processedPoints)
            ..where((t) => t.activityId.equals(activityId))
            ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
          .get();

  Future<bool> _hasJob(String activityId, String op) async {
    final row =
        await (_db.select(_db.syncQueue)..where(
              (t) =>
                  t.entityType.equals('activity') &
                  t.entityId.equals(activityId) &
                  t.operation.equals(op),
            ))
            .getSingleOrNull();
    return row != null;
  }

  Future<void> _enqueue(String activityId, String op) => _db
      .into(_db.syncQueue)
      .insert(
        SyncQueueCompanion.insert(
          entityType: 'activity',
          entityId: activityId,
          operation: op,
          nextAttemptAt: _nowUtc,
        ),
        mode: InsertMode.insertOrReplace,
      );
}
