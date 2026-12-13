import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/router/app_gate.dart';
import '../../../core/units/units.dart';

/// Labels for `public.activity_type`.
String activityTypeLabel(String type) => switch (type) {
  'ride' => 'Ride',
  'e_bike_ride' => 'E-bike ride',
  'run' => 'Run',
  'walk' => 'Walk',
  'hike' => 'Hike',
  _ => type,
};

IconData activityTypeIcon(String type) => switch (type) {
  'e_bike_ride' => Icons.electric_bike,
  'run' => Icons.directions_run,
  'walk' => Icons.directions_walk,
  'hike' => Icons.hiking,
  _ => Icons.directions_bike,
};

/// Effort time as a clock: "1:02", "18:40", "1:04:09".
String effortTime(int elapsedMs) =>
    UnitFormatter.clockDuration(Duration(milliseconds: elapsedMs));

/// One activity in a list: title, date and the three key figures.
class ActivityRow extends StatelessWidget {
  const ActivityRow({required this.activity, required this.fmt, super.key});

  final LocalActivity activity;
  final UnitFormatter fmt;

  @override
  Widget build(BuildContext context) {
    final a = activity;
    final when = DateFormat.MMMEd().add_jm().format(a.startTime.toLocal());
    final distance = fmt.distance(a.distanceM);
    final climb = fmt.elevation(a.elevationGainM);
    final time = UnitFormatter.compactDuration(
      Duration(milliseconds: a.movingMs),
    );
    return Semantics(
      button: true,
      label:
          '${a.title}, $when, $distance, $time, climb $climb'
          '${a.source == 'imported_gpx' ? ', imported' : ''}',
      excludeSemantics: true,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(Routes.activity(a.id)),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: GotiSpace.lg,
              vertical: GotiSpace.md,
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: GotiColors.accentMuted,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    activityTypeIcon(a.activityType),
                    size: 20,
                    color: GotiColors.accent,
                  ),
                ),
                const SizedBox(width: GotiSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              a.title,
                              style: GotiText.body.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (a.source == 'imported_gpx') ...[
                            const SizedBox(width: GotiSpace.sm),
                            const _Badge('GPX'),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(when, style: GotiText.label),
                    ],
                  ),
                ),
                const SizedBox(width: GotiSpace.md),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$distance',
                      style: GotiText.body.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$time · $climb',
                      style: GotiText.label.copyWith(
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(GotiRadius.sm),
        border: Border.all(color: GotiColors.divider),
      ),
      child: Text(text, style: GotiText.label.copyWith(fontSize: 11)),
    );
  }
}

/// "▲ 12 %" / "▼ 5 %" against the previous period, or "—" without one.
class DeltaLabel extends StatelessWidget {
  const DeltaLabel({required this.change, super.key});

  /// Relative change; null when there's nothing to compare with.
  final double? change;

  @override
  Widget build(BuildContext context) {
    final c = change;
    if (c == null) {
      return Text(
        'no earlier data',
        style: GotiText.label.copyWith(fontSize: 12),
      );
    }
    final pct = (c * 100).round();
    final up = pct > 0;
    final flat = pct == 0;
    final color = flat
        ? GotiColors.textSecondary
        : (up ? GotiColors.success : GotiColors.textSecondary);
    return Semantics(
      label: flat
          ? 'same as previous period'
          : '${pct.abs()} percent ${up ? 'more' : 'less'} than previous period',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!flat)
            Icon(
              up ? Icons.arrow_upward : Icons.arrow_downward,
              size: 13,
              color: color,
            ),
          Text(
            flat ? 'same' : '${pct.abs()}%',
            style: GotiText.label.copyWith(
              fontSize: 12,
              color: color,
              fontFeatures: tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

/// Thin progress bar in the accent colour (green when complete).
class GoalBar extends StatelessWidget {
  const GoalBar({required this.fraction, super.key});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    final done = fraction >= 1;
    return ClipRRect(
      borderRadius: BorderRadius.circular(GotiRadius.pill),
      child: LinearProgressIndicator(
        value: fraction.clamp(0, 1).toDouble(),
        minHeight: 8,
        backgroundColor: GotiColors.divider,
        color: done ? GotiColors.success : GotiColors.accent,
      ),
    );
  }
}
