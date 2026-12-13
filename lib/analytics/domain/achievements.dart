import 'periods.dart';
import 'ride_facts.dart';

/// Milestones derived only from recorded rides, so each one points at the
/// ride that earned it and anyone with the data can check it. Imported GPX
/// files don't count. Keys match `public.achievements.achievement_key`.
enum AchievementKind { firstRide, singleRide, total, climb, count, streak }

class AchievementDef {
  const AchievementDef(
    this.key,
    this.kind,
    this.threshold,
    this.title,
    this.description,
  );

  final String key;
  final AchievementKind kind;

  /// Metres, a ride count or a number of weeks, depending on [kind].
  final double threshold;
  final String title;
  final String description;
}

const achievementCatalog = <AchievementDef>[
  AchievementDef(
    'first_ride',
    AchievementKind.firstRide,
    1,
    'First ride',
    'Recorded your first ride with GOTI.',
  ),
  AchievementDef(
    'ride_10k',
    AchievementKind.singleRide,
    10000,
    '10 km ride',
    'Rode 10 km in a single ride.',
  ),
  AchievementDef(
    'ride_25k',
    AchievementKind.singleRide,
    25000,
    '25 km ride',
    'Rode 25 km in a single ride.',
  ),
  AchievementDef(
    'ride_50k',
    AchievementKind.singleRide,
    50000,
    '50 km ride',
    'Rode 50 km in a single ride.',
  ),
  AchievementDef(
    'ride_100k',
    AchievementKind.singleRide,
    100000,
    'Century',
    'Rode 100 km in a single ride.',
  ),
  AchievementDef(
    'total_100k',
    AchievementKind.total,
    100000,
    '100 km total',
    'Rode 100 km in total.',
  ),
  AchievementDef(
    'total_500k',
    AchievementKind.total,
    500000,
    '500 km total',
    'Rode 500 km in total.',
  ),
  AchievementDef(
    'total_1000k',
    AchievementKind.total,
    1000000,
    '1,000 km total',
    'Rode 1,000 km in total.',
  ),
  AchievementDef(
    'total_5000k',
    AchievementKind.total,
    5000000,
    '5,000 km total',
    'Rode 5,000 km in total.',
  ),
  AchievementDef(
    'total_10000k',
    AchievementKind.total,
    10000000,
    '10,000 km total',
    'Rode 10,000 km in total.',
  ),
  AchievementDef(
    'climb_500m',
    AchievementKind.climb,
    500,
    'Climber',
    'Climbed 500 m in a single ride.',
  ),
  AchievementDef(
    'climb_1000m',
    AchievementKind.climb,
    1000,
    'Mountain day',
    'Climbed 1,000 m in a single ride.',
  ),
  AchievementDef(
    'climb_total_everest',
    AchievementKind.total,
    8849,
    'Height of Everest',
    'Climbed 8,849 m in total.',
  ),
  AchievementDef(
    'rides_10',
    AchievementKind.count,
    10,
    '10 rides',
    'Recorded 10 rides.',
  ),
  AchievementDef(
    'rides_50',
    AchievementKind.count,
    50,
    '50 rides',
    'Recorded 50 rides.',
  ),
  AchievementDef(
    'rides_100',
    AchievementKind.count,
    100,
    '100 rides',
    'Recorded 100 rides.',
  ),
  AchievementDef(
    'streak_4w',
    AchievementKind.streak,
    4,
    'Four-week streak',
    'Rode in 4 consecutive weeks.',
  ),
  AchievementDef(
    'streak_12w',
    AchievementKind.streak,
    12,
    'Twelve-week streak',
    'Rode in 12 consecutive weeks.',
  ),
];

class EarnedAchievement {
  const EarnedAchievement({
    required this.def,
    required this.ride,
    required this.value,
  });

  final AchievementDef def;

  /// The ride that crossed the threshold.
  final RideFacts ride;

  /// The figure at that moment (ride distance, running total, streak length…).
  final double value;

  DateTime get achievedAt => ride.start;
}

/// Achievements earned by [rides], in the order they were earned.
List<EarnedAchievement> computeAchievements(List<RideFacts> rides) {
  final recorded = rides.where((r) => r.source == 'recorded').toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  final earned = <String, EarnedAchievement>{};

  void award(AchievementDef def, RideFacts ride, double value) {
    earned.putIfAbsent(
      def.key,
      () => EarnedAchievement(def: def, ride: ride, value: value),
    );
  }

  var totalDistance = 0.0, totalClimb = 0.0;
  var count = 0;
  DateTime? lastWeek;
  var streak = 0;

  for (final r in recorded) {
    count++;
    totalDistance += r.distanceM;
    totalClimb += r.elevationGainM;
    final week = startOfWeek(r.start);
    if (lastWeek == null) {
      streak = 1;
    } else if (week != lastWeek) {
      final expected = nextBucket(lastWeek, BucketSize.week);
      streak = week == expected ? streak + 1 : 1;
    }
    lastWeek = week;

    for (final def in achievementCatalog) {
      final (bool hit, double value) = switch (def.kind) {
        AchievementKind.firstRide => (true, 1.0),
        AchievementKind.singleRide => (
          r.distanceM >= def.threshold,
          r.distanceM,
        ),
        AchievementKind.climb => (
          r.elevationGainM >= def.threshold,
          r.elevationGainM,
        ),
        AchievementKind.total when def.key.startsWith('climb_') => (
          totalClimb >= def.threshold,
          totalClimb,
        ),
        AchievementKind.total => (
          totalDistance >= def.threshold,
          totalDistance,
        ),
        AchievementKind.count => (count >= def.threshold, count.toDouble()),
        AchievementKind.streak => (streak >= def.threshold, streak.toDouble()),
      };
      if (hit) award(def, r, value);
    }
  }
  final list = earned.values.toList()
    ..sort((a, b) {
      final c = a.achievedAt.compareTo(b.achievedAt);
      return c != 0
          ? c
          : achievementCatalog.indexOf(a.def) -
                achievementCatalog.indexOf(b.def);
    });
  return list;
}
