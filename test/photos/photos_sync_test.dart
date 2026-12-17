import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/core/errors/app_failure.dart';
import 'package:goti/photos/photo_processing.dart';
import 'package:goti/photos/photos_repository.dart';
import 'package:goti/sync/activity_sync_service.dart';
import 'package:goti/sync/guest_rides.dart';
import 'package:image/image.dart' as img;

import '../helpers/fake_server.dart';
import '../helpers/test_database.dart';
import 'photo_processing_test.dart' show cameraJpeg;

void main() {
  late FakeServer server;
  late AppDatabase db;
  late PhotosRepository repo;
  final now = DateTime.utc(2026, 12, 18, 8);
  var ids = 0;

  setUp(() {
    server = FakeServer();
    db = openTestDatabase();
    ids = 0;
    repo = PhotosRepository(
      db,
      remote: server,
      clock: () => now,
      newId: () => 'photo-${++ids}',
    );
  });
  tearDown(() => db.close());

  ActivitySyncService sync() => ActivitySyncService(
    db: db,
    remote: server,
    currentUserId: () => 'u1',
    clock: () => now,
    random: math.Random(1),
  );

  /// A ride of u1 already on the server.
  Future<void> syncedRide(String id) async {
    await insertActivity(db, id: id, start: now);
    await (db.update(db.activities)..where((t) => t.id.equals(id))).write(
      const ActivitiesCompanion(
        userId: Value('u1'),
        syncState: Value('synced'),
      ),
    );
    server.activities[id] = {
      'id': id,
      'user_id': 'u1',
      'upload_state': 'complete',
    };
  }

  final photo = preparePhotoSync(
    cameraJpeg(width: 640, height: 480, orientation: 1),
  );

  test('a photo of a synced ride is uploaded without metadata', () async {
    await syncedRide('r1');
    expect(await repo.add('r1', [photo]), 1);
    final report = await sync().syncPending();
    expect(report.uploaded, 1);

    const path = 'u1/r1/photo-1.jpg';
    expect(server.photoRows['photo-1']!['storage_path'], path);
    expect(server.photoRows['photo-1']!['width'], 640);
    expect(hasMetadataSegment(server.photoObjects[path]!), isFalse);
    expect(img.decodeJpg(server.photoObjects[path]!)!.exif.isEmpty, isTrue);
    final local = (await repo.watch('r1').first).single;
    expect(local.syncState, 'synced');
    expect(local.storagePath, path);
    expect(await db.select(db.syncQueue).get(), isEmpty);
  });

  test('waits for its ride to upload, without counting failures', () async {
    await insertActivity(db, id: 'r1', start: now);
    await (db.update(db.activities)..where((t) => t.id.equals('r1'))).write(
      const ActivitiesCompanion(
        userId: Value('u1'),
        syncState: Value('pending'),
      ),
    );
    await repo.add('r1', [photo]);
    await sync().syncPending();
    final job = (await db.select(db.syncQueue).get()).single;
    expect(job.attempts, 0);
    expect(job.state, 'pending');
    expect(server.photoObjects, isEmpty);

    // The ride arrives on the server; the next run sends the photo.
    await (db.update(db.activities)..where((t) => t.id.equals('r1'))).write(
      const ActivitiesCompanion(syncState: Value('synced')),
    );
    server.activities['r1'] = {'id': 'r1', 'user_id': 'u1'};
    await sync().syncPending();
    expect(server.photoRows.keys, ['photo-1']);
  });

  test('a guest ride\'s photo goes up with the ride once attached', () async {
    await insertActivity(db, id: 'g1', start: now);
    await repo.add('g1', [photo]); // queued before the ride's own upload
    expect((await repo.watch('g1').first).single.syncState, 'local_only');

    await GuestRides(db, clock: () => now).attach('u1');
    expect((await repo.watch('g1').first).single.syncState, 'pending');

    final report = await sync().syncPending();
    expect(report.uploaded, 2, reason: 'the ride, then its photo, in one run');
    expect(server.photoRows.values.single['storage_path'], 'u1/g1/photo-1.jpg');
    expect(await db.select(db.syncQueue).get(), isEmpty);
  });

  test('offline: the upload is retried later', () async {
    await syncedRide('r1');
    await repo.add('r1', [photo]);
    server.offline = const NetworkFailure();
    final report = await sync().syncPending();
    expect(report.retried, 1);
    final job = (await db.select(db.syncQueue).get()).single;
    expect(job.attempts, 1);
    expect((await repo.watch('r1').first).single.syncState, 'pending');
  });

  test('at most 10 photos per ride', () async {
    await syncedRide('r1');
    expect(await repo.add('r1', List.filled(12, photo)), 10);
    expect(() => repo.add('r1', [photo]), throwsA(isA<ValidationFailure>()));
  });

  test('deleting an uploaded photo hides it, then removes it there', () async {
    await syncedRide('r1');
    await repo.add('r1', [photo]);
    await sync().syncPending();
    final p = (await repo.watch('r1').first).single;

    await repo.delete(p);
    expect(await repo.watch('r1').first, isEmpty, reason: 'hidden at once');
    expect(server.photoRows, isNotEmpty, reason: 'not yet confirmed');

    final report = await sync().syncPending();
    expect(report.deleted, 1);
    expect(server.photoRows, isEmpty);
    expect(server.photoObjects, isEmpty);
    expect(await db.select(db.activityPhotos).get(), isEmpty);
    expect(await db.select(db.photoBlobs).get(), isEmpty);
  });

  test('deleted before it was uploaded: nothing reaches the server', () async {
    await syncedRide('r1');
    await repo.add('r1', [photo]);
    await repo.delete((await repo.watch('r1').first).single);
    await sync().syncPending();
    expect(server.photoObjects, isEmpty);
    expect(server.photoRows, isEmpty);
    expect(await db.select(db.activityPhotos).get(), isEmpty);
  });

  test(
    'a guest ride keeps photos on the device; delete is immediate',
    () async {
      await insertActivity(db, id: 'g1', start: now);
      await repo.add('g1', [photo]);
      final p = (await repo.watch('g1').first).single;
      expect(p.syncState, 'local_only');
      await repo.delete(p);
      expect(await db.select(db.activityPhotos).get(), isEmpty);
      expect(await db.select(db.syncQueue).get(), isEmpty);
    },
  );

  test('deleting the ride removes its stored photo files too', () async {
    await syncedRide('r1');
    await repo.add('r1', [photo, photo]);
    await sync().syncPending();
    // A photo added on another device, never seen here.
    server.photoObjects['u1/r1/other.jpg'] = photo.jpeg;
    server.photoRows['other'] = {
      'id': 'other',
      'activity_id': 'r1',
      'storage_path': 'u1/r1/other.jpg',
    };
    expect(server.photoObjects, hasLength(3));

    await (db.update(db.activities)..where((t) => t.id.equals('r1'))).write(
      ActivitiesCompanion(deletedAt: Value(now)),
    );
    await db
        .into(db.syncQueue)
        .insert(
          SyncQueueCompanion.insert(
            entityType: 'activity',
            entityId: 'r1',
            operation: 'delete',
            nextAttemptAt: now,
          ),
        );
    await sync().syncPending();
    expect(server.photoObjects, isEmpty);
    expect(server.photoRows, isEmpty);
    expect(await db.select(db.activityPhotos).get(), isEmpty);
  });

  test('photos from other devices appear; ones deleted elsewhere go', () async {
    await syncedRide('r1');
    await repo.add('r1', [photo]);
    await sync().syncPending(); // photo-1 is on the server
    await repo.add('r1', [photo]); // photo-2 still waiting
    server.photoRows
      ..remove('photo-1') // deleted on another device
      ..['p-elsewhere'] = {
        'id': 'p-elsewhere',
        'activity_id': 'r1',
        'storage_path': 'u1/r1/p-elsewhere.jpg',
        'width': 1200,
        'height': 900,
        'created_at': '2026-12-18T09:00:00Z',
      };
    await repo.refreshFromServer('r1');
    final list = await repo.watch('r1').first;
    expect(list.map((p) => p.id), ['photo-2', 'p-elsewhere']);
    expect(list.last.syncState, 'synced');
    expect(await repo.bytes('p-elsewhere'), isNull);
  });
}
