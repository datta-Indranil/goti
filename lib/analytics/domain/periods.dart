/// Calendar arithmetic for analytics. Everything is computed from local
/// calendar fields (never by adding 24 h multiples), so days stay correct
/// across daylight-saving changes. Ranges are half-open: [start, end).
library;

enum BucketSize { day, week, month, year }

enum AnalyticsPeriod {
  days7('7D', 'Last 7 days', 'previous 7 days'),
  days30('30D', 'Last 30 days', 'previous 30 days'),
  months3('3M', 'Last 13 weeks', 'previous 13 weeks'),
  months6('6M', 'Last 26 weeks', 'previous 26 weeks'),
  year1('1Y', 'Last 12 months', 'previous 12 months'),
  all('All', 'All time', '');

  const AnalyticsPeriod(this.chip, this.title, this.previousLabel);

  final String chip;
  final String title;

  /// Empty for [all], which has no previous period.
  final String previousLabel;
}

class DateRange {
  const DateRange(this.start, this.end);

  /// Local times.
  final DateTime start;
  final DateTime end;

  bool contains(DateTime t) {
    final l = t.toLocal();
    return !l.isBefore(start) && l.isBefore(end);
  }

  @override
  bool operator ==(Object other) =>
      other is DateRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'DateRange($start – $end)';
}

class PeriodWindow {
  const PeriodWindow({
    required this.current,
    required this.previous,
    required this.bucket,
  });

  final DateRange current;

  /// Equal-length window right before [current]; null for all time.
  final DateRange? previous;
  final BucketSize bucket;

  /// Bucket start times covering [current], oldest first.
  List<DateTime> buckets() {
    final out = <DateTime>[];
    var t = startOfBucket(current.start, bucket);
    while (t.isBefore(current.end)) {
      out.add(t);
      t = nextBucket(t, bucket);
    }
    return out;
  }
}

DateTime startOfDay(DateTime t) {
  final l = t.toLocal();
  return DateTime(l.year, l.month, l.day);
}

/// Monday 00:00 of the week containing [t] (ISO weeks).
DateTime startOfWeek(DateTime t) {
  final d = startOfDay(t);
  return DateTime(d.year, d.month, d.day - (d.weekday - DateTime.monday));
}

DateTime startOfMonth(DateTime t) {
  final l = t.toLocal();
  return DateTime(l.year, l.month);
}

DateTime startOfYear(DateTime t) => DateTime(t.toLocal().year);

DateTime startOfBucket(DateTime t, BucketSize size) => switch (size) {
  BucketSize.day => startOfDay(t),
  BucketSize.week => startOfWeek(t),
  BucketSize.month => startOfMonth(t),
  BucketSize.year => startOfYear(t),
};

DateTime nextBucket(DateTime start, BucketSize size) => switch (size) {
  BucketSize.day => DateTime(start.year, start.month, start.day + 1),
  BucketSize.week => DateTime(start.year, start.month, start.day + 7),
  BucketSize.month => DateTime(start.year, start.month + 1),
  BucketSize.year => DateTime(start.year + 1),
};

/// The window for [period] ending with today. [firstActivity] sets where
/// "all time" begins (the current month when there are no activities).
PeriodWindow windowFor(
  AnalyticsPeriod period,
  DateTime now, {
  DateTime? firstActivity,
}) {
  final today = startOfDay(now);
  final tomorrow = DateTime(today.year, today.month, today.day + 1);

  PeriodWindow rollingDays(int n) {
    final start = DateTime(today.year, today.month, today.day - (n - 1));
    final prevStart = DateTime(start.year, start.month, start.day - n);
    return PeriodWindow(
      current: DateRange(start, tomorrow),
      previous: DateRange(prevStart, start),
      bucket: BucketSize.day,
    );
  }

  PeriodWindow weeks(int n) {
    final thisWeek = startOfWeek(now);
    final start = DateTime(
      thisWeek.year,
      thisWeek.month,
      thisWeek.day - 7 * (n - 1),
    );
    final end = DateTime(thisWeek.year, thisWeek.month, thisWeek.day + 7);
    final prevStart = DateTime(start.year, start.month, start.day - 7 * n);
    return PeriodWindow(
      current: DateRange(start, end),
      previous: DateRange(prevStart, start),
      bucket: BucketSize.week,
    );
  }

  switch (period) {
    case AnalyticsPeriod.days7:
      return rollingDays(7);
    case AnalyticsPeriod.days30:
      return rollingDays(30);
    case AnalyticsPeriod.months3:
      return weeks(13);
    case AnalyticsPeriod.months6:
      return weeks(26);
    case AnalyticsPeriod.year1:
      final thisMonth = startOfMonth(now);
      final start = DateTime(thisMonth.year, thisMonth.month - 11);
      final end = DateTime(thisMonth.year, thisMonth.month + 1);
      return PeriodWindow(
        current: DateRange(start, end),
        previous: DateRange(DateTime(start.year, start.month - 12), start),
        bucket: BucketSize.month,
      );
    case AnalyticsPeriod.all:
      final first = startOfMonth(firstActivity ?? now);
      final end = DateTime(today.year, today.month + 1);
      final months = (end.year - first.year) * 12 + (end.month - first.month);
      // Monthly bars up to three years, yearly beyond that.
      final bucket = months > 36 ? BucketSize.year : BucketSize.month;
      return PeriodWindow(
        current: DateRange(
          bucket == BucketSize.year ? startOfYear(first) : first,
          bucket == BucketSize.year ? DateTime(today.year + 1) : end,
        ),
        previous: null,
        bucket: bucket,
      );
  }
}

/// ISO-8601 week key such as `2026-W50` (the week's Thursday decides the
/// year), used for weekly goal periods.
String isoWeekKey(DateTime t) {
  final d = startOfDay(t);
  final thursday = DateTime(d.year, d.month, d.day + (4 - d.weekday));
  // Count days in UTC so a DST change can't make a day 23 or 25 hours long.
  final dayOfYear = DateTime.utc(
    thursday.year,
    thursday.month,
    thursday.day,
  ).difference(DateTime.utc(thursday.year)).inDays;
  final week = dayOfYear ~/ 7 + 1;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

String _two(int v) => v.toString().padLeft(2, '0');

/// `YYYY-MM-DD` for a calendar date.
String dateKey(DateTime t) {
  final l = t.toLocal();
  return '${l.year}-${_two(l.month)}-${_two(l.day)}';
}

/// Parses `YYYY-MM-DD` into local midnight.
DateTime parseDateKey(String key) {
  final parts = key.split('-').map(int.parse).toList();
  return DateTime(parts[0], parts[1], parts[2]);
}
