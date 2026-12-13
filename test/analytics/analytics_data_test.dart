import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/analytics/data/activity_library.dart';
import 'package:goti/analytics/data/best_efforts_store.dart';
import 'package:goti/analytics/data/goals_repository.dart';
import 'package:goti/analytics/domain/best_efforts.dart';
import 'package:goti/analytics/domain/goals.dart';
import 'package:goti/core/database/app_database.dart';

import '../helpers/fixture_rides.dart';
import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  Future<void> own(String id, String? userId) =>
      (db.update(db.activities)..where((t) => t.id.equals(id))).write(
        ActivitiesCompanion(userId: Value(userId)),
      );

  group('ActivityLibrary', () {
    test('shows own and device rides, hides other accounts', () async {
      final t = DateTime.utc(2026, 12, 1);
      await insertActivity(db, id: 'mine', start: t);
      await insertActivity(
        db,
        id: 'guest',
        start: t.add(const Duration(hours: 1)),
      );
      await insertActivity(
        db,
        id: 'other',
        start: t.add(const Duration(hours: 2)),
      );
      await insertActivity(db, id: 'live', start: t, status: 'recording');
      await insertActivity(db, id: 'gone', start: t, deletedAt: t);
      await own('mine', 'u1');
      await own('other', 'u2');
      final lib = ActivityLibrary(db);

      final signedIn = await lib.watchFinished('u1').first;
      expect(signedIn.map((a) => a.id), ['guest', 'mine']);
      final guest = await lib.watchFinished(null).first;
      expect(guest.map((a) => a.id), ['guest']);
    });

    test('history query filters, searches and sorts', () async {
      final t = DateTime.utc(2026, 12, 1, 12);
      await insertActivity(db, id: 'a', start: t, distanceM: 5000);
      await insertActivity(
        db,
        id: 'b',
        start: t.add(const Duration(days: 2)),
        distanceM: 42000,
        elevationGainM: 400,
      );
      await insertActivity(
        db,
        id: 'c',
        start: t.add(const Duration(days: 5)),
        distanceM: 20000,
      );
      await (db.update(db.activities)..where((x) => x.id.equals('c'))).write(
        const ActivitiesCompanion(
          title: Value('Sunday hill loop'),
          activityType: Value('e_bike_ride'),
        ),
      );
      final all = await ActivityLibrary(db).watchFinished(null).first;
      List<String> ids(HistoryQuery q) =>
          q.apply(all).map((a) => a.id).toList();

      expect(ids(const HistoryQuery()), ['c', 'b', 'a']);
      expect(ids(const HistoryQuery(sort: HistorySort.distance)), [
        'b',
        'c',
        'a',
      ]);
      expect(ids(const HistoryQuery(sort: HistorySort.climb)).first, 'b');
      expect(ids(const HistoryQuery(text: 'HILL')), ['c']);
      expect(ids(const HistoryQuery(types: {'ride'})), ['b', 'a']);
      expect(
        ids(const HistoryQuery(minDistanceM: 10000, maxDistanceM: 30000)),
        ['c'],
      );
      final local = t.toLocal();
      expect(
        ids(
          HistoryQuery(
            from: DateTime(local.year, local.month, local.day),
            to: DateTime(local.year, local.month, local.day + 2),
          ),
        ),
        ['b', 'a'],
      );
      expect(
        const HistoryQuery(types: {'ride'}, minDistanceM: 1).filterCount,
        2,
      );
      expect(ActivityLibrary.typesIn(all), ['e_bike_ride', 'ride']);
    });
  });

  group('BestEffortsStore', () {
    test('finishing a ride stores its best efforts', () async {
      await FixtureRide.load('hilly')
          .recordInto(db, id: 'r', start: DateTime.utc(2026, 12, 1, 7));
      final ride = await db.select(db.activities).getSingle();
      expect(ride.bestEffortsVersion, bestEffortsAlgorithmVersion);
      final efforts = await BestEffortsStore(db).watchFor('r').first;
      expect(efforts.map((e) => e.distanceM), [400, 1000]);
      expect(efforts.first.startDistanceM, isNotNull);
    });

    test('backfills rides that have none and is idempotent', () async {
      await FixtureRide.load('city_stop_start')
          .recordInto(db, id: 'r', start: DateTime.utc(2026, 12, 1, 7));
      final computed = await BestEffortsStore(db).watchFor('r').first;
      // Simulate a ride saved before Phase 3.
      await db.delete(db.bestEfforts).go();
      await db
          .update(db.activities)
          .write(const ActivitiesCompanion(bestEffortsVersion: Value(null)));

      final store = BestEffortsStore(db);
      expect(await store.backfill(null), 1);
      expect(await store.backfill(null), 0);
      final again = await store.watchFor('r').first;
      expect(
        again.map((e) => (e.distanceM, e.elapsedMs)),
        computed.map((e) => (e.distanceM, e.elapsedMs)),
      );
      final all = await store.watchAll(null).first;
      expect(all.keys, ['r']);
    });

    test('server JSON uses distance keys and seconds', () {
      expect(
        BestEffortsStore.toServerJson(const [
          BestEffortRow(activityId: 'a', distanceM: 400, elapsedMs: 61500),
          BestEffortRow(activityId: 'a', distanceM: 1000, elapsedMs: 170000),
        ]),
        {'400': 61.5, '1000': 170.0},
      );
    });
  });

  group('GoalsRepository', () {
    final now = DateTime(2026, 12, 13, 9);

    test('guest goals stay local; account goals are queued', () async {
      final repo = GoalsRepository(db, clock: () => now);
      await repo.create(
        userId: null,
        type: GoalType.distance,
        period: GoalPeriod.week,
        target: 100000,
      );
      expect(await db.select(db.syncQueue).get(), isEmpty);

      final id = await repo.create(
        userId: 'u1',
        type: GoalType.rideCount,
        period: GoalPeriod.month,
        target: 12,
      );
      final jobs = await db.select(db.syncQueue).get();
      expect(jobs.single.entityType, 'goal');
      expect(jobs.single.operation, 'upsert');
      expect(jobs.single.entityId, id);

      final row = await (db.select(
        db.goals,
      )..where((t) => t.id.equals(id))).getSingle();
      expect(row.startsOn, '2026-12-13');
      expect(row.syncState, 'pending');

      final goals = await repo.watch('u1').first;
      expect(goals, hasLength(2), reason: 'device goals are visible too');
      expect(await repo.watch('u2').first, hasLength(1));
    });

    test('edits collapse into one upsert; delete replaces it', () async {
      final repo = GoalsRepository(db, clock: () => now);
      final id = await repo.create(
        userId: 'u1',
        type: GoalType.distance,
        period: GoalPeriod.year,
        target: 1000000,
      );
      await repo.updateTarget(id, 2000000);
      await repo.setArchived(id, archived: true);
      var jobs = await db.select(db.syncQueue).get();
      expect(jobs, hasLength(1));
      final row = await db.select(db.goals).getSingle();
      expect(row.targetValue, 2000000);
      expect(row.archivedAt, isNotNull);
      expect((await repo.watch('u1').first).single.archived, isTrue);

      await repo.delete(id);
      jobs = await db.select(db.syncQueue).get();
      expect(jobs.single.operation, 'delete');
      expect(await db.select(db.goals).get(), isEmpty);
    });
  });
}
