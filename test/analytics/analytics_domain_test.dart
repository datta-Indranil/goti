import 'package:flutter_test/flutter_test.dart';
import 'package:goti/analytics/domain/achievements.dart';
import 'package:goti/analytics/domain/best_efforts.dart';
import 'package:goti/analytics/domain/goals.dart';
import 'package:goti/analytics/domain/periods.dart';
import 'package:goti/analytics/domain/records.dart';
import 'package:goti/analytics/domain/ride_facts.dart';

/// These tests use local calendar times, so they hold in any time zone. CI
/// also runs them with TZ=America/New_York to cover a DST change.
RideFacts ride(
  String id,
  DateTime localStart, {
  double km = 10,
  int minutes = 30,
  double climb = 50,
  String source = 'recorded',
  String type = 'ride',
}) => RideFacts(
  id: id,
  title: 'Ride $id',
  start: localStart.toUtc(),
  distanceM: km * 1000,
  movingMs: minutes * 60000,
  elapsedMs: minutes * 60000,
  elevationGainM: climb,
  averageSpeedMps: minutes == 0 ? 0 : km * 1000 / (minutes * 60),
  maxSpeedMps: 12,
  source: source,
  activityType: type,
);

void main() {
  group('periods', () {
    final now = DateTime(2026, 12, 13, 15, 30); // a Sunday

    test('7D is today and the six days before; previous is the 7 before', () {
      final w = windowFor(AnalyticsPeriod.days7, now);
      expect(
        w.current,
        DateRange(DateTime(2026, 12, 7), DateTime(2026, 12, 14)),
      );
      expect(
        w.previous,
        DateRange(DateTime(2026, 11, 30), DateTime(2026, 12, 7)),
      );
      expect(w.buckets(), hasLength(7));
      expect(w.bucket, BucketSize.day);
    });

    test('3M is 13 whole ISO weeks ending with this week', () {
      final w = windowFor(AnalyticsPeriod.months3, now);
      expect(w.current.end, DateTime(2026, 12, 14));
      expect(w.current.start, DateTime(2026, 9, 14));
      expect(w.current.start.weekday, DateTime.monday);
      expect(w.buckets(), hasLength(13));
      expect(w.previous!.start, DateTime(2026, 6, 15));
    });

    test('1Y is 12 calendar months including this one', () {
      final w = windowFor(AnalyticsPeriod.year1, now);
      expect(w.current, DateRange(DateTime(2026), DateTime(2027)));
      expect(w.previous, DateRange(DateTime(2025), DateTime(2026)));
      expect(w.buckets(), hasLength(12));
    });

    test(
      'All starts at the first activity month; yearly bars after 3 years',
      () {
        final monthly = windowFor(
          AnalyticsPeriod.all,
          now,
          firstActivity: DateTime(2025, 3, 20),
        );
        expect(monthly.previous, isNull);
        expect(monthly.bucket, BucketSize.month);
        expect(monthly.current.start, DateTime(2025, 3));
        expect(monthly.buckets(), hasLength(22));

        final yearly = windowFor(
          AnalyticsPeriod.all,
          now,
          firstActivity: DateTime(2019, 6, 1),
        );
        expect(yearly.bucket, BucketSize.year);
        expect(yearly.buckets().first, DateTime(2019));
        expect(yearly.buckets(), hasLength(8));
      },
    );

    test('daily buckets are calendar days even across DST changes', () {
      // US DST ended on 2026-11-01; Europe on 2026-10-25.
      final w = windowFor(AnalyticsPeriod.days30, DateTime(2026, 11, 15, 12));
      final b = w.buckets();
      expect(b, hasLength(30));
      for (final d in b) {
        expect((d.hour, d.minute), (0, 0), reason: '$d is not midnight');
      }
      expect(b.toSet(), hasLength(30));
    });

    test('ISO week keys', () {
      expect(isoWeekKey(DateTime(2026, 12, 13)), '2026-W50');
      expect(isoWeekKey(DateTime(2026, 12, 7)), '2026-W50');
      expect(isoWeekKey(DateTime(2027, 1, 1)), '2026-W53');
      expect(isoWeekKey(DateTime(2025, 12, 29)), '2026-W01');
    });

    test('date keys round-trip', () {
      expect(dateKey(DateTime(2026, 3, 5, 23, 59)), '2026-03-05');
      expect(parseDateKey('2026-03-05'), DateTime(2026, 3, 5));
    });
  });

  group('summarise', () {
    test('totals, previous-period totals and buckets', () {
      final now = DateTime(2026, 12, 13, 18);
      final w = windowFor(AnalyticsPeriod.days7, now);
      final s = summarise(w, [
        ride('a', DateTime(2026, 12, 13, 7), km: 20),
        ride('b', DateTime(2026, 12, 7, 0, 0), km: 5), // first instant counts
        ride('c', DateTime(2026, 12, 6, 23, 59), km: 7), // previous period
        ride('d', DateTime(2026, 11, 29, 10), km: 100), // outside both
        ride('e', DateTime(2026, 12, 14, 0, 0), km: 1), // future: outside
      ]);
      expect(s.current.rides, 2);
      expect(s.current.distanceM, 25000);
      expect(s.previous!.distanceM, 7000);
      expect(s.buckets.first.totals.distanceM, 5000);
      expect(s.buckets.last.totals.distanceM, 20000);
      expect(
        s.buckets.fold<double>(0, (a, b) => a + b.totals.distanceM),
        s.current.distanceM,
      );
      expect(relativeChange(25000, 7000), closeTo(18 / 7, 1e-12));
      expect(relativeChange(5, 0), isNull);
    });

    test('average speed is distance over moving time', () {
      final t = Totals.of([
        ride('a', DateTime(2026, 1, 1), km: 10, minutes: 30),
        ride('b', DateTime(2026, 1, 2), km: 20, minutes: 30),
      ]);
      expect(t.averageSpeedMps, closeTo(30000 / 3600, 1e-12));
      expect(t.longestRideM, 20000);
      expect(Totals.zero.averageSpeedMps, 0);
    });
  });

  group('records', () {
    test('picks the best of each kind, earliest wins ties', () {
      final rides = [
        ride('a', DateTime(2026, 1, 5), km: 40, minutes: 100, climb: 300),
        ride('b', DateTime(2026, 2, 5), km: 40, minutes: 90, climb: 800),
        ride('c', DateTime(2026, 2, 6), km: 3, minutes: 5), // too short
        ride('d', DateTime(2025, 6, 1), km: 12, minutes: 30),
      ];
      final r = computeRecords(rides, {
        'a': const [
          BestEffort(
            distanceM: 1000,
            elapsedMs: 100000,
            startDistanceM: 0,
            endDistanceM: 1000,
          ),
        ],
        'b': const [
          BestEffort(
            distanceM: 1000,
            elapsedMs: 100000,
            startDistanceM: 5,
            endDistanceM: 1005,
          ),
          BestEffort(
            distanceM: 5000,
            elapsedMs: 600000,
            startDistanceM: 0,
            endDistanceM: 5000,
          ),
        ],
      });
      expect(r.longestRide!.id, 'a', reason: 'tie → earlier ride');
      expect(r.biggestClimb!.id, 'b');
      expect(r.fastestAverage!.id, 'b', reason: 'c is under 5 km');
      expect(r.efforts.map((e) => (e.effort.distanceM, e.ride.id)), [
        (1000, 'a'),
        (5000, 'b'),
      ]);
      expect(r.bestMonth!.start, DateTime(2026, 2));
      expect(r.bestMonth!.distanceM, 43000);
      expect(r.bestYear!.start, DateTime(2026));
      expect(r.allTime.rides, 4);
    });

    test('empty', () {
      final r = computeRecords(const [], const {});
      expect(r.isEmpty, isTrue);
      expect(r.longestRide, isNull);
      expect(r.efforts, isEmpty);
      expect(r.bestMonth, isNull);
    });
  });

  group('goals', () {
    final now = DateTime(2026, 12, 13, 12); // Sunday
    Goal goal(
      GoalType type,
      GoalPeriod period,
      double target, {
      DateTime? starts,
      DateTime? ends,
      String? activityType,
    }) => Goal(
      id: 'g',
      type: type,
      period: period,
      target: target,
      startsOn: starts ?? DateTime(2026, 1, 1),
      endsOn: ends,
      activityType: activityType,
    );
    final rides = [
      ride('mon', DateTime(2026, 12, 7, 8), km: 30, climb: 200),
      ride('sun', DateTime(2026, 12, 13, 8), km: 45, climb: 100),
      ride('prev', DateTime(2026, 12, 6, 8), km: 80, climb: 900),
      ride('walk', DateTime(2026, 12, 8, 8), km: 5, type: 'walk'),
    ];

    test('weekly distance counts this ISO week only', () {
      final p = goalProgress(
        goal(GoalType.distance, GoalPeriod.week, 100000, activityType: 'ride'),
        rides,
        now,
      );
      expect(p.range, DateRange(DateTime(2026, 12, 7), DateTime(2026, 12, 14)));
      expect(p.value, 75000);
      expect(p.met, isFalse);
      expect(p.remaining, 25000);
      expect(p.fraction, 0.75);
    });

    test('ride count, longest ride and climb', () {
      expect(
        goalProgress(
          goal(GoalType.rideCount, GoalPeriod.week, 3),
          rides,
          now,
        ).met,
        isTrue,
      );
      expect(
        goalProgress(
          goal(GoalType.longestRide, GoalPeriod.month, 50000),
          rides,
          now,
        ).value,
        80000,
      );
      expect(
        goalProgress(
          goal(GoalType.elevation, GoalPeriod.year, 1000),
          rides,
          now,
        ).fraction,
        1.0,
      );
    });

    test('one-off goal includes its last day', () {
      final p = goalProgress(
        goal(
          GoalType.distance,
          GoalPeriod.once,
          100000,
          starts: DateTime(2026, 12, 6),
          ends: DateTime(2026, 12, 7),
        ),
        rides,
        now,
      );
      expect(p.value, 110000);
      expect(p.met, isTrue);
    });

    test('past periods of a weekly goal, newest first, from its start', () {
      final history = pastPeriods(
        goal(
          GoalType.distance,
          GoalPeriod.week,
          50000,
          starts: DateTime(2026, 11, 25),
        ),
        rides,
        now,
      );
      expect(history.map((h) => h.range.start), [
        DateTime(2026, 11, 30),
        DateTime(2026, 11, 23),
      ]);
      expect(history.first.met, isTrue);
      expect(history.last.value, 0);
    });
  });

  group('achievements', () {
    test('earned in order, linked to the ride that crossed the threshold', () {
      final rides = [
        for (var w = 0; w < 4; w++)
          ride('w$w', DateTime(2026, 1, 5 + 7 * w, 8), km: 30, climb: 100),
        ride('big', DateTime(2026, 2, 10, 8), km: 101, climb: 1200),
        ride('gpx', DateTime(2026, 2, 11, 8), km: 500, source: 'imported_gpx'),
      ];
      final earned = computeAchievements(rides);
      final byKey = {for (final e in earned) e.def.key: e};
      expect(byKey['first_ride']!.ride.id, 'w0');
      expect(byKey['ride_25k']!.ride.id, 'w0');
      expect(byKey['ride_50k']!.ride.id, 'big');
      expect(byKey['ride_100k']!.ride.id, 'big');
      expect(byKey['total_100k']!.ride.id, 'w3', reason: '4 × 30 km');
      expect(byKey['total_100k']!.value, 120000);
      expect(byKey['streak_4w']!.ride.id, 'w3');
      expect(byKey['climb_1000m']!.ride.id, 'big');
      expect(byKey.containsKey('total_500k'), isFalse, reason: 'GPX ignored');
      expect(byKey.containsKey('streak_12w'), isFalse);
      expect(
        earned.map((e) => e.achievedAt).toList(),
        orderedEquals([...earned.map((e) => e.achievedAt)]..sort()),
      );
    });

    test('a gap week resets the streak', () {
      final earned = computeAchievements([
        ride('1', DateTime(2026, 1, 5)),
        ride('2', DateTime(2026, 1, 12)),
        ride('3', DateTime(2026, 1, 19)),
        ride('4', DateTime(2026, 2, 2)), // skipped the week of Jan 26
        ride('5', DateTime(2026, 2, 9)),
      ]);
      expect(earned.any((e) => e.def.key == 'streak_4w'), isFalse);
    });

    test('catalog keys satisfy the server constraint and are unique', () {
      final keys = achievementCatalog.map((d) => d.key).toList();
      expect(keys.toSet(), hasLength(keys.length));
      for (final k in keys) {
        expect(RegExp(r'^[a-z0-9_]{3,60}$').hasMatch(k), isTrue, reason: k);
      }
    });
  });
}
