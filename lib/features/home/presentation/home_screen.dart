import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../analytics/application/analytics_providers.dart';
import '../../../analytics/domain/best_efforts.dart';
import '../../../core/database/app_database.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/providers.dart';
import '../../../core/router/app_gate.dart';
import '../../../core/units/units.dart';
import '../../auth/application/auth_providers.dart';
import '../../progress/presentation/goals_screen.dart';
import '../../settings/presentation/sync_screens.dart';
import '../../progress/presentation/progress_widgets.dart';
import '../../settings/application/settings_providers.dart';
import '../application/home_providers.dart';
import '../data/activity_stats_repository.dart';

/// Dashboard. Every number comes from the local activities table; with no
/// rides it shows real zeros and explains what will appear.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide =
        MediaQuery.sizeOf(context).width >= GotiBreakpoints.contextPanel;
    final gutter = MediaQuery.sizeOf(context).width >= GotiBreakpoints.sidebar
        ? GotiSpace.gutterDesktop
        : GotiSpace.gutterMobile;

    final main = <Widget>[
      const _StatusBanners(),
      const GuestRidesBanner(),
      const _WeeklySnapshotCard(),
      if (!wide) ...[
        const _RecordsSnapshot(),
        const _AchievementsSnapshot(),
        const SizedBox(height: GotiSpace.xl),
        const _GoalsSnapshot(),
      ],
      const SizedBox(height: GotiSpace.xl),
      const _RecentActivities(),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Home')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          gutter,
          GotiSpace.sm,
          gutter,
          GotiSpace.xxl,
        ),
        children: [
          if (!wide)
            ...main
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: Column(children: main)),
                const SizedBox(width: GotiSpace.xl),
                const Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _GoalsSnapshot(),
                      _RecordsSnapshot(),
                      _AchievementsSnapshot(),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _StatusBanners extends ConsumerWidget {
  const _StatusBanners();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final guest = ref.watch(preferencesProvider).value?.guestMode ?? false;
    final signedIn = ref.watch(currentUserIdProvider) != null;
    final banners = <Widget>[
      if (!config.hasBackend)
        const InlineBanner(
          tone: BannerTone.warning,
          icon: Icons.cloud_off_outlined,
          message:
              'This build has no server configured. Everything is stored on '
              'this device only.',
        )
      else if (guest && !signedIn)
        const InlineBanner(
          icon: Icons.phone_android_outlined,
          message:
              'Guest mode: your data stays on this device. Sign in from '
              'Profile to sync across devices.',
        ),
    ];
    if (banners.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: GotiSpace.lg),
      child: Column(children: banners),
    );
  }
}

class _WeeklySnapshotCard extends ConsumerWidget {
  const _WeeklySnapshotCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totals = ref.watch(thisWeekTotalsProvider);
    final fmt = ref.watch(unitFormatterProvider);

    return GotiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader('This week'),
          const SizedBox(height: GotiSpace.md),
          switch (totals) {
            AsyncData(:final value) => _TotalsRow(totals: value, fmt: fmt),
            AsyncError() => const Text(
              "This week's totals couldn't be loaded.",
              style: GotiText.bodySecondary,
            ),
            _ => const SizedBox(
              height: 52,
              child: Center(child: CircularProgressIndicator()),
            ),
          },
        ],
      ),
    );
  }
}

class _TotalsRow extends StatelessWidget {
  const _TotalsRow({required this.totals, required this.fmt});

  final PeriodTotals totals;
  final UnitFormatter fmt;

  @override
  Widget build(BuildContext context) {
    return StatRow(
      children: [
        StatTile(label: 'Rides', measure: Measure('${totals.rides}', '')),
        StatTile(label: 'Distance', measure: fmt.distance(totals.distanceM)),
        StatTile(
          label: 'Moving time',
          measure: Measure(
            UnitFormatter.compactDuration(totals.movingTime),
            '',
          ),
        ),
        StatTile(
          label: 'Elevation',
          measure: fmt.elevation(totals.elevationGainM),
        ),
      ],
    );
  }
}

