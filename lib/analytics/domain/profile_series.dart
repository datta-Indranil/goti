/// Elevation and speed along a ride, for the summary charts.
library;

class ProfileSample {
  const ProfileSample({
    required this.timestampMs,
    required this.distanceM,
    this.altitudeM,
    this.speedMps,
  });

  final int timestampMs;

  /// Cumulative ride distance.
  final double distanceM;
  final double? altitudeM;
  final double? speedMps;
}

class ProfilePoint {
  const ProfilePoint(this.distanceM, this.elevationM, this.speedMps);

  final double distanceM;
  final double? elevationM;
  final double? speedMps;
}

/// Smooths and thins accepted samples to at most [maxPoints] points.
///
/// Elevation uses a centred median over [elevationWindowMs] (GPS altitude is
/// noisy; this matches the window the recorder uses for climb). Speed uses a
/// centred mean over [speedWindowMs]. Points are then picked at evenly spaced
/// distances so long rides draw quickly.
List<ProfilePoint> buildProfile(
  List<ProfileSample> samples, {
  int maxPoints = 300,
  int elevationWindowMs = 20000,
  int speedWindowMs = 5000,
}) {
  final n = samples.length;
  if (n < 2) return const [];

  final elevation = List<double?>.filled(n, null);
  final speed = List<double?>.filled(n, null);
  var lo = 0, hi = 0;
  for (var i = 0; i < n; i++) {
    final t = samples[i].timestampMs;
    while (samples[lo].timestampMs < t - elevationWindowMs ~/ 2) {
      lo++;
    }
    while (hi + 1 < n &&
        samples[hi + 1].timestampMs <= t + elevationWindowMs ~/ 2) {
      hi++;
    }
    final alts = [for (var k = lo; k <= hi; k++) ?samples[k].altitudeM]..sort();
    if (alts.isNotEmpty) {
      final m = alts.length ~/ 2;
      elevation[i] = alts.length.isOdd ? alts[m] : (alts[m - 1] + alts[m]) / 2;
    }
  }
  lo = 0;
  hi = 0;
  for (var i = 0; i < n; i++) {
    final t = samples[i].timestampMs;
    while (samples[lo].timestampMs < t - speedWindowMs ~/ 2) {
      lo++;
    }
    while (hi + 1 < n &&
        samples[hi + 1].timestampMs <= t + speedWindowMs ~/ 2) {
      hi++;
    }
    var sum = 0.0;
    var count = 0;
    for (var k = lo; k <= hi; k++) {
      final s = samples[k].speedMps;
      if (s != null) {
        sum += s;
        count++;
      }
    }
    if (count > 0) speed[i] = sum / count;
  }

  // Pick the first sample at or beyond each grid distance first + k·step, so
  // overshoot doesn't accumulate.
  final first = samples.first.distanceM;
  final total = samples.last.distanceM - first;
  final step = total <= 0 ? 0.0 : total / (maxPoints - 1);
  final out = <ProfilePoint>[];
  var k = 0;
  for (var i = 0; i < n; i++) {
    final s = samples[i];
    final last = i == n - 1;
    final due = step > 0 ? s.distanceM >= first + k * step : i == 0;
    if (due || last) {
      out.add(ProfilePoint(s.distanceM, elevation[i], speed[i]));
      if (step > 0) k = ((s.distanceM - first) / step).floor() + 1;
    }
  }
  return out;
}
