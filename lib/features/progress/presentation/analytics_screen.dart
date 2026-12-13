import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../analytics/application/analytics_providers.dart';
import '../../../analytics/domain/periods.dart';
import '../../../analytics/domain/ride_facts.dart';
import '../../../core/design/chart_axis.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/units/units.dart';
import '../../settings/application/settings_providers.dart';
import 'progress_widgets.dart';

class _MetricNotifier extends Notifier<Metric> {
  @override
  Metric build() => Metric.distance;

  void select(Metric m) => state = m;
}

final _chartMetricProvider = NotifierProvider<_MetricNotifier, Metric>(
  _MetricNotifier.new,
);

/// Totals for a period, the change from the previous period and a chart.
/// Everything is computed from local activities.
class AnalyticsScreen extends ConsumerWidget {
  const AnalyticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(analyticsPeriodProvider);
    final summary = ref.watch(periodSummaryProvider);
    final hasRides = ref.watch(rideFactsProvider).value?.isNotEmpty ?? false;
    final wide = MediaQuery.sizeOf(context).width >= GotiBreakpoints.sidebar;
    final gutter = wide ? GotiSpace.gutterDesktop : GotiSpace.gutterMobile;

    return Scaffold(
      appBar: AppBar(title: const Text('Analytics')),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final p in AnalyticsPeriod.values)
                        Padding(
                          padding: const EdgeInsets.only(right: GotiSpace.sm),
                          child: ChoiceChip(
                            label: Text(p.chip),
                            tooltip: p.title,
                            selected: p == period,
                            onSelected: (_) => ref
                                .read(analyticsPeriodProvider.notifier)
                                .select(p),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: GotiSpace.lg),
                switch (summary) {
                  AsyncData() when !hasRides => const GotiCard(
                    child: EmptyState(
                      icon: Icons.insights_outlined,
                      title: 'No rides to analyse yet',
                      message:
                          'Record or import a ride and your totals, trends and '
                          'comparisons with earlier periods will appear here.',
                    ),
                  ),
                  AsyncData(:final value) => _Body(
                    summary: value,
                    period: period,
                  ),
                  AsyncError() => const Text(
                    "Analytics couldn't be loaded.",
                    style: GotiText.bodySecondary,
                  ),
                  _ => const Padding(
                    padding: EdgeInsets.all(GotiSpace.xl),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                },
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.summary, required this.period});

  final PeriodSummary summary;
  final AnalyticsPeriod period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fmt = ref.watch(unitFormatterProvider);
    final metric = ref.watch(_chartMetricProvider);
    final c = summary.current;
    final p = summary.previous;
    final range = summary.window.current;
    final lastDay = DateTime(
      range.end.year,
      range.end.month,
      range.end.day - 1,
    );
    final rangeText =
        '${DateFormat.yMMMd().format(range.start)} – ${DateFormat.yMMMd().format(lastDay)}';

