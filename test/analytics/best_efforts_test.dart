import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/analytics/domain/best_efforts.dart';
import 'package:goti/gps/domain/location_sample.dart';
import 'package:goti/gps/domain/track_processor.dart';

import '../helpers/fixture_rides.dart';

/// Independent O(n²) reference: tries every point as the start (end
/// interpolated) and every point as the end (start interpolated).
int? bruteForce(List<EffortPoint> p, double d) {
  double? best;
  double timeAtDistance(double x) {
    for (var k = 0; k < p.length - 1; k++) {
      final a = p[k], b = p[k + 1];
      if (x >= a.distanceM && x <= b.distanceM && b.distanceM > a.distanceM) {
        return a.timestampMs +
            (b.timestampMs - a.timestampMs) *
                (x - a.distanceM) /
                (b.distanceM - a.distanceM);
      }
    }
    throw StateError('x outside track');
  }

  final first = p.first.distanceM, last = p.last.distanceM;
  for (final s in p) {
    if (s.distanceM + d <= last) {
      final t = timeAtDistance(s.distanceM + d) - s.timestampMs;
      if (best == null || t < best) best = t;
    }
  }
  for (final e in p) {
    if (e.distanceM - d >= first) {
      final t = e.timestampMs - timeAtDistance(e.distanceM - d);
      if (best == null || t < best) best = t;
    }
  }
  return best?.round();
}

List<EffortPoint> randomRide(math.Random rng, int n) {
  var t = 0, d = 0.0;
  return [
    for (var i = 0; i < n; i++)
      EffortPoint(
        timestampMs: t += 1000,
        // Strictly increasing so time-at-distance is unambiguous.
        distanceM: d += 0.5 + rng.nextDouble() * 12,
        segment: 0,
      ),
  ];
}

void main() {
  test('constant speed: every effort takes distance / speed', () {
    final pts = [
      for (var i = 0; i <= 600; i++)
        EffortPoint(timestampMs: i * 1000, distanceM: i * 5.0, segment: 0),
    ];
    final efforts = computeBestEfforts(pts);
    expect(efforts.map((e) => e.distanceM), [400, 1000]);
    expect(efforts[0].elapsedMs, 80000);
    expect(efforts[1].elapsedMs, 200000);
  });

  test('finds the fast stretch, interpolating inside a sample interval', () {
    // 0–100 s at 5 m/s, 100–200 s at 10 m/s, then 5 m/s again.
    final pts = <EffortPoint>[];
    var d = 0.0;
    for (var i = 0; i <= 300; i++) {
      pts.add(EffortPoint(timestampMs: i * 1000, distanceM: d, segment: 0));
      d += (i >= 100 && i < 200) ? 10 : 5;
    }
    final e = computeBestEfforts(pts, distances: [400, 1000]);
    expect(e[0].elapsedMs, 40000);
    expect(e[1].elapsedMs, 100000);
    expect(e[1].startDistanceM, 500);
    expect(e[1].endDistanceM, 1500);
  });

  test('a stop inside the window counts, stops at the edges do not', () {
    // 200 m, stand still for 60 s, 200 m more, all at 5 m/s.
    final pts = <EffortPoint>[];
    var t = 0, d = 0.0;
    void ride(int seconds) {
      for (var i = 0; i < seconds; i++) {
        t += 1000;
        d += 5;
        pts.add(EffortPoint(timestampMs: t, distanceM: d, segment: 0));
      }
    }

    pts.add(const EffortPoint(timestampMs: 0, distanceM: 0, segment: 0));
    ride(40);
    for (var i = 0; i < 60; i++) {
      t += 1000;
      pts.add(EffortPoint(timestampMs: t, distanceM: d, segment: 0));
    }
    ride(40);
    final e = computeBestEfforts(pts, distances: [200, 400]);
    expect(e[0].elapsedMs, 40000, reason: 'either half, no stop included');
    expect(e[1].elapsedMs, 140000, reason: '400 m must include the stop');
  });

  test('efforts never span segments (pauses)', () {
    final pts = [
      for (var i = 0; i <= 60; i++)
        EffortPoint(timestampMs: i * 1000, distanceM: i * 5.0, segment: 0),
      // Resumed after a 10-minute pause.
      for (var i = 0; i <= 60; i++)
        EffortPoint(
          timestampMs: 660000 + i * 1000,
          distanceM: 300 + i * 5.0,
          segment: 1,
        ),
    ];
    expect(computeBestEfforts(pts, distances: [400]), isEmpty);
    expect(computeBestEfforts(pts, distances: [300]).single.elapsedMs, 60000);
  });

  test('too short for any distance', () {
    expect(
      computeBestEfforts([
        const EffortPoint(timestampMs: 0, distanceM: 0, segment: 0),
        const EffortPoint(timestampMs: 1000, distanceM: 300, segment: 0),
      ]),
      isEmpty,
    );
    expect(computeBestEfforts(const []), isEmpty);
  });

  test('matches the O(n²) reference on 200 random rides', () {
    final rng = math.Random(7);
    for (var k = 0; k < 200; k++) {
      final pts = randomRide(rng, 20 + rng.nextInt(400));
      for (final d in [400, 1000, 2500]) {
        final fast = computeBestEfforts(pts, distances: [d]);
        final ref = bruteForce(pts, d.toDouble());
        if (ref == null) {
          expect(fast, isEmpty);
        } else {
          expect(fast.single.elapsedMs, ref, reason: 'ride $k, $d m');
        }
      }
    }
  });

  test('no window in a random ride beats the result (grid search)', () {
    final rng = math.Random(11);
    for (var k = 0; k < 20; k++) {
      final pts = randomRide(rng, 300);
      final best = computeBestEfforts(pts, distances: [1000]).single;
      for (
        var x = pts.first.distanceM;
        x + 1000 <= pts.last.distanceM;
        x += 0.25
      ) {
        int seg(double y) => pts.lastIndexWhere((p) => p.distanceM <= y);
        double tAt(double y) {
          final i = seg(y);
          if (i == pts.length - 1) return pts.last.timestampMs.toDouble();
          final a = pts[i], b = pts[i + 1];
          return a.timestampMs +
              (b.timestampMs - a.timestampMs) *
                  (y - a.distanceM) /
                  (b.distanceM - a.distanceM);
        }

        expect(
          tAt(x + 1000) - tAt(x),
          greaterThanOrEqualTo(best.elapsedMs - 1),
        );
      }
    }
  });

  test('best efforts of a recorded fixture ride are consistent', () {
    final ride = FixtureRide.load('hilly');
    final proc = replay(ride.samples, ride.events);
    final pts = [
      for (final p in proc.points)
        if (p.status == PointStatus.accepted)
          EffortPoint(
            timestampMs: p.timestampMs,
            distanceM: p.distanceM,
            segment: p.segment,
          ),
    ];
    final efforts = computeBestEfforts(pts);
    final summary = proc.summary(startMs: ride.startMs, endMs: ride.endMs);
    expect(efforts.map((e) => e.distanceM), [400, 1000]);
    for (final e in efforts) {
      expect(e.endDistanceM!, lessThanOrEqualTo(summary.distanceM + 1e-6));
      // No effort can be faster than the ride's max speed.
      expect(e.speedMps, lessThanOrEqualTo(summary.maxSpeedMps + 1e-9));
      // Or slower than the whole ride's average including stops.
      expect(
        e.speedMps,
        greaterThanOrEqualTo(summary.distanceM / (summary.elapsedMs / 1000)),
      );
    }
  });
}
