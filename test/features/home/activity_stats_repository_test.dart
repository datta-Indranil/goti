import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/features/home/data/activity_stats_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  group('weekBounds', () {
    test('starts Monday 00:00 local and spans seven days', () {
      // Thursday 2026-12-10, 15:30 local.
      final b = weekBounds(DateTime(2026, 12, 10, 15, 30));
      expect(b.start.toLocal(), DateTime(2026, 12, 7));
      expect(b.end.toLocal(), DateTime(2026, 12, 14));
      expect(b.start.isUtc, isTrue);
    });

    test('a Monday belongs to its own week; Sunday to the previous Monday', () {
      expect(
        weekBounds(DateTime(2026, 12, 7, 0, 0)).start.toLocal(),
        DateTime(2026, 12, 7),
      );
      expect(
        weekBounds(DateTime(2026, 12, 13, 23, 59)).start.toLocal(),
        DateTime(2026, 12, 7),
      );
    });

    test('crosses month and year boundaries', () {
      final b = weekBounds(DateTime(2027, 1, 1)); // Friday
      expect(b.start.toLocal(), DateTime(2026, 12, 28));
      expect(b.end.toLocal(), DateTime(2027, 1, 4));
    });
  });

  group('ActivityStatsRepository', () {
    late AppDatabase db;
    late ActivityStatsRepository repo;
    final week = weekBounds(DateTime(2026, 12, 10, 12));

    setUp(() {
      db = openTestDatabase();
      repo = ActivityStatsRepository(db);
    });
    tearDown(() => db.close());

    test('an empty database gives real zeros, not invented data', () async {
      expect(
        await repo.watchTotals(week.start, week.end).first,
        PeriodTotals.zero,
      );
      expect(await repo.watchRecent().first, isEmpty);
    });

    test(
      'totals include only finished, non-deleted rides in the window',
      () async {
        final inWeek = week.start.add(const Duration(days: 1, hours: 7));
        await insertActivity(
          db,
          id: 'a',
          start: inWeek,
          distanceM: 20000,
          movingMs: 3600000,
          elevationGainM: 120,
        );
        await insertActivity(
          db,
          id: 'b',
          start: inWeek.add(const Duration(days: 1)),
          distanceM: 5000,
          movingMs: 900000,
          elevationGainM: 10,
        );
        // Excluded:
        await insertActivity(
          db,
          id: 'old',
          start: week.start.subtract(const Duration(minutes: 1)),
        );
        await insertActivity(db, id: 'next', start: week.end);
        await insertActivity(
          db,
          id: 'live',
          start: inWeek,
          status: 'recording',
        );
        await insertActivity(
          db,
          id: 'gone',
          start: inWeek,
          deletedAt: inWeek.add(const Duration(hours: 1)),
        );

        final totals = await repo.watchTotals(week.start, week.end).first;
        expect(totals.rides, 2);
        expect(totals.distanceM, 25000);
        expect(totals.movingTime, const Duration(minutes: 75));
        expect(totals.elevationGainM, 130);
      },
    );

    test(
      'recent activities are newest first and exclude unfinished ones',
      () async {
        final t0 = DateTime.utc(2026, 12, 1, 6);
        await insertActivity(db, id: 'first', start: t0);
        await insertActivity(
          db,
          id: 'second',
          start: t0.add(const Duration(days: 1)),
        );
        await insertActivity(
          db,
          id: 'live',
          start: t0.add(const Duration(days: 2)),
          status: 'recording',
        );
        final recent = await repo.watchRecent().first;
        expect(recent.map((a) => a.id), ['second', 'first']);
      },
    );
  });
}
