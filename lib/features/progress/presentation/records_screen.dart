import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../analytics/application/analytics_providers.dart';
import '../../../analytics/domain/achievements.dart';
import '../../../analytics/domain/best_efforts.dart';
import '../../../analytics/domain/records.dart';
import '../../../analytics/domain/ride_facts.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/router/app_gate.dart';
import '../../../core/units/units.dart';
import '../../settings/application/settings_providers.dart';
import 'progress_widgets.dart';

/// Personal records and achievements, all derived from local rides. Each
/// entry opens the ride that set it.
class RecordsScreen extends ConsumerWidget {
  const RecordsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = ref.watch(recordsProvider);
    final achievements = ref.watch(achievementsProvider);
    final fmt = ref.watch(unitFormatterProvider);
    final wide = MediaQuery.sizeOf(context).width >= GotiBreakpoints.sidebar;
    final gutter = wide ? GotiSpace.gutterDesktop : GotiSpace.gutterMobile;

    return Scaffold(
      appBar: AppBar(title: const Text('Records & achievements')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          gutter,
          GotiSpace.sm,
          gutter,
          GotiSpace.xxl,
        ),
        children: [
          ReadableWidth(
            maxWidth: 820,
            child: switch (records) {
              AsyncData(:final value) when value.isEmpty => const GotiCard(
                child: EmptyState(
                  icon: Icons.emoji_events_outlined,
                  title: 'No records yet',
                  message:
                      'Your fastest 400 m, 1 km, 5 km and longer efforts, '
                      'longest ride and biggest climb appear after your first '
                      'ride.',
                ),
              ),
              AsyncData(:final value) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Efforts(records: value, fmt: fmt),
                  const SizedBox(height: GotiSpace.lg),
                  _Bests(records: value, fmt: fmt),
                  const SizedBox(height: GotiSpace.xl),
                  _Achievements(
                    earned: achievements.value ?? const [],
                    fmt: fmt,
                  ),
                ],
              ),
              AsyncError() => const Text(
                "Records couldn't be loaded.",
                style: GotiText.bodySecondary,
              ),
              _ => const Padding(
                padding: EdgeInsets.all(GotiSpace.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
            },
          ),
        ],
      ),
    );
  }
}

class _Efforts extends StatelessWidget {
  const _Efforts({required this.records, required this.fmt});

  final PersonalRecords records;
  final UnitFormatter fmt;

  @override
  Widget build(BuildContext context) {
    final covered = {for (final e in records.efforts) e.effort.distanceM};
    final next = standardEffortDistances.where((d) => !covered.contains(d));
    return GotiCard(
      padding: const EdgeInsets.symmetric(vertical: GotiSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: GotiSpace.lg),
            child: SectionHeader('Best efforts'),
          ),
          const SizedBox(height: GotiSpace.sm),
          if (records.efforts.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: GotiSpace.lg),
              child: Text(
                'Ride at least 400 m without pausing to set your first best '
                'effort.',
                style: GotiText.bodySecondary,
              ),
            ),
          for (final e in records.efforts)
            _RecordRow(
              label: effortLabel(e.effort.distanceM),
              value: effortTime(e.effort.elapsedMs),
              detail: '${fmt.speed(e.effort.speedMps)}',
              ride: e.ride,
              history:
                  records.history[RecordKey.effort(e.effort.distanceM)] ??
                  const [],
              format: (ms) => effortTime(ms.round()),
              lowerIsBetter: true,
              // effortTime shows whole seconds (truncated).
              displayed: (ms) => (ms.round() ~/ 1000) * 1000.0,
            ),
          if (next.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                GotiSpace.lg,
                GotiSpace.sm,
                GotiSpace.lg,
                0,
              ),
              child: Text(
                'Not set yet: ${next.map(effortLabel).join(', ')}.',
                style: GotiText.label,
              ),
            ),
        ],
      ),
    );
  }
}

class _Bests extends StatelessWidget {
  const _Bests({required this.records, required this.fmt});

  final PersonalRecords records;
  final UnitFormatter fmt;

