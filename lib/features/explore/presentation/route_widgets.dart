import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/design/chart_axis.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/units/units.dart';
import '../../../routing/domain/route_math.dart';
import '../../../routing/domain/route_models.dart';

String routePath(String id) => '/route/$id';

Color difficultyColor(RouteDifficulty d) => switch (d) {
  RouteDifficulty.easy => GotiColors.success,
  RouteDifficulty.moderate => GotiColors.warning,
  RouteDifficulty.hard => GotiColors.accent,
  RouteDifficulty.expert => GotiColors.danger,
};

class DifficultyChip extends StatelessWidget {
  const DifficultyChip({required this.difficulty, super.key});

  final RouteDifficulty? difficulty;

  @override
  Widget build(BuildContext context) {
    final d = difficulty;
    final color = d == null ? GotiColors.textSecondary : difficultyColor(d);
    return Tooltip(
      message: d == null
          ? 'Needs climbing data to rate'
          : 'Estimated from distance and climbing',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(GotiRadius.pill),
          border: Border.all(color: color),
        ),
        child: Text(
          d?.label ?? 'Unrated',
          style: GotiText.label.copyWith(color: color, fontSize: 12),
        ),
      ),
    );
  }
}

/// Distance, climb and difficulty of a route.
class RouteStats extends StatelessWidget {
  const RouteStats({
    required this.distanceM,
    required this.ascentM,
    required this.fmt,
    this.descentM,
    this.durationS,
    super.key,
  });

  final double distanceM;
  final double? ascentM;
  final double? descentM;
  final double? durationS;
  final UnitFormatter fmt;

  @override
  Widget build(BuildContext context) {
    return StatRow(
      children: [
        StatTile(label: 'Distance', measure: fmt.distance(distanceM)),
        StatTile(
          label: 'Climb',
          measure: ascentM == null
              ? const Measure('—', '')
              : fmt.elevation(ascentM!),
        ),
        if (descentM != null)
          StatTile(label: 'Descent', measure: fmt.elevation(descentM!)),
        if (durationS != null)
          StatTile(
            label: 'Est. time',
            measure: Measure(
              UnitFormatter.compactDuration(
                Duration(seconds: durationS!.round()),
              ),
              '',
            ),
          ),
      ],
    );
  }
}

/// Elevation along a route (fl_chart), with a text alternative.
class ElevationChart extends StatelessWidget {
  const ElevationChart({
    required this.samples,
    required this.fmt,
    this.height = 120,
    super.key,
  });

  final List<ElevationSample> samples;
  final UnitFormatter fmt;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (samples.length < 2) return const SizedBox.shrink();
    final spots = [
      for (final s in samples)
        FlSpot(
          fmt.distanceToUser(s.distanceM),
          fmt.elevationToUser(s.elevationM),
        ),
    ];
    final lo = spots.map((s) => s.y).reduce(math.min);
    final hi = spots.map((s) => s.y).reduce(math.max);
    final axis = niceRange(lo, hi <= lo ? lo + 1 : hi, ticks: 3);
    final maxX = spots.last.x;
    return Semantics(
      label:
          'Elevation profile from '
          '${fmt.elevation(samples.map((s) => s.elevationM).reduce(math.min))} '
          'to ${fmt.elevation(samples.map((s) => s.elevationM).reduce(math.max))}',
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: maxX <= 0 ? 1 : maxX,
            minY: axis.min,
            maxY: axis.max,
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
                  getTitlesWidget: (v, meta) => v <= axis.min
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
                  reservedSize: 22,
                  interval: niceStep(maxX <= 0 ? 1 : maxX, ticks: 4),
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
            lineTouchData: const LineTouchData(enabled: false),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                color: GotiColors.accent,
                barWidth: 2,
                dotData: const FlDotData(show: false),
                belowBarData: BarAreaData(
                  show: true,
                  color: GotiColors.accent.withValues(alpha: 0.18),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String routeSourceLabel(LocalRoute r) => switch (r.source) {
  'imported' => 'Imported GPX',
  'from_activity' => 'From a ride',
  _ => r.routedBy == straightLineProvider ? 'Straight lines' : 'Planned',
};

/// One saved route in a list.
class RouteCard extends StatelessWidget {
  const RouteCard({required this.route, required this.fmt, super.key});

  final LocalRoute route;
  final UnitFormatter fmt;

  @override
  Widget build(BuildContext context) {
    final r = route;
    final climb = r.elevationGainM == null
        ? 'climb unknown'
        : '${fmt.elevation(r.elevationGainM!)} climb';
    return Semantics(
      button: true,
      label: '${r.name}, ${fmt.distance(r.distanceM)}, $climb',
      excludeSemantics: true,
      child: GotiCard(
        onTap: () => context.push(routePath(r.id)),
        child: Row(
          children: [
            const Icon(Icons.route_outlined, color: GotiColors.accent),
            const SizedBox(width: GotiSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.name,
                    style: GotiText.body.copyWith(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${fmt.distance(r.distanceM)} · $climb · '
                    '${routeSourceLabel(r)} · '
                    '${DateFormat.yMMMd().format(r.createdAt.toLocal())}',
                    style: GotiText.label.copyWith(
                      fontFeatures: tabularFigures,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: GotiSpace.sm),
            DifficultyChip(difficulty: RouteDifficulty.fromDb(r.difficulty)),
          ],
        ),
      ),
    );
  }
}
