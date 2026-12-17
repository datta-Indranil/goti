import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/sync/sync_remote.dart';
import 'package:goti/sync/activity_sync_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../helpers/test_database.dart';

class FakeRemote implements SyncRemote {
  final calls = <String>[];
  final pointBatches = <int>[];
  Object? failOn; // error thrown by the next matching call
  String? failCall;

  void _maybeFail(String call) {
    if (failCall == call && failOn != null) throw failOn!;
  }

  @override
  Future<void> upsertActivity(Map<String, Object?> row) async {
    _maybeFail('activity');
    calls.add('activity');
  }

  @override
  Future<void> upsertPoints(List<Map<String, Object?>> rows) async {
    _maybeFail('points');
    calls.add('points');
    pointBatches.add(rows.length);
  }

  @override
  Future<void> upsertStatistics(Map<String, Object?> row) async =>
      calls.add('statistics');

  @override
  Future<void> finalize(String activityId, int expectedPoints) async =>
      calls.add('finalize:$expectedPoints');

  @override
  Future<void> updateActivity(
    String activityId,
    Map<String, Object?> fields,
  ) async => calls.add('update');

  @override
  Future<void> deleteActivity(String activityId) async => calls.add('delete');

  @override
  Future<void> uploadPhoto(String path, Uint8List jpeg) async =>
      calls.add('photo-file');

  @override
  Future<void> insertPhoto(Map<String, Object?> row) async =>
      calls.add('photo-row');

  @override
  Future<void> deletePhoto(String photoId, String path) async =>
      calls.add('photo-delete');

  @override
  Future<void> removePhotoObjects(List<String> paths) async =>
      calls.add('photo-files-delete');

  @override
  Future<List<Map<String, dynamic>>> activityPhotos(String activityId) async =>
      const [];

  final goals = <String, Map<String, Object?>>{};
  final deletedGoals = <String>[];

  @override
  Future<void> upsertGoal(Map<String, Object?> row) async {
    calls.add('goal');
    goals[row['id']! as String] = row;
  }

  @override
  Future<void> deleteGoal(String goalId, DateTime clientUpdatedAt) async {
    calls.add('goal-delete');
    deletedGoals.add(goalId);
  }

  @override
  Future<List<Map<String, dynamic>>> activityChanges({
    required String userId,
    SyncCursor? after,
    int limit = 200,
  }) async => const [];

  @override
  Future<List<Map<String, dynamic>>> statistics(List<String> ids) async =>
      const [];

  @override
  Future<List<Map<String, dynamic>>> points(
    String activityId, {
    int afterSeq = -1,
    int limit = 1000,
  }) async => const [];

  @override
  Future<void> upsertRoute(Map<String, Object?> row) async =>
      calls.add('route');

  @override
  Future<void> upsertRoutePoints(List<Map<String, Object?>> rows) async =>
      calls.add('route-points');

  @override
  Future<void> deleteRoute(String routeId, DateTime clientUpdatedAt) async =>
      calls.add('route-delete');

  @override
  Future<List<Map<String, dynamic>>> routeChanges({
    required String userId,
    SyncCursor? after,
    int limit = 200,
  }) async => const [];

  @override
  Future<List<Map<String, dynamic>>> routePoints(
    String routeId, {
    int afterSeq = -1,
    int limit = 1000,
  }) async => const [];

  @override
  Future<List<Map<String, dynamic>>> goalChanges({
    required String userId,
    SyncCursor? after,
    int limit = 200,
  }) async => const [];
}