  @override
  Widget build(BuildContext context) {
    final r = records;
    return GotiCard(
      padding: const EdgeInsets.symmetric(vertical: GotiSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: GotiSpace.lg),
            child: SectionHeader('Personal bests'),
          ),
          const SizedBox(height: GotiSpace.sm),
          if (r.longestRide case final ride?)
            _RecordRow(
              label: 'Longest ride',
              value: '${fmt.distance(ride.distanceM)}',
              ride: ride,
              history: r.history[RecordKey.longest] ?? const [],
              format: (m) => '${fmt.distance(m)}',
            ),
          if (r.biggestClimb case final ride?)
            _RecordRow(
              label: 'Biggest climb',
              value: '${fmt.elevation(ride.elevationGainM)}',
              ride: ride,
              history: r.history[RecordKey.climb] ?? const [],
              format: (m) => '${fmt.elevation(m)}',
            ),
          if (r.fastestAverage case final ride?)
            _RecordRow(
              label: 'Fastest average',
              value: '${fmt.speed(ride.averageSpeedMps)}',
              detail: 'rides of 5 km or more',
              ride: ride,
              history: r.history[RecordKey.speed] ?? const [],
              format: (v) => '${fmt.speed(v)}',
            ),
          if (r.bestMonth case final m?)
            _RecordRow(
              label: 'Biggest month',
              value: '${fmt.distance(m.distanceM)}',
              detail: DateFormat.yMMMM().format(m.start),
              history: r.history[RecordKey.month] ?? const [],
              format: (v) => '${fmt.distance(v)}',
              dateFormat: DateFormat.yMMMM(),
            ),
          if (r.bestYear case final y?)
            _RecordRow(
              label: 'Biggest year',
              value: '${fmt.distance(y.distanceM)}',
              detail: DateFormat.y().format(y.start),
              history: r.history[RecordKey.year] ?? const [],
              format: (v) => '${fmt.distance(v)}',
              dateFormat: DateFormat.y(),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: GotiSpace.lg),
            child: Divider(height: GotiSpace.xl),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: GotiSpace.lg),
            child: StatRow(
              children: [
                StatTile(
                  label: 'All-time rides',
                  measure: Measure('${r.allTime.rides}', ''),
                ),
                StatTile(
                  label: 'Distance',
                  measure: fmt.distance(r.allTime.distanceM),
                ),
                StatTile(
                  label: 'Moving time',
                  measure: Measure(
                    UnitFormatter.compactDuration(r.allTime.movingTime),
                    '',
                  ),
                ),
                StatTile(
                  label: 'Climb',
                  measure: fmt.elevation(r.allTime.elevationGainM),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({
    required this.label,
    required this.value,
    this.detail,
    this.ride,
    this.history = const [],
    this.format,
    this.lowerIsBetter = false,
    this.dateFormat,
    this.displayed,
  });

  final String label;
  final String value;
  final String? detail;
  final RideFacts? ride;

  /// How the record improved, oldest first (last = this record).
  final List<RecordStep> history;
  final String Function(double)? format;
  final bool lowerIsBetter;
  final DateFormat? dateFormat;

  /// The value as [format] shows it (e.g. whole seconds), so the improvement
  /// between two shown values adds up.
  final double Function(double)? displayed;

  String _when(RecordStep s) =>
      (dateFormat ?? DateFormat.yMMMd()).format(s.start.toLocal());

  @override
  Widget build(BuildContext context) {
    final r = ride;
    final sub = [
      ?detail,
      if (r != null)
        '${r.title} · ${DateFormat.yMMMd().format(r.start.toLocal())}',
    ].join(' · ');
    final fmt = format;
    final previous = history.length >= 2 ? history[history.length - 2] : null;
    final prevText = previous == null || fmt == null
        ? null
        : 'Previous: ${fmt(previous.value)} · ${_when(previous)}';
    final row = Semantics(
      button: r != null,
      label: '$label: $value. $sub${prevText == null ? '' : '. $prevText'}',
      excludeSemantics: true,
      child: InkWell(
        onTap: r == null ? null : () => context.push(Routes.activity(r.id)),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: GotiSpace.lg,
            vertical: GotiSpace.sm + 2,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: GotiText.body),
                    if (sub.isNotEmpty)
                      Text(
                        sub,
                        style: GotiText.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (prevText != null)
                      Text(
                        prevText,
                        style: GotiText.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: GotiSpace.md),
              Text(value, style: GotiText.metric.copyWith(fontSize: 18)),
              if (r != null) ...[
                const SizedBox(width: GotiSpace.xs),
                const Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: GotiColors.textSecondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (history.length < 2 || fmt == null) return row;
    return Row(
      children: [
        Expanded(child: row),
        IconButton(
          tooltip: 'How this record improved',
          icon: const Icon(Icons.timeline, color: GotiColors.textSecondary),
          onPressed: () => _showRecordHistory(
            context,
            title: label,
            steps: history,
            format: fmt,
            lowerIsBetter: lowerIsBetter,
            when: _when,
            displayed: displayed ?? (v) => v,
          ),
        ),
      ],
    );
  }
}

IconData _achievementIcon(AchievementKind k) => switch (k) {
  AchievementKind.firstRide => Icons.flag_outlined,
  AchievementKind.singleRide => Icons.route_outlined,
  AchievementKind.total => Icons.public,
  AchievementKind.climb => Icons.terrain_outlined,
  AchievementKind.count => Icons.repeat,
  AchievementKind.streak => Icons.local_fire_department_outlined,
};

class _Achievements extends StatelessWidget {
  const _Achievements({required this.earned, required this.fmt});

  final List<EarnedAchievement> earned;
  final UnitFormatter fmt;

  @override
  Widget build(BuildContext context) {
    final byKey = {for (final e in earned) e.def.key: e};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Achievements',
          trailing: Text(
            '${earned.length} of ${achievementCatalog.length}',
            style: GotiText.label,
          ),
        ),
        const SizedBox(height: GotiSpace.xs),
        const Text(
          'Earned from rides recorded with GOTI. Imported files don’t count.',
          style: GotiText.label,
        ),
        const SizedBox(height: GotiSpace.md),
        LayoutBuilder(
          builder: (context, c) {
            final perRow = c.maxWidth >= 640 ? 3 : 2;
            final w = (c.maxWidth - GotiSpace.md * (perRow - 1)) / perRow;
            return Wrap(
              spacing: GotiSpace.md,
              runSpacing: GotiSpace.md,
              children: [
                for (final def in achievementCatalog)
                  SizedBox(
                    width: w,
                    child: _AchievementTile(def: def, earned: byKey[def.key]),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _AchievementTile extends StatelessWidget {
  const _AchievementTile({required this.def, required this.earned});

  final AchievementDef def;
  final EarnedAchievement? earned;

  @override
  Widget build(BuildContext context) {
    final e = earned;
    final on = e != null;
    return Semantics(
      button: on,
      label: on
          ? '${def.title}, earned ${DateFormat.yMMMd().format(e.achievedAt.toLocal())}. ${def.description}'
          : '${def.title}, not earned yet. ${def.description}',
      excludeSemantics: true,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: on ? () => context.push(Routes.activity(e.ride.id)) : null,
          child: Padding(
            padding: const EdgeInsets.all(GotiSpace.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on ? GotiColors.accentMuted : GotiColors.bgRaised,
                  ),
                  child: Icon(
                    _achievementIcon(def.kind),
                    size: 18,
                    color: on ? GotiColors.accent : GotiColors.divider,
                  ),
                ),
                const SizedBox(width: GotiSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        def.title,
                        style: GotiText.body.copyWith(
                          fontWeight: FontWeight.w600,
                          color: on
                              ? GotiColors.textPrimary
                              : GotiColors.textSecondary,
                        ),
                      ),
                      Text(
                        on
                            ? DateFormat.yMMMd().format(e.achievedAt.toLocal())
                            : def.description,
                        style: GotiText.label.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Every time the record was beaten, newest first, with the improvement.
Future<void> _showRecordHistory(
  BuildContext context, {
  required String title,
  required List<RecordStep> steps,
  required String Function(double) format,
  required bool lowerIsBetter,
  required String Function(RecordStep) when,
  required double Function(double) displayed,
}) {
  final newest = steps.reversed.toList();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(GotiSpace.lg),
          children: [
            Text(title, style: GotiText.title),
            Text(
              'Set ${steps.length} times. Newest first.',
              style: GotiText.label,
            ),
            const SizedBox(height: GotiSpace.md),
            for (final (i, s) in newest.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  i == 0 ? Icons.emoji_events : Icons.emoji_events_outlined,
                  color: i == 0 ? GotiColors.accent : GotiColors.textSecondary,
                ),
                title: Text(format(s.value)),
                subtitle: Text(
                  [when(s), if (s.ride != null) s.ride!.title].join(' · '),
                ),
                trailing: i + 1 < newest.length
                    ? Text(
                        _improvement(
                          displayed(s.value),
                          displayed(newest[i + 1].value),
                          format,
                          lowerIsBetter,
                        ),
                        style: GotiText.label.copyWith(
                          color: GotiColors.success,
                        ),
                      )
                    : const Text('First', style: GotiText.label),
              ),
          ],
        ),
      ),
    ),
  );
}

String _improvement(
  double now,
  double before,
  String Function(double) format,
  bool lowerIsBetter,
) => lowerIsBetter ? '−${format(before - now)}' : '+${format(now - before)}';
