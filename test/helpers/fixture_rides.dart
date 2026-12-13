import 'dart:convert';
import 'dart:io';

import 'package:goti/core/database/app_database.dart';
import 'package:goti/gps/data/recording_repository.dart';
import 'package:goti/gps/domain/location_sample.dart';
import 'package:goti/gps/domain/track_processor.dart';

/// A simulated ride from `test/gps/fixtures` (produced by the validated
/// reference in tool/gps_reference). Tests use these to exercise features
/// that need a realistic track; they never ship in the app.
class FixtureRide {
  FixtureRide._(this.name, this.samples, this.events, this.startMs, this.endMs);

  factory FixtureRide.load(String name) {
    final json = jsonDecode(
      File('test/gps/fixtures/$name.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    return FixtureRide._(
      name,
      [
        for (final r in json['samples'] as List<dynamic>)
          _sample(r as List<dynamic>),
      ],
      [
        for (final r in json['events'] as List<dynamic>)
          _event(r as List<dynamic>),
      ],
      json['start_ms'] as int,
      json['end_ms'] as int,
    );
  }

  final String name;
  final List<LocationSample> samples;
  final List<RecordingEvent> events;
  final int startMs;
  final int endMs;

  /// Samples and events moved so the ride starts at [start].
  ({List<LocationSample> samples, List<RecordingEvent> events, int endMs})
  shiftedTo(DateTime start) {
    final d = start.toUtc().millisecondsSinceEpoch - startMs;
    return (
      samples: [
        for (final s in samples)
          LocationSample(
            seq: s.seq,
            timestampMs: s.timestampMs + d,
            latitude: s.latitude,
            longitude: s.longitude,
            altitude: s.altitude,
            horizontalAccuracy: s.horizontalAccuracy,
            verticalAccuracy: s.verticalAccuracy,
            speed: s.speed,
            speedAccuracy: s.speedAccuracy,
            receivedAtMs: s.receivedAtMs == null ? null : s.receivedAtMs! + d,
          ),
      ],
      events: [
        for (final e in events)
          RecordingEvent(
            kind: e.kind,
            timestampMs: e.timestampMs + d,
            beforeSeq: e.beforeSeq,
          ),
      ],
      endMs: endMs + d,
    );
  }

  /// Records this ride into [db] through the real repository and processor,
  /// exactly as the recorder would on Finish.
  Future<void> recordInto(
    AppDatabase db, {
    required String id,
    required DateTime start,
    String title = 'Ride',
    String? userId,
    String visibility = 'followers',
  }) async {
    final repo = RecordingRepository(db, clock: () => start);
    final s = shiftedTo(start);
    await repo.createActivity(
      id: id,
      userId: userId,
      title: title,
      start: start,
      visibility: visibility,
    );
    await repo.appendSamples(id, s.samples);
    for (final e in s.events) {
      await repo.addEvent(id, e);
    }
    final processed = replay(s.samples, s.events);
    await repo.finish(
      activityId: id,
      end: DateTime.fromMillisecondsSinceEpoch(s.endMs, isUtc: true),
      summary: processed.summary(
        startMs: start.toUtc().millisecondsSinceEpoch,
        endMs: s.endMs,
      ),
      points: processed.points,
      samplesBySeq: {for (final x in s.samples) x.seq: x},
      gpsConfigVersion: 1,
    );
  }
}

LocationSample _sample(List<dynamic> r) => LocationSample(
  seq: r[0] as int,
  timestampMs: r[1] as int,
  latitude: (r[2] as num).toDouble(),
  longitude: (r[3] as num).toDouble(),
  altitude: (r[4] as num?)?.toDouble(),
  horizontalAccuracy: (r[5] as num?)?.toDouble(),
  verticalAccuracy: (r[6] as num?)?.toDouble(),
  speed: (r[7] as num?)?.toDouble(),
  speedAccuracy: (r[8] as num?)?.toDouble(),
  receivedAtMs: r[9] as int?,
);

RecordingEvent _event(List<dynamic> r) => RecordingEvent(
  kind: r[0] == 'pause' ? RecordingEventKind.pause : RecordingEventKind.resume,
  timestampMs: r[1] as int,
  beforeSeq: r[2] as int,
);
