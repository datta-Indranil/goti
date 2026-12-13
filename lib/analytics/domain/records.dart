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

class PersonalRecords {
  const PersonalRecords({
    required this.efforts,
    required this.longestRide,
    required this.biggestClimb,
    required this.fastestAverage,
    required this.bestMonth,
    required this.bestYear,
    required this.allTime,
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

  PeriodRecord? bestPeriod(BucketSize size) {
    final sums = <DateTime, double>{};
    for (final r in sorted) {
      final k = startOfBucket(r.start, size);
      sums[k] = (sums[k] ?? 0) + r.distanceM;
    }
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

  return PersonalRecords(
    efforts: effortRecords,
    longestRide: maxBy((r) => r.distanceM),
    biggestClimb: maxBy((r) => r.elevationGainM),
    fastestAverage: maxBy(
      (r) => r.averageSpeedMps,
      (r) =>
          r.distanceM >= minRideForSpeedRecordM &&
          r.movingMs >= minMovingForSpeedRecordMs,
    ),
    bestMonth: bestPeriod(BucketSize.month),
    bestYear: bestPeriod(BucketSize.year),
    allTime: Totals.of(sorted),
  );
}
