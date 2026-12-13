import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/gps/data/recording_repository.dart';
import 'package:goti/gps/domain/location_sample.dart';
import 'package:goti/gps/domain/track_processor.dart';

import '../helpers/test_database.dart';

const t0 = 1765000000000;

List<LocationSample> samples(int n, {int seqStart = 0}) => [
  for (var i = 0; i < n; i++)
    LocationSample(
      seq: seqStart + i,
      timestampMs: t0 + (seqStart + i) * 1000,
      latitude: 23.78 + (seqStart + i) * 0.00005,
      longitude: 90.41,
      horizontalAccuracy: 5,
      speed: 5,
      speedAccuracy: 0.3,
      receivedAtMs: t0 + (seqStart + i) * 1000 + 100,
    ),
];

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  final start = DateTime.fromMillisecondsSinceEpoch(t0, isUtc: true);

  setUp(() {
    db = openTestDatabase();
    repo = RecordingRepository(db, clock: () => start);
  });
  tearDown(() => db.close());

  Future<void> create(String id, {String? userId = 'u1'}) =>
      repo.createActivity(
        id: id,
        userId: userId,
        title: 'Morning ride',
        start: start,
        visibility: 'followers',
      );

  test('raw samples are stored once, in order, even if re-sent', () async {
    await create('a');
    await repo.appendSamples('a', samples(5));
    await repo.appendSamples('a', samples(5)); // retried batch
    await repo.appendSamples('a', samples(3, seqStart: 5));
    final loaded = await repo.loadSamples('a');
    expect(loaded.map((s) => s.seq), [0, 1, 2, 3, 4, 5, 6, 7]);
  });

  test(
    'an unfinished recording is found for recovery with its events',
    () async {
      await create('a');
      await repo.appendSamples('a', samples(10));
      await repo.addEvent(
        'a',
        const RecordingEvent(
          kind: RecordingEventKind.pause,
          timestampMs: t0 + 9500,
          beforeSeq: 10,
        ),
      );
      final session = await repo.findInterrupted();
      expect(session, isNotNull);
      expect(session!.activity.status, 'paused');
      expect(session.samples, hasLength(10));
      expect(session.events.single.kind, RecordingEventKind.pause);
      expect(session.nextSeq, 10);
    },
  );

  test(
    'finishing stores results and queues the upload for signed-in users',
    () async {
      await create('a');
      final raw = samples(21);
      await repo.appendSamples('a', raw);
      final processed = replay(raw, const []);
      await repo.finish(
        activityId: 'a',
        end: start.add(const Duration(seconds: 20)),
        summary: processed.summary(startMs: t0, endMs: t0 + 20000),
        points: processed.points,
        samplesBySeq: {for (final s in raw) s.seq: s},
        gpsConfigVersion: 1,
      );
      final a = await (db.select(db.activities)).getSingle();
      expect(a.status, 'finished');
      expect(a.distanceM, greaterThan(0));
      expect(a.syncState, 'pending');
      expect(await repo.processedPoints('a'), hasLength(21));
      final jobs = await db.select(db.syncQueue).get();
      expect(jobs.single.operation, SyncOp.upload);
      expect(await repo.findInterrupted(), isNull);
    },
  );

  test('guest rides stay local: no upload is queued', () async {
    await create('g', userId: null);
    final raw = samples(5);
    await repo.appendSamples('g', raw);
    final processed = replay(raw, const []);
    await repo.finish(
      activityId: 'g',
      end: start.add(const Duration(seconds: 4)),
      summary: processed.summary(startMs: t0, endMs: t0 + 4000),
      points: processed.points,
      samplesBySeq: {for (final s in raw) s.seq: s},
      gpsConfigVersion: 1,
    );
    expect(
      (await db.select(db.activities).getSingle()).syncState,
      'local_only',
    );
    expect(await db.select(db.syncQueue).get(), isEmpty);
  });

  test('discarding removes the activity and its raw samples', () async {
    await create('a');
    await repo.appendSamples('a', samples(5));
    await repo.discard('a');
    expect(await db.select(db.activities).get(), isEmpty);
    expect(await db.select(db.rawLocationSamples).get(), isEmpty);
  });

  test('deleting a local-only ride removes it at once', () async {
    await create('g', userId: null);
    await repo.deleteActivity('g');
    expect(await db.select(db.activities).get(), isEmpty);
    expect(await db.select(db.syncQueue).get(), isEmpty);
  });

  test(
    'deleting a synced ride leaves a tombstone until the server confirms',
    () async {
      await create('a');
      await (db.update(db.activities)).write(
        const ActivitiesCompanion(
          syncState: Value('synced'),
          status: Value('finished'),
        ),
      );
      await repo.deleteActivity('a');
      final a = await db.select(db.activities).getSingle();
      expect(a.deletedAt, isNotNull);
      expect(
        (await db.select(db.syncQueue).getSingle()).operation,
        SyncOp.delete,
      );
    },
  );

  test('editing details of a finished ride queues a metadata update', () async {
    await create('a');
    await (db.update(db.activities)).write(
      const ActivitiesCompanion(
        syncState: Value('synced'),
        status: Value('finished'),
      ),
    );
    await repo.updateDetails(
      'a',
      title: ' Hill repeats ',
      visibility: 'public',
    );
    final a = await db.select(db.activities).getSingle();
    expect(a.title, 'Hill repeats');
    expect(a.visibility, 'public');
    expect(
      (await db.select(db.syncQueue).getSingle()).operation,
      SyncOp.update,
    );
  });
}
