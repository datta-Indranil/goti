import 'package:flutter_test/flutter_test.dart';
import 'package:goti/gps/domain/geo.dart';
import 'package:goti/gps/domain/location_sample.dart';
import 'package:goti/gps/domain/track_processor.dart';

const t0 = 1765000000000;
const startLat = 23.7808;
const startLon = 90.4135;

/// Moves [north] metres due north (same formula as the reference simulator).
double north(double lat, double metres) =>
    lat + metres / earthRadiusM * 180 / 3.141592653589793;

/// A straight ride due north at [speed] m/s, one fix per second.
List<LocationSample> ride(
  int n, {
  double speed = 5,
  int seqStart = 0,
  double lat = startLat,
  int tStart = t0,
  bool doppler = true,
  double Function(int i)? altitude,
}) {
  final out = <LocationSample>[];
  var la = lat;
  for (var i = 0; i < n; i++) {
    final t = tStart + i * 1000;
    out.add(
      LocationSample(
        seq: seqStart + i,
        timestampMs: t,
        latitude: la,
        longitude: startLon,
        altitude: altitude?.call(i),
        horizontalAccuracy: 5,
        verticalAccuracy: 5,
        speed: doppler ? speed : null,
        speedAccuracy: doppler ? 0.3 : null,
        receivedAtMs: t + 100,
      ),
    );
    la = north(la, speed);
  }
  return out;
}

LocationSample at(
  int seq,
  int t,
  double lat, {
  double? hacc = 5,
  int? received,
}) => LocationSample(
  seq: seq,
  timestampMs: t,
  latitude: lat,
  longitude: startLon,
  horizontalAccuracy: hacc,
  speed: 5,
  speedAccuracy: 0.3,
  receivedAtMs: received ?? t + 100,
);

