import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../analytics/application/analytics_providers.dart';
import '../../../analytics/domain/best_efforts.dart';
import '../../../analytics/domain/profile_series.dart';
import '../../../core/design/chart_axis.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/units/units.dart';
import '../../../gps/application/recorder_controller.dart';
import '../../progress/presentation/progress_widgets.dart';
import '../../settings/application/settings_providers.dart';
import 'activity_summary_screen.dart' show activityProvider;

/// Elevation and speed along the ride, from its accepted points.
final activityProfileProvider =
    FutureProvider.family<List<ProfilePoint>, String>((ref, id) async {
      ref.watch(activityProvider(id).select((a) => a.value?.pointsState));
      final rows = await ref
          .watch(recordingRepositoryProvider)
          .processedPoints(id);
      return buildProfile([
        for (final r in rows)
          if (r.status == 'accepted')
            ProfileSample(
              timestampMs: r.timestampMs,
              distanceM: r.distanceM,
              altitudeM: r.altitude,
              speedMps: r.speedMps,
            ),
      ]);
    });

class ActivityCharts extends ConsumerWidget {
  const ActivityCharts({required this.activityId, super.key});

  final String activityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(activityProfileProvider(activityId)).value;
    final fmt = ref.watch(unitFormatterProvider);
    if (profile == null || profile.length < 3) return const SizedBox.shrink();
    if (profile.last.distanceM - profile.first.distanceM < 100) {
      return const SizedBox.shrink();
    }
    final hasElevation = profile.where((p) => p.elevationM != null).length >= 3;
    final hasSpeed = profile.where((p) => p.speedMps != null).length >= 3;
    if (!hasElevation && !hasSpeed) return const SizedBox.shrink();

    return GotiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasElevation) ...[
            SectionHeader('Elevation (${fmt.elevationLabel})'),
            const SizedBox(height: GotiSpace.md),
            SizedBox(
              height: 140,
              child: _ProfileChart(
                points: profile,
                value: (p) => p.elevationM == null
                    ? null
                    : fmt.elevationToUser(p.elevationM!),
                fmt: fmt,
                filled: true,
                format: (v) => '${fmt.elevation(fmt.elevationFromUser(v))}',
                label: 'Elevation',
              ),
            ),
          ],
          if (hasElevation && hasSpeed) const SizedBox(height: GotiSpace.xl),
          if (hasSpeed) ...[
            SectionHeader(
              'Speed (${fmt.unit == DistanceUnit.metric ? 'km/h' : 'mph'})',
            ),
            const SizedBox(height: GotiSpace.md),
            SizedBox(
              height: 140,
              child: _ProfileChart(
                points: profile,
                value: (p) => p.speedMps == null
                    ? null
                    : fmt.distanceToUser(p.speedMps! * 3600),
                fmt: fmt,
                filled: false,
                format: (v) => '${fmt.speed(fmt.distanceFromUser(v) / 3600)}',
                label: 'Speed',
              ),
            ),
          ],
          const SizedBox(height: GotiSpace.sm),
          Text(
            'Distance (${fmt.unit.distanceLabel}). Elevation is smoothed GPS '
            'altitude.',
            style: GotiText.label.copyWith(fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _ProfileChart extends StatelessWidget {
  const _ProfileChart({
    required this.points,
    required this.value,
    required this.fmt,
    required this.filled,
    required this.format,
    required this.label,
  });

  final List<ProfilePoint> points;
  final double? Function(ProfilePoint) value;
  final UnitFormatter fmt;
  final bool filled;
  final String Function(double) format;
  final String label;

  @override
  Widget build(BuildContext context) {
    final spots = <FlSpot>[];
    for (final p in points) {
      final v = value(p);
      final x = fmt.distanceToUser(p.distanceM);
      spots.add(v == null ? FlSpot.nullSpot : FlSpot(x, v));
    }
    final ys = [
      for (final s in spots)
        if (!s.isNull()) s.y,
    ];
    final lowest = ys.reduce(math.min);
    final highest = ys.reduce(math.max);
    final axis = niceRange(
      filled ? lowest : 0,
      highest <= lowest ? lowest + 1 : highest,
      ticks: 3,
    );
    final minY = axis.min;
    final maxY = axis.max;
    final maxX = spots.last.x;

    return Semantics(
      label:
          '$label chart. Range ${format(ys.reduce(math.min))} to '
          '${format(ys.reduce(math.max))}.',
      excludeSemantics: true,
      child: LineChart(
        LineChartData(
          minX: spots.first.x,
          maxX: maxX,
          minY: minY,
          maxY: maxY,
          borderData: FlBorderData(show: false),
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: axis.step,
            getDrawingHorizontalLine: (_) =>
                const FlLine(color: GotiColors.divider, strokeWidth: 1),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                interval: (maxY - minY) / 3,
                getTitlesWidget: (v, meta) => v <= minY || v >= maxY
                    ? const SizedBox.shrink()
                    : SideTitleWidget(
                        meta: meta,
                        child: Text(
                          fmt.compactNumber(v),
                          style: GotiText.label.copyWith(fontSize: 11),
                        ),
                      ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: niceStep(maxX, ticks: 5),
                getTitlesWidget: (v, meta) => v == meta.max && v != meta.min
                    ? const SizedBox.shrink()
                    : SideTitleWidget(
                        meta: meta,
                        child: Text(
                          fmt.compactNumber(v),
                          style: GotiText.label.copyWith(fontSize: 11),
                        ),
                      ),
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => GotiColors.bgRaised,
              tooltipBorder: const BorderSide(color: GotiColors.divider),
              fitInsideHorizontally: true,
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem(
                    '${format(s.y)}\n',
                    GotiText.body.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: tabularFigures,
                    ),
                    children: [
                      TextSpan(
                        text:
                            '${fmt.compactNumber(s.x)} ${fmt.unit.distanceLabel}',
                        style: GotiText.label.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              color: GotiColors.accent,
              barWidth: 2,
              isCurved: false,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: filled,
                color: GotiColors.accent.withValues(alpha: 0.18),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// This ride's best efforts; marks the ones that are all-time records.
class ActivityEfforts extends ConsumerWidget {
  const ActivityEfforts({required this.activityId, super.key});

  final String activityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final efforts = ref.watch(activityBestEffortsProvider(activityId)).value;
    final records = ref.watch(recordsProvider).value;
    final fmt = ref.watch(unitFormatterProvider);
    if (efforts == null || efforts.isEmpty) return const SizedBox.shrink();
    final prIds = {
      for (final r in records?.efforts ?? const [])
        if (r.ride.id == activityId) r.effort.distanceM,
    };
    return GotiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader('Best efforts'),
          const SizedBox(height: GotiSpace.sm),
          for (final e in efforts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: GotiSpace.xs),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(effortLabel(e.distanceM), style: GotiText.body),
                  ),
                  Expanded(
                    child: Text(
                      effortTime(e.elapsedMs),
                      style: GotiText.body.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                  if (prIds.contains(e.distanceM))
                    Padding(
                      padding: const EdgeInsets.only(right: GotiSpace.sm),
                      child: Tooltip(
                        message: 'Your all-time best',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.emoji_events,
                              size: 16,
                              color: GotiColors.accent,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              'PR',
                              style: GotiText.label.copyWith(
                                color: GotiColors.accent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Text(
                    '${fmt.speed(e.speedMps)}',
                    style: GotiText.label.copyWith(
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