    // Per-figure changes only make sense when there was riding before.
    final compare = p != null && p.rides > 0;
    Widget tile(String label, Measure m, double cur, double? prev) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        StatTile(label: label, measure: m),
        if (compare) DeltaLabel(change: relativeChange(cur, prev ?? 0)),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GotiCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(period.title),
              const SizedBox(height: GotiSpace.xs),
              Text(rangeText, style: GotiText.label),
              const SizedBox(height: GotiSpace.lg),
              StatRow(
                children: [
                  tile(
                    'Distance',
                    fmt.distance(c.distanceM),
                    c.distanceM,
                    p?.distanceM,
                  ),
                  tile(
                    'Moving time',
                    Measure(UnitFormatter.compactDuration(c.movingTime), ''),
                    c.movingMs.toDouble(),
                    p?.movingMs.toDouble(),
                  ),
                  tile(
                    'Climb',
                    fmt.elevation(c.elevationGainM),
                    c.elevationGainM,
                    p?.elevationGainM,
                  ),
                  tile(
                    'Rides',
                    Measure('${c.rides}', ''),
                    c.rides.toDouble(),
                    p?.rides.toDouble(),
                  ),
                  tile(
                    'Avg speed',
                    fmt.speed(c.averageSpeedMps),
                    c.averageSpeedMps,
                    p?.averageSpeedMps,
                  ),
                  tile(
                    'Longest ride',
                    fmt.distance(c.longestRideM),
                    c.longestRideM,
                    p?.longestRideM,
                  ),
                ],
              ),
              if (p != null) ...[
                const SizedBox(height: GotiSpace.md),
                Text(
                  compare
                      ? 'Changes compare with the ${period.previousLabel}.'
                      : 'No rides in the ${period.previousLabel} to compare '
                            'with.',
                  style: GotiText.label.copyWith(fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: GotiSpace.lg),
        GotiCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: GotiSpace.sm,
                runSpacing: GotiSpace.sm,
                children: [
                  for (final m in Metric.values)
                    ChoiceChip(
                      label: Text(m.label),
                      selected: m == metric,
                      onSelected: (_) =>
                          ref.read(_chartMetricProvider.notifier).select(m),
                    ),
                ],
              ),
              const SizedBox(height: GotiSpace.lg),
              SizedBox(
                height: 220,
                child: PeriodBarChart(
                  summary: summary,
                  metric: metric,
                  fmt: fmt,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One bar per bucket of the period.
class PeriodBarChart extends StatelessWidget {
  const PeriodBarChart({
    required this.summary,
    required this.metric,
    required this.fmt,
    super.key,
  });

  final PeriodSummary summary;
  final Metric metric;
  final UnitFormatter fmt;

  double _display(Totals t) => switch (metric) {
    Metric.distance => fmt.distanceToUser(t.distanceM),
    Metric.time => t.movingMs / 3600000,
    Metric.elevation => fmt.elevationToUser(t.elevationGainM),
    Metric.rides => t.rides.toDouble(),
  };

  String _unit() => switch (metric) {
    Metric.distance => fmt.unit.distanceLabel,
    Metric.time => 'h',
    Metric.elevation => fmt.elevationLabel,
    Metric.rides => '',
  };

  String _tooltipValue(Totals t) => switch (metric) {
    Metric.distance => fmt.distance(t.distanceM).toString(),
    Metric.time => UnitFormatter.compactDuration(t.movingTime),
    Metric.elevation => fmt.elevation(t.elevationGainM).toString(),
    Metric.rides => '${t.rides} ${t.rides == 1 ? 'ride' : 'rides'}',
  };

  String _bucketLabel(DateTime d, {bool long = false}) {
    switch (summary.window.bucket) {
      case BucketSize.day:
        return long ? DateFormat.MMMEd().format(d) : DateFormat.d().format(d);
      case BucketSize.week:
        return long
            ? 'Week of ${DateFormat.MMMd().format(d)}'
            : DateFormat.MMMd().format(d);
      case BucketSize.month:
        return long ? DateFormat.yMMMM().format(d) : DateFormat.MMM().format(d);
      case BucketSize.year:
        return DateFormat.y().format(d);
    }
  }

  @override
  Widget build(BuildContext context) {
    final buckets = summary.buckets;
    final values = [for (final b in buckets) _display(b.totals)];
    final maxV = values.fold<double>(0, math.max);
    final axis = niceRange(0, maxV <= 0 ? 1 : maxV);
    final top = axis.max;
    final n = buckets.length;
    // Label every k-th bar so labels never collide.
    final every = n <= 8 ? 1 : (n / 7).ceil();
    final barWidth = n <= 7 ? 22.0 : (n <= 14 ? 12.0 : (n <= 31 ? 7.0 : 5.0));

    final unit = _unit();
    final per = switch (summary.window.bucket) {
      BucketSize.day => 'day',
      BucketSize.week => 'week',
      BucketSize.month => 'month',
      BucketSize.year => 'year',
    };
    final chart = Semantics(
      label:
          '${metric.label} per ${summary.window.bucket.name}: '
          '${[for (var i = 0; i < n; i++)
            if (values[i] > 0) '${_bucketLabel(buckets[i].start, long: true)} ${_tooltipValue(buckets[i].totals)}'].join(', ')}',
      excludeSemantics: true,
      child: BarChart(
        BarChartData(
          maxY: top,
          alignment: BarChartAlignment.spaceAround,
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
                interval: axis.step,
                getTitlesWidget: (v, meta) => v == 0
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
                reservedSize: 26,
                getTitlesWidget: (v, meta) {
                  final i = v.toInt();
                  if (i < 0 || i >= n || (n - 1 - i) % every != 0) {
                    return const SizedBox.shrink();
                  }
                  return SideTitleWidget(
                    meta: meta,
                    child: Text(
                      _bucketLabel(buckets[i].start),
                      style: GotiText.label.copyWith(fontSize: 11),
                    ),
                  );
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => GotiColors.bgRaised,
              tooltipBorder: const BorderSide(color: GotiColors.divider),
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItem: (group, _, _, _) => BarTooltipItem(
                '${_bucketLabel(buckets[group.x].start, long: true)}\n',
                GotiText.label.copyWith(fontSize: 12),
                children: [
                  TextSpan(
                    text: _tooltipValue(buckets[group.x].totals),
                    style: GotiText.body.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ],
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < n; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: values[i],
                    width: barWidth,
                    color: GotiColors.accent,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(math.min(4, barWidth / 2)),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          unit.isEmpty ? '${metric.label} per $per' : '$unit per $per',
          style: GotiText.label.copyWith(fontSize: 12),
        ),
        const SizedBox(height: GotiSpace.sm),
        Expanded(child: chart),
      ],
    );
  }
}
