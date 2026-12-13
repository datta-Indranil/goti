import 'periods.dart';

/// The figures analytics need from one finished activity.
class RideFacts {
  const RideFacts({
    required this.id,
    required this.title,
    required this.start,
    required this.distanceM,
    required this.movingMs,
    required this.elapsedMs,
    required this.elevationGainM,
    required this.averageSpeedMps,
    required this.maxSpeedMps,
    this.activityType = 'ride',
    this.source = 'recorded',
  });

  final String id;
  final String title;

  /// UTC.
  final DateTime start;
  final double distanceM;
  final int movingMs;
  final int elapsedMs;
  final double elevationGainM;
  final double averageSpeedMps;
  final double maxSpeedMps;
  final String activityType;

  /// recorded | imported_gpx
  final String source;
}

/// Sums for a set of rides.
class Totals {
  const Totals({
    this.rides = 0,
    this.distanceM = 0,
    this.movingMs = 0,
    this.elevationGainM = 0,
    this.longestRideM = 0,
  });

  factory Totals.of(Iterable<RideFacts> rides) {
    var n = 0, moving = 0;
    var dist = 0.0, elev = 0.0, longest = 0.0;
    for (final r in rides) {
      n++;
      dist += r.distanceM;
      moving += r.movingMs;
      elev += r.elevationGainM;
      if (r.distanceM > longest) longest = r.distanceM;
    }
    return Totals(
      rides: n,
      distanceM: dist,
      movingMs: moving,
      elevationGainM: elev,
      longestRideM: longest,
    );
  }

  static const zero = Totals();

  final int rides;
  final double distanceM;
  final int movingMs;
  final double elevationGainM;
  final double longestRideM;

  Duration get movingTime => Duration(milliseconds: movingMs);

  /// Distance over moving time; 0 without moving time.
  double get averageSpeedMps =>
      movingMs <= 0 ? 0 : distanceM / (movingMs / 1000);

  double metric(Metric m) => switch (m) {
    Metric.distance => distanceM,
    Metric.time => movingMs / 1000,
    Metric.elevation => elevationGainM,
    Metric.rides => rides.toDouble(),
  };

  @override
  bool operator ==(Object other) =>
      other is Totals &&
      other.rides == rides &&
      other.distanceM == distanceM &&
      other.movingMs == movingMs &&
      other.elevationGainM == elevationGainM &&
      other.longestRideM == longestRideM;

  @override
  int get hashCode =>
      Object.hash(rides, distanceM, movingMs, elevationGainM, longestRideM);
}

enum Metric {
  distance('Distance'),
  time('Moving time'),
  elevation('Climb'),
  rides('Rides');

  const Metric(this.label);
  final String label;
}

/// Relative change from [previous] to [current]: null when there is nothing
/// to compare with (previous is zero).
double? relativeChange(double current, double previous) =>
    previous <= 0 ? null : (current - previous) / previous;

class PeriodSummary {
  const PeriodSummary({
    required this.window,
    required this.current,
    required this.previous,
    required this.buckets,
  });

  final PeriodWindow window;
  final Totals current;

  /// Null for all time.
  final Totals? previous;

  /// One entry per bucket of [window], oldest first.
  final List<({DateTime start, Totals totals})> buckets;
}

/// Totals for the window, the previous window and each bucket.
PeriodSummary summarise(PeriodWindow window, List<RideFacts> rides) {
  final current = <RideFacts>[];
  final previous = <RideFacts>[];
  for (final r in rides) {
    if (window.current.contains(r.start)) {
      current.add(r);
    } else if (window.previous?.contains(r.start) ?? false) {
      previous.add(r);
    }
  }
  final starts = window.buckets();
  final groups = [for (final _ in starts) <RideFacts>[]];
  for (final r in current) {
    final b = startOfBucket(r.start, window.bucket);
    final i = starts.indexOf(b);
    if (i >= 0) groups[i].add(r);
  }
  return PeriodSummary(
    window: window,
    current: Totals.of(current),
    previous: window.previous == null ? null : Totals.of(previous),
    buckets: [
      for (var i = 0; i < starts.length; i++)
        (start: starts[i], totals: Totals.of(groups[i])),
    ],
  );
}
