import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/providers.dart';
import '../../auth/application/auth_providers.dart';
import '../data/activity_stats_repository.dart';

final activityStatsRepositoryProvider = Provider<ActivityStatsRepository>(
  (ref) => ActivityStatsRepository(ref.watch(databaseProvider)),
);

final thisWeekTotalsProvider = StreamProvider<PeriodTotals>((ref) {
  final bounds = weekBounds(ref.watch(clockProvider)());
  return ref
      .watch(activityStatsRepositoryProvider)
      .watchTotals(
        bounds.start,
        bounds.end,
        userId: ref.watch(currentUserIdProvider),
      );
});

final recentActivitiesProvider = StreamProvider<List<LocalActivity>>(
  (ref) => ref
      .watch(activityStatsRepositoryProvider)
      .watchRecent(userId: ref.watch(currentUserIdProvider)),
);
