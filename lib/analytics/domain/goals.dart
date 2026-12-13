import 'periods.dart';
import 'ride_facts.dart';

/// Names match `public.goal_type` / `public.goal_period`.
enum GoalType {
  distance('distance', 'Distance'),
  rideCount('ride_count', 'Rides'),
  longestRide('longest_ride', 'Longest ride'),
  elevation('elevation', 'Climb');

  const GoalType(this.dbName, this.label);
  final String dbName;
  final String label;

  static GoalType fromDb(String v) => values.firstWhere((e) => e.dbName == v);
}

enum GoalPeriod {
  week('week', 'Weekly'),
  month('month', 'Monthly'),
  year('year', 'Yearly'),
  once('once', 'By a date');

  const GoalPeriod(this.dbName, this.label);
  final String dbName;
  final String label;

  static GoalPeriod fromDb(String v) => values.firstWhere((e) => e.dbName == v);
}

class Goal {
  const Goal({
    required this.id,
    required this.type,
    required this.period,
    required this.target,
    required this.startsOn,
    this.endsOn,
    this.activityType,
    this.archived = false,
  });

  final String id;
  final GoalType type;
  final GoalPeriod period;

  /// Metres for distance, longest ride and climb; a count for rides.
  final double target;

  /// Local midnight.
  final DateTime startsOn;

  /// Last day (inclusive) for one-off goals; null means open-ended.
  final DateTime? endsOn;
  final String? activityType;
  final bool archived;
}

class GoalProgress {
  const GoalProgress({
    required this.goal,
    required this.range,
    required this.value,
  });

  final Goal goal;
  final DateRange range;

  /// Same unit as [Goal.target].
  final double value;

  double get fraction =>
      goal.target <= 0 ? 0 : (value / goal.target).clamp(0, 1).toDouble();
  bool get met => value >= goal.target;
  double get remaining => met ? 0 : goal.target - value;
}

/// The window a goal is measured over at [now]. Recurring goals use the
/// current calendar week (Monday start), month or year; one-off goals run
/// from their start date through their end date.
DateRange goalRange(Goal g, DateTime now) {
  switch (g.period) {
    case GoalPeriod.week:
      final s = startOfWeek(now);
      return DateRange(s, nextBucket(s, BucketSize.week));
    case GoalPeriod.month:
      final s = startOfMonth(now);
      return DateRange(s, nextBucket(s, BucketSize.month));
    case GoalPeriod.year:
      final s = startOfYear(now);
      return DateRange(s, nextBucket(s, BucketSize.year));
    case GoalPeriod.once:
      final last = g.endsOn ?? startOfDay(now);
      return DateRange(
        startOfDay(g.startsOn),
        DateTime(last.year, last.month, last.day + 1),
      );
  }
}

double goalValue(GoalType type, Iterable<RideFacts> rides) {
  final t = Totals.of(rides);
  return switch (type) {
    GoalType.distance => t.distanceM,
    GoalType.rideCount => t.rides.toDouble(),
    GoalType.longestRide => t.longestRideM,
    GoalType.elevation => t.elevationGainM,
  };
}

Iterable<RideFacts> _matching(Goal g, DateRange range, List<RideFacts> rides) =>
    rides.where(
      (r) =>
          range.contains(r.start) &&
          (g.activityType == null || g.activityType == r.activityType),
    );

GoalProgress goalProgress(Goal g, List<RideFacts> rides, DateTime now) {
  final range = goalRange(g, now);
  return GoalProgress(
    goal: g,
    range: range,
    value: goalValue(g.type, _matching(g, range, rides)),
  );
}

/// Finished periods of a recurring goal since it started, newest first, with
/// whether each was met. Used for history and "goal met" achievements.
List<GoalProgress> pastPeriods(
  Goal g,
  List<RideFacts> rides,
  DateTime now, {
  int limit = 12,
}) {
  final size = switch (g.period) {
    GoalPeriod.week => BucketSize.week,
    GoalPeriod.month => BucketSize.month,
    GoalPeriod.year => BucketSize.year,
    GoalPeriod.once => null,
  };
  if (size == null) return const [];
  final out = <GoalProgress>[];
  final first = startOfBucket(g.startsOn, size);
  var end = startOfBucket(now, size);
  while (out.length < limit && end.isAfter(first)) {
    final start = _previousBucket(end, size);
    final range = DateRange(start, end);
    out.add(
      GoalProgress(
        goal: g,
        range: range,
        value: goalValue(g.type, _matching(g, range, rides)),
      ),
    );
    end = start;
  }
  return out;
}

DateTime _previousBucket(DateTime start, BucketSize size) => switch (size) {
  BucketSize.day => DateTime(start.year, start.month, start.day - 1),
  BucketSize.week => DateTime(start.year, start.month, start.day - 7),
  BucketSize.month => DateTime(start.year, start.month - 1),
  BucketSize.year => DateTime(start.year - 1),
};
