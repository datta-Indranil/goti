import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/gps/domain/gps_config.dart';
import 'package:goti/gps/domain/location_sample.dart';
import 'package:goti/gps/domain/track_processor.dart';

/// Replays fixtures produced by tool/gps_reference/make_fixtures.py (the
/// executable specification, validated against simulated rides with known
/// ground truth) and requires the Dart port to agree point by point.
void main() {
  final dir = Directory('test/gps/fixtures');
  final files =
      dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  test('fixtures are present', () => expect(files, isNotEmpty));

  for (final file in files) {
    final fixture = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final name = fixture['name'] as String;

    test('$name: ${fixture['description']}', () {
      // The Dart defaults must equal the configuration the fixture used.
      final config = fixture['config'] as Map<String, dynamic>;
      expect(
        const GpsConfig().toJson(),
        config.map((k, v) => MapEntry(k, v as num)),
      );

      final samples = [
        for (final raw in fixture['samples'] as List<dynamic>)
          _sample(raw as List<dynamic>),
      ];
      final events = [
        for (final raw in fixture['events'] as List<dynamic>)
          _event(raw as List<dynamic>),
      ];
      final proc = replay(samples, events);
      final expected = fixture['expected'] as Map<String, dynamic>;

      expect(
        proc.points.map((p) => p.status.code).join(),
        expected['statuses'],
        reason: 'per-sample statuses',
      );

      final bySeq = {for (final p in proc.points) p.seq: p};
      for (final raw in expected['checkpoints'] as List<dynamic>) {
        final c = raw as List<dynamic>;
        final p = bySeq[c[0] as int]!;
        expect(
          p.distanceM,
          closeTo(_d(c[1]), _tol(c[1])),
          reason: 'distance @${c[0]}',
        );
        expect(p.segment, c[2], reason: 'segment @${c[0]}');
        expect(p.moving, c[3], reason: 'moving @${c[0]}');
      }

      final s = proc.summary(
        startMs: fixture['start_ms'] as int,
        endMs: fixture['end_ms'] as int,
      );
      final e = expected['summary'] as Map<String, dynamic>;
      expect(s.distanceM, closeTo(_d(e['distance_m']), _tol(e['distance_m'])));
      expect(s.movingMs, e['moving_ms']);
      expect(s.elapsedMs, e['elapsed_ms']);
      expect(
        s.averageSpeedMps,
        closeTo(_d(e['average_speed_mps']), _tol(e['average_speed_mps'])),
      );
      expect(
        s.maxSpeedMps,
        closeTo(_d(e['max_speed_mps']), _tol(e['max_speed_mps'])),
      );
      expect(
        s.elevationGainM,
        closeTo(_d(e['elevation_gain_m']), _tol(e['elevation_gain_m'])),
      );
      expect(
        s.elevationLossM,
        closeTo(_d(e['elevation_loss_m']), _tol(e['elevation_loss_m'])),
      );
      expect(s.acceptedPoints, e['accepted_points']);
      expect(s.rejectedPoints, e['rejected_points']);
      final counts = e['counts'] as Map<String, dynamic>;
      for (final status in PointStatus.values) {
        expect(s.counts[status], counts[status.dbName], reason: status.dbName);
      }
      expect(s.accuracyP50M, e['accuracy_p50_m']);
      expect(s.accuracyP95M, e['accuracy_p95_m']);
      expect(s.interruptions, e['interruptions']);
      expect(s.longestGapMs, e['longest_gap_ms']);
      expect(s.segments, e['segments']);
    });
  }
}

double _d(Object? v) => (v as num).toDouble();

/// Floating-point results may differ in the last bits between libm
/// implementations; allow a relative 1e-9 (plus a tiny absolute floor).
double _tol(Object? v) => _d(v).abs() * 1e-9 + 1e-9;

double? _opt(Object? v) => v == null ? null : (v as num).toDouble();

LocationSample _sample(List<dynamic> r) => LocationSample(
  seq: r[0] as int,
  timestampMs: r[1] as int,
  latitude: _d(r[2]),
  longitude: _d(r[3]),
  altitude: _opt(r[4]),
  horizontalAccuracy: _opt(r[5]),
  verticalAccuracy: _opt(r[6]),
  speed: _opt(r[7]),
  speedAccuracy: _opt(r[8]),
  receivedAtMs: r[9] as int?,
);

RecordingEvent _event(List<dynamic> r) => RecordingEvent(
  kind: r[0] == 'pause' ? RecordingEventKind.pause : RecordingEventKind.resume,
  timestampMs: r[1] as int,
  beforeSeq: r[2] as int,
);