void main() {
  late AppDatabase db;
  late FakeRemote remote;
  final now = DateTime.utc(2026, 12, 13, 1);
  String? user = 'u1';

  setUp(() {
    db = openTestDatabase();
    remote = FakeRemote();
    user = 'u1';
  });
  tearDown(() => db.close());

  ActivitySyncService service() => ActivitySyncService(
    db: db,
    remote: remote,
    currentUserId: () => user,
    clock: () => now,
    random: math.Random(1),
  );

  Future<void> seed({
    String owner = 'u1',
    int points = 2500,
    String op = 'upload',
  }) async {
    await db
        .into(db.activities)
        .insert(
          ActivitiesCompanion.insert(
            id: 'a1',
            userId: Value(owner),
            title: 'Morning ride',
            status: 'finished',
            startTime: now,
            endTime: Value(now.add(const Duration(hours: 1))),
            elapsedMs: const Value(3600000),
            movingMs: const Value(3500400),
            distanceM: const Value(20000),
            clientUpdatedAt: now,
            syncState: const Value('pending'),
          ),
        );
    await db.batch((b) {
      b.insertAll(db.processedPoints, [
        for (var i = 0; i < points; i++)
          ProcessedPointsCompanion.insert(
            activityId: 'a1',
            seq: i,
            timestampMs: now.millisecondsSinceEpoch + i * 1000,
            latitude: 23.78,
            longitude: 90.41,
            status: 'accepted',
            segment: 0,
            distanceM: i * 5.0,
          ),
      ]);
    });
    await db
        .into(db.syncQueue)
        .insert(
          SyncQueueCompanion.insert(
            entityType: 'activity',
            entityId: 'a1',
            operation: op,
            nextAttemptAt: now,
          ),
        );
  }

  test(
    'uploads in order: activity, point chunks, statistics, finalize',
    () async {
      await seed();
      final report = await service().syncPending();
      expect(report.uploaded, 1);
      expect(remote.calls, [
        'activity',
        'points',
        'points',
        'points',
        'statistics',
        'finalize:2500',
      ]);
      expect(remote.pointBatches, [1000, 1000, 500]);
      final a = await db.select(db.activities).getSingle();
      expect(a.syncState, 'synced');
      expect(a.syncedAt, isNotNull);
      expect(await db.select(db.syncQueue).get(), isEmpty);
    },
  );

  test('activity rows use whole seconds and never moving > elapsed', () async {
    await seed();
    final a = await db.select(db.activities).getSingle();
    final row = ActivitySyncService.activityRow(a, 2500);
    expect(row['elapsed_time_s'], 3600);
    expect(row['moving_time_s'], 3500);
    expect(row.containsKey('upload_state'), isFalse);
  });

  test('network failures are retried later; local data is untouched', () async {
    await seed();
    remote
      ..failCall = 'points'
      ..failOn = const SocketException('offline');
    final report = await service().syncPending();
    expect(report.retried, 1);
    final job = await db.select(db.syncQueue).getSingle();
    expect(job.attempts, 1);
    expect(job.state, 'pending');
    expect(job.nextAttemptAt.isAfter(now), isTrue);
    expect((await db.select(db.activities).getSingle()).syncState, 'pending');
    expect(await db.select(db.processedPoints).get(), hasLength(2500));

    // Not due yet: a second run does nothing.
    remote.failOn = null;
    expect((await service().syncPending()).uploaded, 0);
  });

  test('data errors are not retried forever', () async {
    await seed();
    remote
      ..failCall = 'activity'
      ..failOn = const PostgrestException(
        message: 'check violation',
        code: '23514',
      );
    final report = await service().syncPending();
    expect(report.failed, 1);
    expect((await db.select(db.syncQueue).getSingle()).state, 'failed');
    expect((await db.select(db.activities).getSingle()).syncState, 'failed');
  });

  test('an expired session stops the run without burning attempts', () async {
    await seed();
    remote
      ..failCall = 'activity'
      ..failOn = const PostgrestException(
        message: 'JWT expired',
        code: 'PGRST301',
      );
    final report = await service().syncPending();
    expect(report.authRequired, isTrue);
    expect((await db.select(db.syncQueue).getSingle()).attempts, 0);
  });

  test('nothing is sent while signed out or for another account', () async {
    await seed(owner: 'u2');
    expect((await service().syncPending()).uploaded, 0);
    expect(remote.calls, isEmpty);
    expect(await db.select(db.syncQueue).get(), hasLength(1));

    user = null;
    expect((await service().syncPending()).uploaded, 0);
    expect(remote.calls, isEmpty);
  });

  test('a confirmed server delete removes the local tombstone', () async {
    await seed(op: 'delete', points: 1);
    await (db.update(db.activities))
        .write(ActivitiesCompanion(deletedAt: Value(now)));
    final report = await service().syncPending();
    expect(report.deleted, 1);
    expect(remote.calls, ['delete']);
    expect(await db.select(db.activities).get(), isEmpty);
  });

  test(
    'every retry is at least one second away, whatever the jitter',
    () async {
      for (var i = 0; i < 200; i++) {
        await db.delete(db.syncQueue).go();
        await db.delete(db.activities).go();
        await seed(points: 10);
        remote
          ..failCall = 'activity'
          ..failOn = const SocketException('offline');
        await ActivitySyncService(
          db: db,
          remote: remote,
          currentUserId: () => user,
          clock: () => now,
          random: math.Random(i),
        ).syncPending();
        final job = await db.select(db.syncQueue).getSingle();
        expect(
          job.nextAttemptAt.difference(now).inSeconds,
          inInclusiveRange(1, 30),
        );
      }
    },
  );
}
