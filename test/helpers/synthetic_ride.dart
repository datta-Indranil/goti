import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:goti/core/database/app_database.dart';
import 'package:goti/gps/data/recording_repository.dart';
import 'package:goti/gps/domain/location_sample.dart';
import 'package:goti/gps/domain/track_processor.dart';

/// A ride along a gently curving road at ~7 m/s with GPS-like noise, for
/// timing and load tests only (seeded random; never part of the app). Has no
/// dart:io, so on-device tests can use it too.
List<LocationSample> syntheticRide(
  int seconds, {
  int startMs = 1765000000000,
  int seed = 7,
  double lat0 = 23.70,
  double lon0 = 90.35,
}) {
  final rnd = math.Random(seed);
  var lat = lat0, lon = lon0, heading = 0.3;
  return [
    for (var i = 0; i < seconds; i++)
      () {
        heading += (rnd.nextDouble() - 0.5) * 0.05;
        lat += 7 * math.cos(heading) / 111195;
        lon += 7 * math.sin(heading) / (111195 * math.cos(lat * math.pi / 180));
        return LocationSample(
          seq: i,
          timestampMs: startMs + i * 1000,
          latitude: lat + (rnd.nextDouble() - 0.5) * 0.00004,
          longitude: lon + (rnd.nextDouble() - 0.5) * 0.00004,
          altitude: 10 + 30 * math.sin(i / 600),
          horizontalAccuracy: 4 + rnd.nextDouble() * 4,
          speed: 7 + (rnd.nextDouble() - 0.5),
          speedAccuracy: 0.4,
          receivedAtMs: startMs + i * 1000 + 80,
        );
      }(),
  ];
}

/// Stores [count] finished guest rides of [minutes] each, one per day before
/// [latest], through the real recording repository. Marks onboarding done
/// and guest mode on, so the app opens on Home.
Future<void> seedSyntheticRides(
  AppDatabase db, {
  required int count,
  required int minutes,
  required DateTime latest,
}) async {
  await db
      .update(db.localSettings)
      .write(
        const LocalSettingsCompanion(
          onboardingCompleted: Value(true),
          guestMode: Value(true),
        ),
      );
  for (var r = 0; r < count; r++) {
    final start = latest.subtract(Duration(days: r, hours: 2));
    final startMs = start.millisecondsSinceEpoch;
    final repo = RecordingRepository(db, clock: () => start);
    final id = 'synthetic-$r';
    await repo.createActivity(
      id: id,
      userId: null,
      title: 'Ride ${r + 1}',
      start: start,
      visibility: 'followers',
    );
    final samples = syntheticRide(minutes * 60, startMs: startMs, seed: r);
    await repo.appendSamples(id, samples);
    final p = replay(samples, const []);
    await repo.finish(
      activityId: id,
      end: start.add(Duration(minutes: minutes)),
      summary: p.summary(startMs: startMs, endMs: startMs + minutes * 60000),
      points: p.points,
      samplesBySeq: {for (final s in samples) s.seq: s},
      gpsConfigVersion: 1,
    );
  }
}