class _RecentActivities extends ConsumerWidget {
  const _RecentActivities();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentActivitiesProvider);
    final fmt = ref.watch(unitFormatterProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'Recent activities',
          trailing: (recent.value?.isEmpty ?? true)
              ? null
              : TextButton(
                  onPressed: () => context.go(Routes.history),
                  child: const Text('All activities'),
                ),
        ),
        const SizedBox(height: GotiSpace.md),
        switch (recent) {
          AsyncData(:final value) when value.isEmpty => const GotiCard(
            child: EmptyState(
              icon: Icons.directions_bike,
              title: 'No rides yet',
              message:
                  'Tap Record to track your first ride. Your weekly progress, '
                  'recent rides, records and goals will appear here.',
            ),
          ),
          AsyncData(:final value) => Column(
            children: [
              for (final a in value)
                Padding(
                  padding: const EdgeInsets.only(bottom: GotiSpace.md),
                  child: _ActivitySummaryCard(activity: a, fmt: fmt),
                ),
            ],
          ),
          AsyncError() => const Text(
            "Recent activities couldn't be loaded.",
            style: GotiText.bodySecondary,
          ),
          _ => const SizedBox.shrink(),
        },
      ],
    );
  }
}

class _ActivitySummaryCard extends StatelessWidget {
  const _ActivitySummaryCard({required this.activity, required this.fmt});

  final LocalActivity activity;
  final UnitFormatter fmt;

  @override
  Widget build(BuildContext context) {
    final when = DateFormat.yMMMd().add_jm().format(
      activity.startTime.toLocal(),
    );
    return GotiCard(
      onTap: () => context.push(Routes.activity(activity.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(activity.title, style: GotiText.title),
          const SizedBox(height: GotiSpace.xs),
          Text(when, style: GotiText.label),
          const SizedBox(height: GotiSpace.md),
          StatRow(
            children: [
              StatTile(
                label: 'Distance',
                measure: fmt.distance(activity.distanceM),
              ),
              StatTile(
                label: 'Moving time',
                measure: Measure(
                  UnitFormatter.compactDuration(
                    Duration(milliseconds: activity.movingMs),
                  ),
                  '',
                ),
              ),
              StatTile(
                label: 'Elevation',
                measure: fmt.elevation(activity.elevationGainM),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Active goals with progress, or an invitation to set one.
class _GoalsSnapshot extends ConsumerWidget {
  const _GoalsSnapshot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(goalProgressProvider).value;
    final fmt = ref.watch(unitFormatterProvider);
    if (progress == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Goals',
          trailing: TextButton(
            onPressed: () => context.go(Routes.goals),
            child: Text(progress.isEmpty ? 'Set a goal' : 'All goals'),
          ),
        ),
        const SizedBox(height: GotiSpace.sm),
        if (progress.isEmpty)
          const Text(
            'Set a weekly, monthly or yearly target and track it here.',
            style: GotiText.bodySecondary,
          )
        else
          for (final p in progress.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: GotiSpace.md),
              child: GoalProgressCard(progress: p, fmt: fmt),
            ),
      ],
    );
  }
}

/// The latest achievements; hidden until there are any.
class _AchievementsSnapshot extends ConsumerWidget {
  const _AchievementsSnapshot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final earned = ref.watch(achievementsProvider).value;
    if (earned == null || earned.isEmpty) return const SizedBox.shrink();
    final latest = [...earned]
      ..sort((a, b) => b.ride.start.compareTo(a.ride.start));
    return Padding(
      padding: const EdgeInsets.only(top: GotiSpace.lg),
      child: GotiCard(
        onTap: () => context.go(Routes.records),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              'Achievements',
              trailing: Text('${earned.length}', style: GotiText.label),
            ),
            const SizedBox(height: GotiSpace.sm),
            for (final a in latest.take(3))
              Padding(
                padding: const EdgeInsets.only(top: GotiSpace.sm),
                child: Row(
                  children: [
                    const Icon(
                      Icons.emoji_events_outlined,
                      color: GotiColors.accent,
                      size: 20,
                    ),
                    const SizedBox(width: GotiSpace.md),
                    Expanded(child: Text(a.def.title, style: GotiText.body)),
                    Text(
                      DateFormat('d MMM y').format(a.ride.start.toLocal()),
                      style: GotiText.label,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A few personal records; hidden until there are any.
class _RecordsSnapshot extends ConsumerWidget {
  const _RecordsSnapshot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = ref.watch(recordsProvider).value;
    final fmt = ref.watch(unitFormatterProvider);
    if (records == null || records.isEmpty) return const SizedBox.shrink();
    final efforts = records.efforts.take(3).toList();
    return Padding(
      padding: const EdgeInsets.only(top: GotiSpace.lg),
      child: GotiCard(
        onTap: () => context.go(Routes.records),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader('Personal records'),
            const SizedBox(height: GotiSpace.md),
            StatRow(
              children: [
                for (final e in efforts)
                  StatTile(
                    label: effortLabel(e.effort.distanceM),
                    measure: Measure(effortTime(e.effort.elapsedMs), ''),
                  ),
                if (records.longestRide case final r?)
                  StatTile(
                    label: 'Longest ride',
                    measure: fmt.distance(r.distanceM),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
