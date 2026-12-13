import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/analytics/data/goals_repository.dart';
import 'package:goti/analytics/domain/goals.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/gps/data/recording_repository.dart';
import 'package:goti/sync/activity_sync_service.dart';
import 'package:goti/sync/pull_service.dart';

import '../helpers/fake_server.dart';
import '../helpers/fixture_rides.dart';
import '../helpers/test_database.dart';

/// Two devices of the same user, one server.
class Device {
  Device(this.server, {this.user = 'u1'}) : db = openTestDatabase();

  final FakeServer server;
  final AppDatabase db;
  String? user;
  var now = DateTime.utc(2026, 12, 13, 8);

  ActivitySyncService get push => ActivitySyncService(
    db: db,
    remote: server,
    currentUserId: () => user,
    clock: () => now,
    random: math.Random(1),
  );

  PullService get pull =>
      PullService(db: db, remote: server, currentUserId: () => user);

  Future<LocalActivity?> activity(String id) => (db.select(
    db.activities,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
}

void main() {
  late FakeServer server;
  late Device a, b;

  setUp(() {
    server = FakeServer();
    a = Device(server);
    b = Device(server);
  });
  tearDown(() async {
    await a.db.close();
    await b.db.close();
  });

  Future<void> recordOnA(String id, {String fixture = 'hilly'}) async {
    await FixtureRide.load(fixture).recordInto(
      a.db,
      id: id,
      start: DateTime.utc(2026, 12, 12, 7),
      userId: 'u1',
      title: 'Hill repeats',
    );
    final report = await a.push.syncPending();
    expect(report.uploaded, 1);
  }

  test('a ride recorded on one device appears on the other', () async {
    await recordOnA('r1');
    final report = await b.pull.pull();
    expect(report.added, 1);

    final onB = (await b.activity('r1'))!;
    final onA = (await a.activity('r1'))!;
    expect(onB.title, 'Hill repeats');
    expect(onB.distanceM, onA.distanceM);
    expect(
      onB.movingMs,
      (onA.movingMs ~/ 1000) * 1000,
      reason: 'whole seconds',
    );
    expect(onB.syncState, 'synced');
    expect(onB.pointsState, 'remote');

    final effortsA = await a.db.select(a.db.bestEfforts).get();
    final effortsB = await b.db.select(b.db.bestEfforts).get();
    expect(
      effortsB.map((e) => (e.distanceM, e.elapsedMs)),
      effortsA.map((e) => (e.distanceM, e.elapsedMs)),
      reason: 'best efforts come from the recording device',
    );
    expect(
      await b.db.select(b.db.processedPoints).get(),
      isEmpty,
      reason: 'tracks download only when opened',
    );

    expect((await b.pull.pull()).added, 0, reason: 'the cursor moved on');
  });

  test('opening a pulled ride downloads its track', () async {
    await recordOnA('r1');
    await b.pull.pull();
    expect(await b.pull.ensureTrack('r1'), isTrue);

    final onB = (await b.activity('r1'))!;
    expect(onB.pointsState, 'downloaded');
    final pointsA = await a.db.select(a.db.processedPoints).get();
    final pointsB = await b.db.select(b.db.processedPoints).get();
    expect(pointsB.length, pointsA.length);
    final accepted = pointsB.where((p) => p.status == 'accepted').toList();
    // Distance along the track is recomputed from raw positions for charts;
    // it stays close to the recorded total.
    expect(
      accepted.last.distanceM,
      closeTo(onB.distanceM, onB.distanceM * 0.05),
    );
    expect(await b.pull.ensureTrack('r1'), isTrue, reason: 'idempotent');
  });

  test('offline: the track download waits, nothing breaks', () async {
    await recordOnA('r1');
    await b.pull.pull();
    server.offline = const SocketException('offline');
    expect(await b.pull.ensureTrack('r1'), isFalse);
    expect((await b.activity('r1'))!.pointsState, 'remote');
  });

  test(
    'a title edited on one device reaches the other (last writer wins)',
    () async {
      await recordOnA('r1');
      await b.pull.pull();
      b.now = DateTime.utc(2026, 12, 13, 9);
      await RecordingRepository(
        b.db,
        clock: () => b.now,
      ).updateDetails('r1', title: 'Renamed on B', visibility: 'public');
      expect((await b.push.syncPending()).updated, 1);

      final report = await a.pull.pull();
      expect(report.updated, 1);
      final onA = (await a.activity('r1'))!;
      expect(onA.title, 'Renamed on B');
      expect(onA.visibility, 'public');
    },
  );

  test('a delete on one device removes the ride on the other', () async {
    await recordOnA('r1');
    await b.pull.pull();
    await RecordingRepository(a.db, clock: () => a.now).deleteActivity('r1');
    expect((await a.push.syncPending()).deleted, 1);
    expect(await a.activity('r1'), isNull);
    expect(server.pointsById['r1'], isNull, reason: 'points go with it');

    final report = await b.pull.pull();
    expect(report.removed, 1);
    expect(await b.activity('r1'), isNull);
  });

  test('unsent edits survive a delete from elsewhere as a conflict', () async {
    await recordOnA('r1');
    await b.pull.pull();
    // B edits while offline…
    await RecordingRepository(
      b.db,
      clock: () => b.now,
    ).updateDetails('r1', title: 'Edited offline', visibility: 'private');
    // …meanwhile A deletes the ride.
    await RecordingRepository(a.db, clock: () => a.now).deleteActivity('r1');
    await a.push.syncPending();

    final report = await b.pull.pull();
    expect(report.conflicts, 1);
    final onB = (await b.activity('r1'))!;
    expect(onB.title, 'Edited offline', reason: 'nothing lost');
    expect(onB.syncState, 'deleted_elsewhere');
    expect(
      await b.db.select(b.db.syncQueue).get(),
      isEmpty,
      reason: 'the stale edit is not sent to a deleted ride',
    );
  });

  test('cursor never skips rows that share a timestamp', () async {
    server.sameTimestamp = true;
    for (final id in ['r1', 'r2', 'r3']) {
      await FixtureRide.load('spikes').recordInto(
        a.db,
        id: id,
        start: DateTime.utc(2026, 12, 12, 7),
        userId: 'u1',
      );
    }
    await a.push.syncPending();
    final pull = PullService(
      db: b.db,
      remote: server,
      currentUserId: () => 'u1',
      pageSize: 1,
    );
    final report = await pull.pull();
    expect(report.added, 3);
  });

  test('pulled rides are never mixed into another account', () async {
    await recordOnA('r1');
    b.user = 'u2';
    expect((await b.pull.pull()).added, 0);
    b.user = null;
    expect((await b.pull.pull()).added, 0);
  });

  test('goals follow the user across devices, including deletes', () async {
    final goalsA = GoalsRepository(a.db, clock: () => a.now);
    final id = await goalsA.create(
      userId: 'u1',
      type: GoalType.distance,
      period: GoalPeriod.week,
      target: 100000,
    );
    await a.push.syncPending();
    expect((await a.db.select(a.db.goals).getSingle()).syncState, 'synced');

    await b.pull.pull();
    final onB = await b.db.select(b.db.goals).getSingle();
    expect(onB.id, id);
    expect(onB.targetValue, 100000);

    b.now = DateTime.utc(2026, 12, 13, 10);
    await GoalsRepository(b.db, clock: () => b.now).updateTarget(id, 150000);
    await b.push.syncPending();
    await a.pull.pull();
    expect((await a.db.select(a.db.goals).getSingle()).targetValue, 150000);

    await GoalsRepository(b.db, clock: () => b.now).delete(id);
    await b.push.syncPending();
    await a.pull.pull();
    expect(await a.db.select(a.db.goals).get(), isEmpty);
  });

  test('an unsent local goal edit is not overwritten by a pull', () async {
    final id = await GoalsRepository(a.db, clock: () => a.now).create(
      userId: 'u1',
      type: GoalType.rideCount,
      period: GoalPeriod.month,
      target: 10,
    );
    await a.push.syncPending();
    await b.pull.pull();
    await GoalsRepository(b.db, clock: () => b.now).updateTarget(id, 12);
    // A changes it too and pushes first.
    a.now = DateTime.utc(2026, 12, 13, 11);
    await GoalsRepository(a.db, clock: () => a.now).updateTarget(id, 20);
    await a.push.syncPending();
    await b.pull.pull();
    expect(
      (await b.db.select(b.db.goals).getSingle()).targetValue,
      12,
      reason: 'local change still queued',
    );
  });

  test('goal of a guest stays on the device', () async {
    await GoalsRepository(a.db, clock: () => a.now).create(
      userId: null,
      type: GoalType.distance,
      period: GoalPeriod.year,
      target: 1000000,
    );
    await a.push.syncPending();
    expect(server.goals, isEmpty);
    expect((await a.db.select(a.db.goals).getSingle()).syncState, 'local_only');
  });
}
