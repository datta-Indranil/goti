import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/providers.dart';
import '../../features/auth/application/auth_providers.dart';
import '../data/activity_library.dart';
import '../data/best_efforts_store.dart';
import '../data/goals_repository.dart';
import '../domain/achievements.dart';
import '../domain/best_efforts.dart';
import '../domain/goals.dart';
import '../domain/periods.dart';
import '../domain/records.dart';
import '../domain/ride_facts.dart';

final activityLibraryProvider = Provider<ActivityLibrary>(
  (ref) => ActivityLibrary(ref.watch(databaseProvider)),
);

final bestEffortsStoreProvider = Provider<BestEffortsStore>(
  (ref) => BestEffortsStore(ref.watch(databaseProvider)),
);

final goalsRepositoryProvider = Provider<GoalsRepository>(
  (ref) => GoalsRepository(
    ref.watch(databaseProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Finished activities visible to the current user, newest first.
final finishedActivitiesProvider = StreamProvider<List<LocalActivity>>(
  (ref) => ref
      .watch(activityLibraryProvider)
      .watchFinished(ref.watch(currentUserIdProvider)),
);

final rideFactsProvider = Provider<AsyncValue<List<RideFacts>>>(
  (ref) => ref
      .watch(finishedActivitiesProvider)
      .whenData((l) => l.map(factsOf).toList()),
);

/// Best efforts by activity id. Missing ones are computed first.
final bestEffortsProvider = StreamProvider<Map<String, List<BestEffort>>>((
  ref,
) async* {
  final store = ref.watch(bestEffortsStoreProvider);
  final userId = ref.watch(currentUserIdProvider);
  await store.backfill(userId);
  yield* store.watchAll(userId);
});

final activityBestEffortsProvider =
    StreamProvider.family<List<BestEffort>, String>(
      (ref, id) => ref.watch(bestEffortsStoreProvider).watchFor(id),
    );

final recordsProvider = Provider<AsyncValue<PersonalRecords>>((ref) {
  final rides = ref.watch(rideFactsProvider);
  final efforts = ref.watch(bestEffortsProvider);
  return switch ((rides, efforts)) {
    (AsyncData(value: final r), AsyncData(value: final e)) => AsyncData(
      computeRecords(r, e),
    ),
    (AsyncError(:final error, :final stackTrace), _) ||
    (
      _,
      AsyncError(:final error, :final stackTrace),
    ) => AsyncError(error, stackTrace),
    _ => const AsyncLoading(),
  };
});

final achievementsProvider = Provider<AsyncValue<List<EarnedAchievement>>>(
  (ref) => ref.watch(rideFactsProvider).whenData(computeAchievements),
);

class AnalyticsPeriodNotifier extends Notifier<AnalyticsPeriod> {
  @override
  AnalyticsPeriod build() => AnalyticsPeriod.days30;

  void select(AnalyticsPeriod p) => state = p;
}

final analyticsPeriodProvider =
    NotifierProvider<AnalyticsPeriodNotifier, AnalyticsPeriod>(
      AnalyticsPeriodNotifier.new,
    );

final periodSummaryProvider = Provider<AsyncValue<PeriodSummary>>((ref) {
  final period = ref.watch(analyticsPeriodProvider);
  final now = ref.watch(clockProvider)();
  return ref.watch(rideFactsProvider).whenData((rides) {
    DateTime? first;
    for (final r in rides) {
      if (first == null || r.start.isBefore(first)) first = r.start;
    }
    return summarise(
      windowFor(period, now, firstActivity: first?.toLocal()),
      rides,
    );
  });
});

final goalsProvider = StreamProvider<List<Goal>>(
  (ref) => ref
      .watch(goalsRepositoryProvider)
      .watch(ref.watch(currentUserIdProvider)),
);

/// Progress of every active goal at the current time.
final goalProgressProvider = Provider<AsyncValue<List<GoalProgress>>>((ref) {
  final goals = ref.watch(goalsProvider);
  final rides = ref.watch(rideFactsProvider);
  final now = ref.watch(clockProvider)();
  return switch ((goals, rides)) {
    (AsyncData(value: final g), AsyncData(value: final r)) => AsyncData([
      for (final goal in g)
        if (!goal.archived) goalProgress(goal, r, now),
    ]),
    (AsyncError(:final error, :final stackTrace), _) ||
    (
      _,
      AsyncError(:final error, :final stackTrace),
    ) => AsyncError(error, stackTrace),
    _ => const AsyncLoading(),
  };
});