void main() {
  test('a clean constant-speed ride is measured exactly', () {
    final p = replay(ride(61), const []);
    final s = p.summary(startMs: t0, endMs: t0 + 60000);
    expect(s.distanceM, closeTo(300, 1e-9));
    expect(s.movingMs, 60000);
    expect(s.elapsedMs, 60000);
    expect(s.maxSpeedMps, closeTo(5, 1e-9));
    expect(s.averageSpeedMps, closeTo(5, 1e-9));
    expect(s.rejectedPoints, 0);
    expect(s.segments, 1);
  });

  group('validation', () {
    test('invalid coordinates and null island are rejected', () {
      final p = TrackProcessor();
      expect(p.add(at(0, t0, 95)).status, PointStatus.rejectedInvalid);
      expect(
        p
            .add(
              const LocationSample(
                seq: 1,
                timestampMs: t0,
                latitude: 0,
                longitude: 0,
              ),
            )
            .status,
        PointStatus.rejectedInvalid,
      );
      expect(p.add(at(2, t0, double.nan)).status, PointStatus.rejectedInvalid);
      expect(p.add(at(3, t0, startLat)).status, PointStatus.accepted);
    });

    test('duplicate and out-of-order timestamps are rejected', () {
      final p = TrackProcessor();
      p.add(at(0, t0 + 1000, startLat));
      expect(
        p.add(at(1, t0 + 1000, startLat)).status,
        PointStatus.rejectedDuplicate,
      );
      expect(p.add(at(2, t0, startLat)).status, PointStatus.rejectedDuplicate);
    });

    test(
      'poor accuracy and stale fixes are rejected, unknown accuracy is not',
      () {
        final p = TrackProcessor();
        p.add(at(0, t0, startLat));
        expect(
          p.add(at(1, t0 + 1000, north(startLat, 5), hacc: 40)).status,
          PointStatus.rejectedAccuracy,
        );
        expect(
          p
              .add(
                at(
                  2,
                  t0 + 2000,
                  north(startLat, 10),
                  received: t0 + 2000 + 15000,
                ),
              )
              .status,
          PointStatus.rejectedStale,
        );
        expect(
          p.add(at(3, t0 + 3000, north(startLat, 15), hacc: null)).status,
          PointStatus.accepted,
        );
      },
    );
  });

  group('jumps', () {
    test('an isolated teleport is rejected and does not add distance', () {
      final samples = ride(21);
      final bad = samples[10];
      samples[10] = LocationSample(
        seq: bad.seq,
        timestampMs: bad.timestampMs,
        latitude: north(bad.latitude, 500),
        longitude: bad.longitude,
        horizontalAccuracy: 5,
        speed: 5,
        speedAccuracy: 0.3,
        receivedAtMs: bad.receivedAtMs,
      );
      final p = replay(samples, const []);
      expect(p.points[10].status, PointStatus.rejectedJump);
      expect(
        p.summary(startMs: t0, endMs: t0 + 20000).distanceM,
        closeTo(100, 1e-6),
      );
    });

    test('a wrong first fix is abandoned after consistent disagreement', () {
      final samples = ride(30);
      final first = samples.first;
      samples[0] = LocationSample(
        seq: 0,
        timestampMs: first.timestampMs,
        latitude: north(first.latitude, 2000),
        longitude: first.longitude,
        horizontalAccuracy: 8,
        speed: 5,
        speedAccuracy: 0.3,
        receivedAtMs: first.receivedAtMs,
      );
      final p = replay(samples, const []);
      expect(p.points[1].status, PointStatus.rejectedJump);
      expect(p.points[2].status, PointStatus.rejectedJump);
      expect(p.points[3].status, PointStatus.accepted);
      expect(p.points[3].segment, 1);
      final s = p.summary(startMs: t0, endMs: t0 + 29000);
      expect(s.distanceM, closeTo(26 * 5, 1e-6));
    });
  });

  test('pausing excludes the paused stretch and never bridges it', () {
    final p = replay(ride(61), const [
      RecordingEvent(
        kind: RecordingEventKind.pause,
        timestampMs: t0 + 20500,
        beforeSeq: 21,
      ),
      RecordingEvent(
        kind: RecordingEventKind.resume,
        timestampMs: t0 + 40500,
        beforeSeq: 41,
      ),
    ]);
    final s = p.summary(startMs: t0, endMs: t0 + 60000);
    expect(s.counts[PointStatus.paused], 20);
    expect(s.segments, 2);
    expect(s.distanceM, closeTo(195, 1e-6)); // 20 s + 19 s at 5 m/s
    expect(s.movingMs, 39000);
  });

  test('a stop removes the stop-hold period from moving time', () {
    final first = ride(31);
    final stopLat = first.last.latitude;
    final samples = [
      ...first,
      for (var i = 1; i <= 30; i++)
        LocationSample(
          seq: 30 + i,
          timestampMs: t0 + (30 + i) * 1000,
          latitude: stopLat,
          longitude: startLon,
          horizontalAccuracy: 5,
          speed: 0,
          speedAccuracy: 0.3,
          receivedAtMs: t0 + (30 + i) * 1000 + 100,
        ),
      ...ride(30, seqStart: 61, lat: north(stopLat, 5), tStart: t0 + 61000),
    ];
    final p = replay(samples, const []);
    final s = p.summary(startMs: t0, endMs: t0 + 90000);
    expect(s.movingMs, 60000);
    // Motion detection needs a few samples to confirm riding again (~2 s).
    expect(s.distanceM, closeTo(292.5, 1e-6));
    expect(p.points[45].moving, isFalse);
  });

  test('stationary drift without Doppler speed is not counted as riding', () {
    // Points wander ±4 m around one spot; no speed from the device.
    final offsets = [0.0, 3.0, -2.0, 4.0, -4.0, 1.0, -3.0, 2.0, 0.0, -1.0];
    final p = TrackProcessor();
    for (var i = 0; i < 60; i++) {
      p.add(
        LocationSample(
          seq: i,
          timestampMs: t0 + i * 1000,
          latitude: north(startLat, offsets[i % offsets.length]),
          longitude: startLon,
          horizontalAccuracy: 8,
        ),
      );
    }
    final s = p.summary(startMs: t0, endMs: t0 + 59000);
    expect(s.distanceM, 0);
    expect(s.movingMs, 0);
  });

  test('elevation gain is smoothed and counted with hysteresis', () {
    final p = replay(
      ride(91, altitude: (i) => i < 30 ? 10.0 : 10.0 + (i - 30)),
      const [],
    );
    final s = p.summary(startMs: t0, endMs: t0 + 90000);
    // 60 m of climbing; the 20 s median trails the final 10 s.
    expect(s.elevationGainM, closeTo(50.5, 1e-9));
    expect(s.elevationLossM, 0);
  });

  test('live processing and replay give identical results', () {
    final samples = ride(40);
    const events = [
      RecordingEvent(
        kind: RecordingEventKind.pause,
        timestampMs: t0 + 10500,
        beforeSeq: 11,
      ),
      RecordingEvent(
        kind: RecordingEventKind.resume,
        timestampMs: t0 + 15500,
        beforeSeq: 16,
      ),
    ];
    final live = TrackProcessor();
    for (final s in samples) {
      if (s.seq == 11) live.pause();
      if (s.seq == 16) live.resume();
      live.add(s);
    }
    final replayed = replay(samples, events);
    expect(
      [for (final p in live.points) (p.status, p.distanceM, p.segment)],
      [for (final p in replayed.points) (p.status, p.distanceM, p.segment)],
    );
  });
}
