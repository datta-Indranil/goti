import 'dart:io';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/analytics/data/goals_repository.dart';
import 'package:goti/analytics/domain/goals.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/sync/activity_sync_service.dart';
import 'package:goti/sync/guest_rides.dart';
import 'package:goti/sync/sync_status.dart';

import '../helpers/fake_server.dart';
import '../helpers/fixture_rides.dart';
import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 12, 13, 9);
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  group('guest rides', () {
    test('nothing is offered or uploaded until the user decides', () async {
      await FixtureRide.load('hilly')
          .recordInto(db, id: 'g1', start: DateTime.utc(2026, 12, 1));
      await insertActivity(db, id: 'live', start: now, status: 'recording');
      final rides = GuestRides(db, clock: () => now);
      expect(await rides.watchPending('u1').first, 1, reason: 'finished only');
      expect(await db.select(db.syncQueue).get(), isEmpty);
    });

    test(
      '"add to my account" assigns rides and goals and uploads them',
      () async {
        final server = FakeServer();
        await FixtureRide.load('hilly')
            .recordInto(db, id: 'g1', start: DateTime.utc(2026, 12, 1));
        await GoalsRepository(db, clock: () => now).create(
          userId: null,
          type: GoalType.distance,
          period: GoalPeriod.week,
          target: 50000,
        );
        final rides = GuestRides(db, clock: () => now);
        expect(await rides.attach('u1'), 1);
        expect(await rides.watchPending('u1').first, 0);

        final report = await ActivitySyncService(
          db: db,
          remote: server,
          currentUserId: () => 'u1',
          clock: () => now,
          random: math.Random(1),
        ).syncPending();
        expect(report.uploaded, 1);
        expect(server.activities['g1']!['upload_state'], 'complete');
        expect(server.activities['g1']!['user_id'], 'u1');
        expect(server.goals, hasLength(1));
      },
    );

    test('a live listener sees the answer and new rides', () async {
      final rides = GuestRides(db, clock: () => now);
      final seen = <int>[];
      final sub = rides.watchPending('u1').listen(seen.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      await insertActivity(db, id: 'g1', start: DateTime.utc(2026, 12, 1));
      await pumpEventQueue();
      expect(seen.last, 1);
      await rides.keepLocal('u1');
      await pumpEventQueue();
      expect(seen.last, 0, reason: 'the banner disappears right away');
    });

    test('"keep on this device" is remembered per account', () async {
      await insertActivity(db, id: 'g1', start: DateTime.utc(2026, 12, 1));
      final rides = GuestRides(db, clock: () => now);
      await rides.keepLocal('u1');
      expect(await rides.watchPending('u1').first, 0);
      expect(await rides.watchPending('u2').first, 1);
      expect((await db.select(db.activities).getSingle()).userId, isNull);
    });
  });

  group('sync status', () {
    Future<void> failingUpload() async {
      await FixtureRide.load('spikes').recordInto(
        db,
        id: 'r1',
        start: DateTime.utc(2026, 12, 1),
        userId: 'u1',
        title: 'Spiky ride',
      );
      final server = FakeServer()..offline = const SocketException('down');
      // Ten failed attempts mark the job failed.
      for (var i = 0; i < 10; i++) {
        await (db.update(db.syncQueue))
            .write(SyncQueueCompanion(nextAttemptAt: Value(now)));
        await ActivitySyncService(
          db: db,
          remote: server,
          currentUserId: () => 'u1',
          clock: () => now,
          random: math.Random(i),
        ).syncPending();
      }
    }

    test('failed uploads are listed and can be retried', () async {
      await failingUpload();
      final repo = SyncStatusRepository(db, clock: () => now);
      final overview = await repo.watchOverview().first;
      expect(overview.failed, 1);
      expect(overview.pending, 0);
      final issues = await repo.watchIssues().first;
      expect(issues.single.kind, SyncIssueKind.failedUpload);
      expect(issues.single.title, 'Spiky ride');
      expect(issues.single.attempts, 10);
      expect(issues.single.error, contains('down'));
      expect((await db.select(db.activities).getSingle()).syncState, 'failed');

      await repo.retry(issues.single.jobId!);
      final job = await db.select(db.syncQueue).getSingle();
      expect(job.state, 'pending');
      expect(job.attempts, 0);
      expect((await db.select(db.activities).getSingle()).syncState, 'pending');
    });

    test('giving up keeps the ride on this device', () async {
      await failingUpload();
      final repo = SyncStatusRepository(db, clock: () => now);
      final issue = (await repo.watchIssues().first).single;
      await repo.giveUp(issue.jobId!);
      expect(await db.select(db.syncQueue).get(), isEmpty);
      final a = await db.select(db.activities).getSingle();
      expect(a.syncState, 'local_only');
      expect(await db.select(db.processedPoints).get(), isNotEmpty);
    });

    test(
      'the overview updates live as jobs fail and conflicts appear',
      () async {
        final repo = SyncStatusRepository(db, clock: () => now);
        final seen = <SyncOverview>[];
        final sub = repo.watchOverview().listen(seen.add);
        addTearDown(sub.cancel);
        await pumpEventQueue();
        expect(seen.last.issues, 0);

        await insertActivity(db, id: 'a', start: DateTime.utc(2026, 12, 1));
        await db
            .into(db.syncQueue)
            .insert(
              SyncQueueCompanion.insert(
                entityType: 'activity',
                entityId: 'a',
                operation: 'upload',
                nextAttemptAt: now,
              ),
            );
        await pumpEventQueue();
        expect(seen.last.pending, 1);

        await db
            .update(db.syncQueue)
            .write(const SyncQueueCompanion(state: Value('failed')));
        await pumpEventQueue();
        expect((seen.last.pending, seen.last.failed), (0, 1));

        await db
            .update(db.activities)
            .write(
              const ActivitiesCompanion(syncState: Value('deleted_elsewhere')),
            );
        await pumpEventQueue();
        expect(seen.last.conflicts, 1);
        expect(seen.last.issues, 2);
      },
    );

    test('the issue list updates live', () async {
      final repo = SyncStatusRepository(db, clock: () => now);
      final seen = <List<SyncIssue>>[];
      final sub = repo.watchIssues().listen(seen.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      expect(seen.last, isEmpty);
      await insertActivity(db, id: 'a', start: DateTime.utc(2026, 12, 1));
      await db
          .update(db.activities)
          .write(
            const ActivitiesCompanion(syncState: Value('deleted_elsewhere')),
          );
      await pumpEventQueue();
      expect(seen.last.single.kind, SyncIssueKind.deletedElsewhere);
      await repo.resolveDeletedElsewhere('a', keep: false);
      await pumpEventQueue();
      expect(seen.last, isEmpty);
    });

    test('a ride deleted elsewhere can be kept or deleted here', () async {
      await insertActivity(db, id: 'k', start: DateTime.utc(2026, 12, 1));
      await insertActivity(db, id: 'd', start: DateTime.utc(2026, 12, 2));
      await db
          .update(db.activities)
          .write(
            const ActivitiesCompanion(
              userId: Value('u1'),
              syncState: Value('deleted_elsewhere'),
            ),
          );
      final repo = SyncStatusRepository(db, clock: () => now);
      expect((await repo.watchOverview().first).conflicts, 2);
      await repo.resolveDeletedElsewhere('k', keep: true);
      await repo.resolveDeletedElsewhere('d', keep: false);
      final left = await db.select(db.activities).getSingle();
      expect(left.id, 'k');
      expect(left.userId, isNull);
      expect(left.syncState, 'local_only');
    });
  });
}
