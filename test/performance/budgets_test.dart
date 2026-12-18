// Performance budgets for the heaviest work GOTI does on the device, on data
// larger than typical use: a 6-hour ride at one fix per second (21,600 GPS
// samples) and a 3,000-ride history.
//
// These run under `flutter test` (JIT, debug checks on), which is slower than
// a release build on a phone, so the limits are generous and mainly catch
// accidental quadratic work. Measured times are printed as "PERF ..." lines
// and recorded in docs/TEST_REPORT.md. Device budgets (cold start, frame
// times) are in integration_test/ and docs/RELEASE_CHECKLIST.md.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/analytics/domain/achievements.dart';
import 'package:goti/analytics/domain/best_efforts.dart';
import 'package:goti/analytics/domain/periods.dart';
import 'package:goti/analytics/domain/records.dart';
import 'package:goti/analytics/domain/ride_facts.dart';
import 'package:goti/files/gpx.dart';
import 'package:goti/gps/data/recording_repository.dart';
import 'package:goti/gps/domain/location_sample.dart';
import 'package:goti/gps/domain/track_processor.dart';

import '../helpers/synthetic_ride.dart';
import '../helpers/test_database.dart';

const t0 = 1765000000000;
const sixHours = 6 * 3600;

List<LocationSample> longRide(int n) => syntheticRide(n, startMs: t0);

Duration time(void Function() body) {
  final sw = Stopwatch()..start();
  body();
  return sw.elapsed;
}

Future<Duration> timeAsync(Future<void> Function() body) async {
  final sw = Stopwatch()..start();
  await body();
  return sw.elapsed;
}

void report(String what, Duration d, Duration budget) {
  // ignore: avoid_print
  print(
    'PERF $what: ${d.inMilliseconds} ms (budget ${budget.inMilliseconds} ms)',
  );
  expect(d, lessThan(budget), reason: what);
}

void main() {
  final samples = longRide(sixHours);
  late TrackProcessor processed;

  test('6-hour ride: GPS processing and summary', () {
    final d = time(() {
      processed = replay(samples, const []);
      processed.summary(startMs: t0, endMs: t0 + sixHours * 1000);
    });
    expect(processed.points, hasLength(sixHours));
    report('process 21,600 fixes', d, const Duration(seconds: 1));
    // While recording, one fix must take far less than the 1 s between fixes.
    final live = TrackProcessor();
    var worst = Duration.zero;
    for (final s in samples.take(3600)) {
      final one = time(() => live.add(s));
      if (one > worst) worst = one;
    }
    report(
      'slowest single live fix (first hour)',
      worst,
      const Duration(milliseconds: 20),
    );
  });

  test('6-hour ride: best efforts', () {
    final pts = [
      for (final p in replay(samples, const []).points)
        EffortPoint(
          timestampMs: p.timestampMs,
          distanceM: p.distanceM,
          segment: p.segment,
        ),
    ];
    late List<BestEffort> efforts;
    final d = time(() => efforts = computeBestEfforts(pts));
    expect(efforts, isNotEmpty);
    report(
      'best efforts over 21,600 points',
      d,
      const Duration(milliseconds: 300),
    );
  });

  test('6-hour ride: storing while recording, then finishing', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final start = DateTime.fromMillisecondsSinceEpoch(t0, isUtc: true);
    final repo = RecordingRepository(db, clock: () => start);
    await repo.createActivity(
      id: 'long',
      userId: 'u1',
      title: 'Long ride',
      start: start,
      visibility: 'followers',
    );
    // The recorder writes small batches as fixes arrive.
    var worst = Duration.zero;
    final total = await timeAsync(() async {
      for (var i = 0; i < samples.length; i += 5) {
        final batch = samples.sublist(i, math.min(i + 5, samples.length));
        final d = await timeAsync(() => repo.appendSamples('long', batch));
        if (d > worst) worst = d;
      }
    });
    report(
      'store 21,600 fixes in 5-fix batches (total)',
      total,
      const Duration(seconds: 8),
    );
    report('slowest 5-fix write', worst, const Duration(milliseconds: 100));

    final p = replay(samples, const []);
    final finish = await timeAsync(
      () => repo.finish(
        activityId: 'long',
        end: start.add(const Duration(seconds: sixHours)),
        summary: p.summary(startMs: t0, endMs: t0 + sixHours * 1000),
        points: p.points,
        samplesBySeq: {for (final s in samples) s.seq: s},
        gpsConfigVersion: 1,
      ),
    );
    report(
      'finish (store 21,600 processed points)',
      finish,
      const Duration(seconds: 3),
    );
    final load = await timeAsync(() async {
      expect(await repo.processedPoints('long'), hasLength(sixHours));
    });
    report('load the track for the summary', load, const Duration(seconds: 1));
  });

  test('6-hour ride: GPX export and import', () {
    final start = DateTime.fromMillisecondsSinceEpoch(t0, isUtc: true);
    late String gpx;
    final write = time(
      () => gpx = writeGpx(
        name: 'Long ride',
        activityType: 'ride',
        start: start,
        segments: [
          [
            for (final s in samples)
              GpxPoint(
                latitude: s.latitude,
                longitude: s.longitude,
                elevation: s.altitude,
                time: DateTime.fromMillisecondsSinceEpoch(
                  s.timestampMs,
                  isUtc: true,
                ),
              ),
          ],
        ],
      ),
    );
    report('write GPX (21,600 points)', write, const Duration(seconds: 3));
    late GpxTrack track;
    final read = time(() => track = parseGpxTrack(gpx, now: start));
    expect(track.segments.expand((s) => s), hasLength(sixHours));
    report('read GPX (21,600 points)', read, const Duration(seconds: 3));
  });

  test('3,000-ride history: totals, records, achievements', () {
    final rnd = math.Random(3);
    final rides = [
      for (var i = 0; i < 3000; i++)
        RideFacts(
          id: 'r$i',
          title: 'Ride $i',
          start: DateTime.utc(2018).add(Duration(hours: i * 19)),
          distanceM: 5000 + rnd.nextDouble() * 90000,
          movingMs: 1800000 + rnd.nextInt(14400000),
          elapsedMs: 2000000 + rnd.nextInt(16000000),
          elevationGainM: rnd.nextDouble() * 1500,
          averageSpeedMps: 5 + rnd.nextDouble() * 4,
          maxSpeedMps: 10 + rnd.nextDouble() * 8,
        ),
    ];
    final now = DateTime.utc(2026, 12, 18);
    final d = time(() {
      for (final period in AnalyticsPeriod.values) {
        summarise(
          windowFor(period, now, firstActivity: DateTime.utc(2018)),
          rides,
        );
      }
      computeRecords(rides, const {});
      computeAchievements(rides);
    });
    report(
      'all analytics periods + records + achievements',
      d,
      const Duration(milliseconds: 500),
    );
  });
}
