import 'package:drift/drift.dart';

import '../../../core/database/activity_scope.dart';
import '../../../core/database/app_database.dart';

/// Totals for a time window, computed from finished local activities.
class PeriodTotals {
  const PeriodTotals({
    required this.rides,
    required this.distanceM,
    required this.movingTime,
    required this.elevationGainM,
  });

  static const zero = PeriodTotals(
    rides: 0,
    distanceM: 0,
    movingTime: Duration.zero,
    elevationGainM: 0,
  );

  final int rides;
  final double distanceM;
  final Duration movingTime;
  final double elevationGainM;

  @override
  bool operator ==(Object other) =>
      other is PeriodTotals &&
      other.rides == rides &&
      other.distanceM == distanceM &&
      other.movingTime == movingTime &&
      other.elevationGainM == elevationGainM;

  @override
  int get hashCode => Object.hash(rides, distanceM, movingTime, elevationGainM);
}

/// The calendar week (Monday 00:00 local time to the next Monday) containing
/// [now], returned in UTC for querying.
({DateTime start, DateTime end}) weekBounds(DateTime now) {
  final local = now.toLocal();
  final startLocal = DateTime(
    local.year,
    local.month,
    local.day,
  ).subtract(Duration(days: local.weekday - DateTime.monday));
  // Constructing from calendar fields (not adding 7×24h) keeps DST-safe days.
  final endLocal = DateTime(
    startLocal.year,
    startLocal.month,
    startLocal.day + 7,
  );
  return (start: startLocal.toUtc(), end: endLocal.toUtc());
}

class ActivityStatsRepository {
  ActivityStatsRepository(this._db);

  final AppDatabase _db;

  /// Live totals for activities visible to [userId] that started in
  /// `[start, end)`.
  Stream<PeriodTotals> watchTotals(
    DateTime start,
    DateTime end, {
    String? userId,
  }) {
    final t = _db.activities;
    final rides = t.id.count();
    final distance = t.distanceM.sum();
    final moving = t.movingMs.sum();
    final elevation = t.elevationGainM.sum();
    final query = _db.selectOnly(t)
      ..addColumns([rides, distance, moving, elevation])
      ..where(
        finishedFor(t, userId) &
            t.startTime.isBiggerOrEqualValue(start) &
            t.startTime.isSmallerThanValue(end),
      );
    return query.watchSingle().map(
      (row) => PeriodTotals(
        rides: row.read(rides) ?? 0,
        distanceM: row.read(distance) ?? 0,
        movingTime: Duration(milliseconds: row.read(moving) ?? 0),
        elevationGainM: row.read(elevation) ?? 0,
      ),
    );
  }

  /// Most recent finished activities visible to [userId], newest first.
  Stream<List<LocalActivity>> watchRecent({int limit = 5, String? userId}) =>
      (_db.select(_db.activities)
            ..where((t) => finishedFor(t, userId))
            ..orderBy([(t) => OrderingTerm.desc(t.startTime)])
            ..limit(limit))
          .watch();
}
