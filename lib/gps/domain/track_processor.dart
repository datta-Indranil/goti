import 'geo.dart';
import 'gps_config.dart';
import 'kalman.dart';
import 'location_sample.dart';

/// Result for one raw sample.
class ProcessedPoint {
  const ProcessedPoint({
    required this.seq,
    required this.timestampMs,
    required this.latitude,
    required this.longitude,
    required this.status,
    required this.segment,
    required this.distanceM,
    required this.speedMps,
    required this.moving,
    this.smoothedLatitude,
    this.smoothedLongitude,
  });

  final int seq;
  final int timestampMs;

  /// Raw position as received.
  final double latitude;
  final double longitude;
  final PointStatus status;

  /// Pause/resume (and jump re-anchoring) start a new segment; distance never
  /// bridges segments.
  final int segment;

  /// Cumulative distance after this point.
  final double distanceM;

  /// Current speed estimate; null for rejected or paused samples.
  final double? speedMps;
  final bool moving;

  /// Kalman-smoothed position (accepted points only), for drawing the route.
  final double? smoothedLatitude;
  final double? smoothedLongitude;
}

/// Activity totals and GPS quality figures.
class TrackSummary {
  const TrackSummary({
    required this.distanceM,
    required this.movingMs,
    required this.elapsedMs,
    required this.averageSpeedMps,
    required this.maxSpeedMps,
    required this.elevationGainM,
    required this.elevationLossM,
    required this.acceptedPoints,
    required this.rejectedPoints,
    required this.counts,
    required this.accuracyP50M,
    required this.accuracyP95M,
    required this.interruptions,
    required this.longestGapMs,
    required this.segments,
  });

  final double distanceM;
  final int movingMs;
  final int elapsedMs;
  final double averageSpeedMps;
  final double maxSpeedMps;

  /// GPS altitude only (no barometer): an estimate.
  final double elevationGainM;
  final double elevationLossM;
  final int acceptedPoints;
  final int rejectedPoints;
  final Map<PointStatus, int> counts;
  final double? accuracyP50M;
  final double? accuracyP95M;
  final int interruptions;
  final int longestGapMs;
  final int segments;
}

class _Fix {
  const _Fix(this.t, this.lat, this.lon, this.acc);

  final int t;
  final double lat;
  final double lon;
  final double acc;
}

double _median(List<double> values) {
  final s = [...values]..sort();
  final n = s.length;
  final mid = n ~/ 2;
  if (n % 2 == 1) return s[mid];
  return (s[mid - 1] + s[mid]) / 2;
}

double? _percentile(List<double> sorted, double p) {
  final n = sorted.length;
  if (n == 0) return null;
  var k = (p * n / 100).ceil() - 1;
  if (k < 0) k = 0;
  if (k > n - 1) k = n - 1;
  return sorted[k];
}

bool _valid(LocationSample s) {
  if (s.timestampMs <= 0) return false;
  if (!s.latitude.isFinite || !s.longitude.isFinite) return false;
  if (s.latitude.abs() > 90 || s.longitude.abs() > 180) return false;
  // "Null island": an unset fix.
  if (s.latitude.abs() < 1e-7 && s.longitude.abs() < 1e-7) return false;
  final hacc = s.horizontalAccuracy;
  if (hacc != null && !hacc.isFinite) return false;
  return true;
}

/// Incremental GPS pipeline: validation → pause → staleness → ordering →
/// accuracy → jump detection → Kalman smoothing → motion detection →
/// distance, moving time, speeds, elevation, quality.
///
/// Pure Dart and deterministic. The live recorder and post-ride processing use
/// this same class, so recovering a crashed recording is a [replay] of its raw
/// samples. This is a port of `TrackProcessor` in
/// tool/gps_reference/reference.py; test/gps/golden_test.dart checks that both
/// produce the same results.
class TrackProcessor {
  TrackProcessor([this.config = const GpsConfig()]);

  final GpsConfig config;

  final List<ProcessedPoint> points = [];

