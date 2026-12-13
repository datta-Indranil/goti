/// Best efforts: the fastest time over standard distances inside one ride.
///
/// Input is the ride's accepted points with the cumulative distance the GPS
/// engine computed (docs/GPS_RECORDING.md), so efforts agree exactly with the
/// ride's total distance. An effort never spans a pause or a re-anchored jump
/// (a new segment), because time across a pause is not riding time.
library;

/// Bump when the algorithm changes; stored rows from older versions are
/// recomputed.
const bestEffortsAlgorithmVersion = 1;

/// Standard distances in metres.
const standardEffortDistances = [400, 1000, 5000, 10000, 20000, 40000, 100000];

String effortLabel(int distanceM) => switch (distanceM) {
  400 => '400 m',
  1000 => '1 km',
  _ when distanceM % 1000 == 0 => '${distanceM ~/ 1000} km',
  _ => '$distanceM m',
};

class EffortPoint {
  const EffortPoint({
    required this.timestampMs,
    required this.distanceM,
    required this.segment,
  });

  final int timestampMs;

  /// Cumulative distance of the ride at this point.
  final double distanceM;
  final int segment;
}

class BestEffort {
  const BestEffort({
    required this.distanceM,
    required this.elapsedMs,
    this.startDistanceM,
    this.endDistanceM,
  });

  final int distanceM;
  final int elapsedMs;

  /// Where in the ride the effort starts and ends (cumulative distance).
  /// Null for efforts pulled from the server, which stores only times.
  final double? startDistanceM;
  final double? endDistanceM;

  double get speedMps => elapsedMs <= 0 ? 0 : distanceM / (elapsedMs / 1000);

  @override
  String toString() =>
      'BestEffort($distanceM m in $elapsedMs ms @ $startDistanceM)';
}

/// Fastest time for each of [distances] that the ride covers.
///
/// Time is linear in distance between consecutive points, so the time to
/// cover D metres starting at distance x, T(x + D) − T(x), is piecewise
/// linear in x. Its minimum lies where the start or the end of the window
/// sits exactly on a point, so checking both cases (two two-pointer sweeps)
/// finds the exact optimum in O(n) per distance.
List<BestEffort> computeBestEfforts(
  List<EffortPoint> points, {
  List<int> distances = standardEffortDistances,
}) {
  final segments = <List<EffortPoint>>[];
  for (final p in points) {
    if (segments.isEmpty || segments.last.last.segment != p.segment) {
      segments.add([p]);
    } else {
      final last = segments.last.last;
      // Ignore out-of-order input defensively; the engine never produces it.
      if (p.timestampMs < last.timestampMs || p.distanceM < last.distanceM) {
        continue;
      }
      segments.last.add(p);
    }
  }

  final results = <BestEffort>[];
  for (final d in distances) {
    BestEffort? best;
    for (final seg in segments) {
      final e = _bestInSegment(seg, d.toDouble());
      if (e != null && (best == null || e.elapsedMs < best.elapsedMs)) {
        best = BestEffort(
          distanceM: d,
          elapsedMs: e.elapsedMs,
          startDistanceM: e.startDistanceM,
          endDistanceM: e.endDistanceM,
        );
      }
    }
    if (best != null) results.add(best);
  }
  return results;
}

BestEffort? _bestInSegment(List<EffortPoint> p, double d) {
  final n = p.length;
  if (n < 2 || p[n - 1].distanceM - p[0].distanceM < d) return null;

  double timeAt(int i, double x) {
    // Time at cumulative distance x, where p[i].distanceM <= x <= p[i+1].distanceM.
    final a = p[i], b = p[i + 1];
    final span = b.distanceM - a.distanceM;
    if (span <= 0) return a.timestampMs.toDouble();
    return a.timestampMs +
        (b.timestampMs - a.timestampMs) * (x - a.distanceM) / span;
  }

  var bestMs = double.infinity;
  var bestStart = 0.0;

  // Window ends on point j; the start is interpolated.
  var i = 0;
  for (var j = 1; j < n; j++) {
    final startX = p[j].distanceM - d;
    if (startX < p[0].distanceM) continue;
    while (i + 1 < j && p[i + 1].distanceM <= startX) {
      i++;
    }
    final t = p[j].timestampMs - timeAt(i, startX);
    if (t < bestMs) {
      bestMs = t;
      bestStart = startX;
    }
  }

  // Window starts on point i; the end is interpolated.
  var j = 0;
  for (var s = 0; s < n - 1; s++) {
    final endX = p[s].distanceM + d;
    if (endX > p[n - 1].distanceM) break;
    if (j < s) j = s;
    while (j + 1 < n - 1 && p[j + 1].distanceM < endX) {
      j++;
    }
    // Now p[j].distanceM < endX <= p[j+1].distanceM (or endX on p[j+1]).
    final t = timeAt(j, endX) - p[s].timestampMs;
    if (t < bestMs) {
      bestMs = t;
      bestStart = p[s].distanceM;
    }
  }

  if (bestMs.isInfinite) return null;
  return BestEffort(
    distanceM: d.round(),
    elapsedMs: bestMs.round(),
    startDistanceM: bestStart,
    endDistanceM: bestStart + d,
  );
}
