import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/analytics/domain/best_efforts.dart';
import 'package:goti/analytics/domain/records.dart';
import 'package:goti/analytics/domain/ride_facts.dart';

RideFacts ride(
  String id,
  DateTime start, {
  double km = 20,
  double climb = 100,
  double kmh = 25,
}) => RideFacts(
  id: id,
  title: id,
  start: start,
  distanceM: km * 1000,
  movingMs: (km / kmh * 3600000).round(),
  elapsedMs: (km / kmh * 3600000).round() + 60000,
  elevationGainM: climb,
  averageSpeedMps: kmh / 3.6,
  maxSpeedMps: kmh / 3.6 + 3,
);

void main() {
  test('progression keeps only improvements; ties keep the earlier one', () {
    final t = DateTime.utc(2026);
    RecordStep s(int day, double v) => RecordStep(
      start: t.add(Duration(days: day)),
      value: v,
    );
    final up = progression([s(0, 10), s(1, 8), s(2, 12), s(3, 12), s(4, 15)]);
    expect(up.map((x) => x.value), [10, 12, 15]);
    expect(up[1].start, t.add(const Duration(days: 2)));
    final down = progression([
      s(0, 300),
      s(1, 280),
      s(2, 290),
      s(3, 0),
    ], lowerIsBetter: true);
    expect(down.map((x) => x.value), [300, 280]);
  });

  test('longest ride: history, previous record and date', () {
    final rides = [
      ride('a', DateTime.utc(2026, 1, 5), km: 20),
      ride('b', DateTime.utc(2026, 2, 5), km: 35),
      ride('c', DateTime.utc(2026, 3, 5), km: 30),
      ride('d', DateTime.utc(2026, 4, 5), km: 52),
    ];
    final r = computeRecords(rides, const {});
    expect(r.history[RecordKey.longest]!.map((s) => s.ride!.id), [
      'a',
      'b',
      'd',
    ]);
    expect(r.previous(RecordKey.longest)!.ride!.id, 'b');
    expect(r.longestRide!.id, 'd');
  });

  test('best effort history uses elapsed time, lower is better', () {
    final rides = [
      ride('a', DateTime.utc(2026, 1, 5)),
      ride('b', DateTime.utc(2026, 2, 5)),
      ride('c', DateTime.utc(2026, 3, 5)),
    ];
    BestEffort e(int ms) => BestEffort(distanceM: 1000, elapsedMs: ms);
    final r = computeRecords(rides, {
      'a': [e(150000)],
      'b': [e(170000)],
      'c': [e(140000)],
    });
    final h = r.history[RecordKey.effort(1000)]!;
    expect(h.map((s) => s.value), [150000, 140000]);
    expect(r.previous(RecordKey.effort(1000))!.ride!.id, 'a');
  });

  test('a record set once has no previous record', () {
    final r = computeRecords([ride('a', DateTime.utc(2026))], const {});
    expect(r.previous(RecordKey.longest), isNull);
    expect(r.history[RecordKey.longest], hasLength(1));
  });

  test(
    'the last step of every history is the current record (random rides)',
    () {
      final rnd = math.Random(11);
      for (var trial = 0; trial < 20; trial++) {
        final rides = [
          for (var i = 0; i < 40; i++)
            ride(
              'r$i',
              DateTime.utc(2025).add(Duration(days: rnd.nextInt(700))),
              km: 2 + rnd.nextInt(80).toDouble(),
              climb: rnd.nextInt(900).toDouble(),
              kmh: 15 + rnd.nextInt(20).toDouble(),
            ),
        ];
        final r = computeRecords(rides, const {});
        expect(r.history[RecordKey.longest]!.last.ride!.id, r.longestRide!.id);
        expect(r.history[RecordKey.climb]!.last.ride!.id, r.biggestClimb!.id);
        expect(r.history[RecordKey.speed]!.last.ride!.id, r.fastestAverage!.id);
        expect(r.history[RecordKey.month]!.last.start, r.bestMonth!.start);
        expect(r.history[RecordKey.year]!.last.start, r.bestYear!.start);
        expect(r.history[RecordKey.year]!.last.value, r.bestYear!.distanceM);
      }
    },
  );
}
