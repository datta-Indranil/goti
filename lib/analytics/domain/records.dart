import 'best_efforts.dart';
import 'periods.dart';
import 'ride_facts.dart';

/// Rides shorter than this don't count for the average-speed record, so a
/// short downhill can't beat real rides.
const minRideForSpeedRecordM = 5000.0;
const minMovingForSpeedRecordMs = 10 * 60 * 1000;

class EffortRecord {
  const EffortRecord({required this.ride, required this.effort});

  final RideFacts ride;
  final BestEffort effort;
}

class PeriodRecord {
  const PeriodRecord({required this.start, required this.distanceM});

  /// Local start of the month or year.
  final DateTime start;
  final double distanceM;
}

/// One time a record was set.
class RecordStep {
  const RecordStep({required this.start, required this.value, this.ride});

  /// When: the ride's start, or the start of the month or year.
  final DateTime start;

  /// Elapsed ms for efforts (lower is better); metres, m/s otherwise.
  final double value;
  final RideFacts? ride;
}

/// Keys of [PersonalRecords.history].
abstract final class RecordKey {
  static String effort(int distanceM) => 'effort:$distanceM';
  static const longest = 'longest';
  static const climb = 'climb';
  static const speed = 'speed';
  static const month = 'month';
  static const year = 'year';
}

/// The steps that beat the best so far, oldest first. Ties keep the earlier
/// one, as the records themselves do.
List<RecordStep> progression(
  Iterable<RecordStep> chronological, {
  bool lowerIsBetter = false,
}) {
  final out = <RecordStep>[];
  for (final s in chronological) {
    if (s.value <= 0) continue;
    final better =
        out.isEmpty ||
        (lowerIsBetter ? s.value < out.last.value : s.value > out.last.value);
    if (better) out.add(s);
  }
  return out;
}

class PersonalRecords {
  const PersonalRecords({
    required this.efforts,
    required this.longestRide,
    required this.biggestClimb,
    required this.fastestAverage,
    required this.bestMonth,
    required this.bestYear,
    required this.allTime,
    this.history = const {},
  });

  /// Best effort per standard distance (only distances someone has covered),
  /// in [standardEffortDistances] order.
  final List<EffortRecord> efforts;
  final RideFacts? longestRide;
  final RideFacts? biggestClimb;
  final RideFacts? fastestAverage;
  final PeriodRecord? bestMonth;
  final PeriodRecord? bestYear;
  final Totals allTime;

  /// How each record improved over time ([RecordKey]); the last step is the
  /// current record and the one before it the previous record.
  final Map<String, List<RecordStep>> history;

  /// The record before the current one, if it was ever beaten.
  RecordStep? previous(String key) {
    final h = history[key];
    return h == null || h.length < 2 ? null : h[h.length - 2];
  }

  bool get isEmpty => allTime.rides == 0;
}

/// Records over [rides]. [efforts] maps activity id to that ride's best
/// efforts. Ties go to the earlier ride (the one that set the record first).
PersonalRecords computeRecords(
  List<RideFacts> rides,
  Map<String, List<BestEffort>> efforts,
) {
  final sorted = [...rides]..sort((a, b) => a.start.compareTo(b.start));
  final byId = {for (final r in sorted) r.id: r};

  RideFacts? maxBy(
    double Function(RideFacts) f, [
    bool Function(RideFacts)? ok,
  ]) {
    RideFacts? best;
    for (final r in sorted) {
      if (ok != null && !ok(r)) continue;
      if (f(r) <= 0) continue;
      if (best == null || f(r) > f(best)) best = r;
    }
    return best;
  }

  final effortRecords = <EffortRecord>[];
  for (final d in standardEffortDistances) {
    EffortRecord? best;
    for (final r in sorted) {
      for (final e in efforts[r.id] ?? const <BestEffort>[]) {
        if (e.distanceM != d) continue;
        if (best == null || e.elapsedMs < best.effort.elapsedMs) {
          best = EffortRecord(ride: byId[r.id]!, effort: e);
        }
      }
    }
    if (best != null) effortRecords.add(best);
  }

  Map<DateTime, double> periodSums(BucketSize size) {
    final sums = <DateTime, double>{};
    for (final r in sorted) {
      final k = startOfBucket(r.start, size);
      sums[k] = (sums[k] ?? 0) + r.distanceM;
    }
    return sums;
  }

  PeriodRecord? bestPeriod(BucketSize size) {
    final sums = periodSums(size);
    PeriodRecord? best;
    for (final e in sums.entries) {
      if (e.value <= 0) continue;
      if (best == null ||
          e.value > best.distanceM ||
          (e.value == best.distanceM && e.key.isBefore(best.start))) {
        best = PeriodRecord(start: e.key, distanceM: e.value);
      }
    }
    return best;
  }

  bool speedOk(RideFacts r) =>
      r.distanceM >= minRideForSpeedRecordM &&
      r.movingMs >= minMovingForSpeedRecordMs;

  List<RecordStep> rideSteps(
    double Function(RideFacts) f, [
    bool Function(RideFacts)? ok,
  ]) => progression([
    for (final r in sorted)
      if (ok == null || ok(r)) RecordStep(start: r.start, value: f(r), ride: r),
  ]);

  List<RecordStep> periodSteps(BucketSize size) {
    final sums = periodSums(size).entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return progression([
      for (final e in sums) RecordStep(start: e.key, value: e.value),
    ]);
  }

  final history = <String, List<RecordStep>>{
    for (final d in standardEffortDistances)
      RecordKey.effort(d): progression([
        for (final r in sorted)
          for (final e in efforts[r.id] ?? const <BestEffort>[])
            if (e.distanceM == d)
              RecordStep(
                start: r.start,
                value: e.elapsedMs.toDouble(),
                ride: byId[r.id],
              ),
      ], lowerIsBetter: true),
    RecordKey.longest: rideSteps((r) => r.distanceM),
    RecordKey.climb: rideSteps((r) => r.elevationGainM),
    RecordKey.speed: rideSteps((r) => r.averageSpeedMps, speedOk),
    RecordKey.month: periodSteps(BucketSize.month),
    RecordKey.year: periodSteps(BucketSize.year),
  };

  return PersonalRecords(
    history: history,
    efforts: effortRecords,
    longestRide: maxBy((r) => r.distanceM),
    biggestClimb: maxBy((r) => r.elevationGainM),
    fastestAverage: maxBy((r) => r.averageSpeedMps, speedOk),
    bestMonth: bestPeriod(BucketSize.month),
    bestYear: bestPeriod(BucketSize.year),
    allTime: Totals.of(sorted),
  );
}