  bool _paused = false;
  int _segment = 0;
  int? _lastT;
  _Fix? _segLast;
  Kalman2D? _kf;
  ({double lat, double lon})? _countedPos;
  List<_Fix> _jumpCandidates = [];
  List<(int, double)> _history = [];
  List<(int, double)> _altWindow = [];
  double? _elevRef;
  double _distanceM = 0;
  int _movingMs = 0;
  bool _moving = false;
  int? _belowSince;
  int _holdMs = 0;
  double _holdM = 0;
  double? _prevSpeed;
  List<double> _speedBuf = [];
  double? _lastDeviceSpeed;
  int _lastDeviceT = 0;
  List<(int, double, double)> _posHist = [];
  double _maxSpeedMps = 0;
  double _gainM = 0;
  double _lossM = 0;
  final Map<PointStatus, int> _counts = {for (final s in PointStatus.values) s: 0};
  final List<double> _accuracies = [];
  int _interruptions = 0;
  int _longestGapMs = 0;

  bool get isPaused => _paused;
  double get distanceM => _distanceM;
  int get movingMs => _movingMs;
  bool get isMoving => _moving;
  double get maxSpeedMps => _maxSpeedMps;
  double get elevationGainM => _gainM;

  // -- events ----------------------------------------------------------------

  void pause() => _paused = true;

  void resume() {
    if (!_paused) return;
    _paused = false;
    _newSegment();
  }

  void apply(RecordingEvent event) =>
      event.kind == RecordingEventKind.pause ? pause() : resume();

  void _newSegment() {
    if (_segLast != null) _segment += 1;
    _segLast = null;
    _kf = null;
    _countedPos = null;
    _jumpCandidates = [];
    _history = [];
    _altWindow = [];
    _elevRef = null;
    _moving = false;
    _belowSince = null;
    _holdMs = 0;
    _holdM = 0;
    _prevSpeed = null;
    _speedBuf = [];
    _lastDeviceSpeed = null;
    _lastDeviceT = 0;
    _posHist = [];
  }

  // -- samples ---------------------------------------------------------------

  ProcessedPoint _reject(LocationSample s, PointStatus status) {
    _counts[status] = _counts[status]! + 1;
    final p = ProcessedPoint(
      seq: s.seq,
      timestampMs: s.timestampMs,
      latitude: s.latitude,
      longitude: s.longitude,
      status: status,
      segment: _segment,
      distanceM: _distanceM,
      speedMps: null,
      moving: false,
    );
    points.add(p);
    return p;
  }

  ProcessedPoint add(LocationSample s) {
    final c = config;
    if (!_valid(s)) return _reject(s, PointStatus.rejectedInvalid);
    if (_paused) return _reject(s, PointStatus.paused);
    final receivedAt = s.receivedAtMs;
    if (receivedAt != null && receivedAt - s.timestampMs > c.maxSampleAgeMs) {
      return _reject(s, PointStatus.rejectedStale);
    }
    final lastT = _lastT;
    if (lastT != null && s.timestampMs <= lastT) {
      return _reject(s, PointStatus.rejectedDuplicate);
    }
    _lastT = s.timestampMs;

    final hacc = s.horizontalAccuracy;
    final acc = (hacc != null && hacc > 0) ? hacc : null;
    if (acc != null && acc > c.maxHorizontalAccuracyM) {
      return _reject(s, PointStatus.rejectedAccuracy);
    }
    final accEff = acc ?? c.unknownAccuracyM;
    final fix = _Fix(s.timestampMs, s.latitude, s.longitude, accEff);

    var prev = _segLast;
    if (prev != null) {
      final dtS = (s.timestampMs - prev.t) / 1000;
      final d = haversineM(prev.lat, prev.lon, s.latitude, s.longitude);
      if (d / dtS > c.maxPlausibleSpeedMps && d > prev.acc + accEff) {
        if (_jumpCandidateConsistent(fix)) {
          _jumpCandidates.add(fix);
        } else {
          _jumpCandidates = [fix];
        }
        if (_jumpCandidates.length < c.jumpResetCount) {
          return _reject(s, PointStatus.rejectedJump);
        }
        // Several mutually consistent fixes disagree with the anchor: the
        // anchor was wrong. Restart the segment at this fix.
        _newSegment();
        prev = null;
      }
    }
    _jumpCandidates = [];
    return _accept(s, fix, prev);
  }

