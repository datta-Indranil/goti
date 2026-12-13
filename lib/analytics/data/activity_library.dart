import 'package:drift/drift.dart';

import '../../core/database/activity_scope.dart';
import '../../core/database/app_database.dart';
import '../domain/periods.dart';
import '../domain/ride_facts.dart';

enum HistorySort {
  newest('Newest first'),
  oldest('Oldest first'),
  distance('Longest distance'),
  duration('Longest moving time'),
  climb('Most climb'),
  speed('Fastest average');

  const HistorySort(this.label);
  final String label;
}

/// Filters for the activity history. Everything is optional.
class HistoryQuery {
  const HistoryQuery({
    this.text = '',
    this.types = const {},
    this.from,
    this.to,
    this.minDistanceM,
    this.maxDistanceM,
    this.sort = HistorySort.newest,
  });

  /// Case-insensitive match on title and description.
  final String text;

  /// Empty means every type.
  final Set<String> types;

  /// Inclusive local calendar days.
  final DateTime? from;
  final DateTime? to;
  final double? minDistanceM;
  final double? maxDistanceM;
  final HistorySort sort;

  bool get hasFilters =>
      types.isNotEmpty ||
      from != null ||
      to != null ||
      minDistanceM != null ||
      maxDistanceM != null;

  int get filterCount => [
    types.isNotEmpty,
    from != null || to != null,
    minDistanceM != null || maxDistanceM != null,
  ].where((x) => x).length;

  HistoryQuery copyWith({
    String? text,
    Set<String>? types,
    DateTime? Function()? from,
    DateTime? Function()? to,
    double? Function()? minDistanceM,
    double? Function()? maxDistanceM,
    HistorySort? sort,
  }) => HistoryQuery(
    text: text ?? this.text,
    types: types ?? this.types,
    from: from == null ? this.from : from(),
    to: to == null ? this.to : to(),
    minDistanceM: minDistanceM == null ? this.minDistanceM : minDistanceM(),
    maxDistanceM: maxDistanceM == null ? this.maxDistanceM : maxDistanceM(),
    sort: sort ?? this.sort,
  );

  HistoryQuery clearFilters() => HistoryQuery(text: text, sort: sort);

  bool matches(LocalActivity a) {
    final q = text.trim().toLowerCase();
    if (q.isNotEmpty &&
        !a.title.toLowerCase().contains(q) &&
        !(a.description?.toLowerCase().contains(q) ?? false)) {
      return false;
    }
    if (types.isNotEmpty && !types.contains(a.activityType)) return false;
    final day = startOfDay(a.startTime);
    if (from != null && day.isBefore(startOfDay(from!))) return false;
    if (to != null && day.isAfter(startOfDay(to!))) return false;
    if (minDistanceM != null && a.distanceM < minDistanceM!) return false;
    if (maxDistanceM != null && a.distanceM > maxDistanceM!) return false;
    return true;
  }

  List<LocalActivity> apply(Iterable<LocalActivity> all) {
    final list = all.where(matches).toList();
    int byStart(LocalActivity a, LocalActivity b) =>
        b.startTime.compareTo(a.startTime);
    int desc(num x, num y) => y.compareTo(x);
    list.sort(
      (a, b) => switch (sort) {
        HistorySort.newest => byStart(a, b),
        HistorySort.oldest => -byStart(a, b),
        HistorySort.distance => desc(a.distanceM, b.distanceM),
        HistorySort.duration => desc(a.movingMs, b.movingMs),
        HistorySort.climb => desc(a.elevationGainM, b.elevationGainM),
        HistorySort.speed => desc(a.averageSpeedMps, b.averageSpeedMps),
      },
    );
    return list;
  }
}

RideFacts factsOf(LocalActivity a) => RideFacts(
  id: a.id,
  title: a.title,
  start: a.startTime,
  distanceM: a.distanceM,
  movingMs: a.movingMs,
  elapsedMs: a.elapsedMs,
  elevationGainM: a.elevationGainM,
  averageSpeedMps: a.averageSpeedMps,
  maxSpeedMps: a.maxSpeedMps,
  activityType: a.activityType,
  source: a.source,
);

/// Read access to finished activities for history, analytics and records.
class ActivityLibrary {
  ActivityLibrary(this._db);

  final AppDatabase _db;

  /// Every finished activity visible to [userId], newest first.
  Stream<List<LocalActivity>> watchFinished(String? userId) =>
      (_db.select(_db.activities)
            ..where((t) => finishedFor(t, userId))
            ..orderBy([(t) => OrderingTerm.desc(t.startTime)]))
          .watch();

  Stream<List<RideFacts>> watchFacts(String? userId) =>
      watchFinished(userId).map((l) => l.map(factsOf).toList());

  /// Activity types present, for the history filter.
  static List<String> typesIn(Iterable<LocalActivity> all) =>
      ({for (final a in all) a.activityType}.toList()..sort());
}