  bool _jumpCandidateConsistent(_Fix fix) {
    if (_jumpCandidates.isEmpty) return true;
    final last = _jumpCandidates.last;
    final dtS = (fix.t - last.t) / 1000;
    final d = haversineM(last.lat, last.lon, fix.lat, fix.lon);
    return d / dtS <= config.maxPlausibleSpeedMps || d <= last.acc + fix.acc;
  }

  ProcessedPoint _accept(LocationSample s, _Fix fix, _Fix? prev) {
    final c = config;
    final t = s.timestampMs;
    final sigma = fix.acc / c.accuracyToSigma;
    final Kalman2D kf;
    if (prev == null) {
      kf = Kalman2D(fix.lat, fix.lon, sigma, c.initialVelocitySigmaMps);
      _kf = kf;
      _history = [(t, _distanceM)];
    } else {
      kf = _kf!;
      final dtMs = t - prev.t;
      if (dtMs > c.gapInterruptionMs) _interruptions += 1;
      if (dtMs > _longestGapMs) _longestGapMs = dtMs;
      final q = c.kalmanAccelSigmaMps2 * c.kalmanAccelSigmaMps2;
      kf.update(dtMs / 1000, fix.lat, fix.lon, sigma, q);
    }
    final position = kf.position();
    final deviceSpeed = s.speed;
    final speedAcc = s.speedAccuracy;
    final deviceOk =
        deviceSpeed != null &&
        deviceSpeed >= 0 &&
        (speedAcc == null || speedAcc <= c.maxDeviceSpeedAccuracyMps);
    _posHist.add((t, position.lat, position.lon));
    final posCutoff = t - c.displacementWindowMs;
    while (_posHist.length >= 2 && _posHist[1].$1 <= posCutoff) {
      _posHist.removeAt(0);
    }

    final double current;
    final double motionInput;
    final lastDevice = _lastDeviceSpeed;
    if (deviceOk) {
      current = deviceSpeed!; // non-null: checked in deviceOk
      _lastDeviceSpeed = current;
      _lastDeviceT = t;
      motionInput = current;
    } else if (lastDevice != null && t - _lastDeviceT <= c.deviceSpeedHoldMs) {
      current = lastDevice;
      motionInput = current;
    } else if (prev != null) {
      current = kf.speed();
      final (refT, refLat, refLon) = _posHist.first;
      final spanS = (t - refT) / 1000;
      final moved =
          haversineM(refLat, refLon, position.lat, position.lon) - fix.acc;
      motionInput = moved > 0 && spanS > 0 ? moved / spanS : 0.0;
    } else {
      current = 0.0;
      motionInput = 0.0;
    }
    _speedBuf.add(motionInput);
    if (_speedBuf.length > c.motionMedianSamples) _speedBuf.removeAt(0);
    final motionSpeed = _median(_speedBuf);

    final wasMoving = _moving;
    if (motionSpeed >= c.movingSpeedMps) {
      _moving = true;
      _belowSince = null;
    } else if (motionSpeed < c.stoppedSpeedMps) {
      final since = _belowSince ??= t;
      if (t - since >= c.stopHoldMs) _moving = false;
    } else {
      _belowSince = null;
    }
    if (_belowSince == null) {
      _holdMs = 0;
      _holdM = 0;
    }

    if (prev != null && _moving) {
      final dtMs = t - prev.t;
      final double stepM;
      if (dtMs <= c.maxIntegrationGapMs) {
        stepM = (_prevSpeed! + current) / 2 * (dtMs / 1000);
      } else {
        final from = _countedPos!;
        stepM = haversineM(from.lat, from.lon, position.lat, position.lon);
      }
      _movingMs += dtMs;
      _distanceM += stepM;
      if (_belowSince != null) {
        _holdMs += dtMs;
        _holdM += stepM;
      }
    } else if (wasMoving && !_moving) {
      // Confirmed stop: take back what the hold period credited.
      _movingMs -= _holdMs;
      _distanceM -= _holdM;
      _holdMs = 0;
      _holdM = 0;
    }
    _countedPos = position;
    _prevSpeed = current;

    if (prev != null) {
      _history.add((t, _distanceM));
      final cutoff = t - c.speedWindowMs;
      while (_history.length >= 2 && _history[1].$1 <= cutoff) {
        _history.removeAt(0);
      }
      final (refT, refD) = _history.first;
      if (refT <= cutoff && fix.acc <= c.maxSpeedHorizontalAccuracyM) {
        final windowed = (_distanceM - refD) / ((t - refT) / 1000);
        if (windowed > _maxSpeedMps) _maxSpeedMps = windowed;
      }
    }

    final alt = s.altitude;
    final vacc = s.verticalAccuracy;
    if (alt != null &&
        alt.isFinite &&
        (vacc == null || vacc <= 0 || vacc <= c.maxVerticalAccuracyM)) {
      _altWindow.add((t, alt));
      final cutoff = t - c.elevationWindowMs;
      while (_altWindow.isNotEmpty && _altWindow.first.$1 <= cutoff) {
        _altWindow.removeAt(0);
      }
      final smoothed = _median([for (final (_, a) in _altWindow) a]);
      final ref = _elevRef;
      if (ref == null) {
        _elevRef = smoothed;
      } else if (smoothed - ref >= c.elevationThresholdM) {
        _gainM += smoothed - ref;
        _elevRef = smoothed;
      } else if (ref - smoothed >= c.elevationThresholdM) {
        _lossM += ref - smoothed;
        _elevRef = smoothed;
      }
    }

    final reported = s.horizontalAccuracy;
    if (reported != null && reported > 0) _accuracies.add(reported);
    _counts[PointStatus.accepted] = _counts[PointStatus.accepted]! + 1;
    _segLast = fix;
    final p = ProcessedPoint(
      seq: s.seq,
      timestampMs: t,
      latitude: s.latitude,
      longitude: s.longitude,
      status: PointStatus.accepted,
      segment: _segment,
      distanceM: _distanceM,
      speedMps: current,
      moving: _moving,
      smoothedLatitude: position.lat,
      smoothedLongitude: position.lon,
    );
    points.add(p);
    return p;
  }

  // -- results ---------------------------------------------------------------

  TrackSummary summary({required int startMs, required int endMs}) {
    final accSorted = [..._accuracies]..sort();
    final rejected = _counts.entries
        .where((e) => e.key.isRejected)
        .fold<int>(0, (sum, e) => sum + e.value);
    final accepted = _counts[PointStatus.accepted]!;
    return TrackSummary(
      distanceM: _distanceM,
      movingMs: _movingMs,
      elapsedMs: endMs - startMs > 0 ? endMs - startMs : 0,
      averageSpeedMps: _movingMs > 0 ? _distanceM / (_movingMs / 1000) : 0.0,
      maxSpeedMps: _maxSpeedMps,
      elevationGainM: _gainM,
      elevationLossM: _lossM,
      acceptedPoints: accepted,
      rejectedPoints: rejected,
      counts: Map.unmodifiable(_counts),
      accuracyP50M: _percentile(accSorted, 50),
      accuracyP95M: _percentile(accSorted, 95),
      interruptions: _interruptions,
      longestGapMs: _longestGapMs,
      segments: accepted > 0 ? _segment + 1 : 0,
    );
  }
}

/// Deterministic post-ride processing (and crash recovery): identical to
/// feeding the same samples and events live, because events are anchored to
/// sample sequence numbers.
TrackProcessor replay(
  List<LocationSample> samples,
  List<RecordingEvent> events, [
  GpsConfig config = const GpsConfig(),
]) {
  final proc = TrackProcessor(config);
  final ev = [...events]
    ..sort((a, b) {
      final bySeq = a.beforeSeq.compareTo(b.beforeSeq);
      return bySeq != 0 ? bySeq : a.timestampMs.compareTo(b.timestampMs);
    });
  var i = 0;
  for (final s in samples) {
    while (i < ev.length && ev[i].beforeSeq <= s.seq) {
      proc.apply(ev[i]);
      i += 1;
    }
    proc.add(s);
  }
  while (i < ev.length) {
    proc.apply(ev[i]);
    i += 1;
  }
  return proc;
}
