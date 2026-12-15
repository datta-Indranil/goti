import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../routing/application/route_planner.dart';
import '../../../routing/domain/route_math.dart';
import '../../../routing/domain/route_models.dart';
import '../../settings/application/settings_providers.dart';
import '../application/explore_providers.dart';
import 'explore_screen.dart';
import 'goti_map.dart';
import 'route_widgets.dart';

/// Tap-to-plan. Every gap is routed by the configured engine; straight lines
/// appear only when the user chooses them, and are dashed and labelled.
class RoutePlannerScreen extends ConsumerWidget {
  const RoutePlannerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(routePlannerProvider);
    final planner = ref.read(routePlannerProvider.notifier);
    final location = ref.watch(myLocationProvider);
    final wide = MediaQuery.sizeOf(context).width >= GotiBreakpoints.sidebar;

    final w = plan.waypoints;
    final map = ref.watch(mapBuilderProvider)(
      MapSpec(
        lines: [
          for (final l in plan.legs)
            if (l.result != null && !l.straight) l.result!.points,
        ],
        dashedLines: [
          for (final l in plan.legs)
            if (l.result != null && l.straight) l.result!.points,
        ],
        markers: [
          for (var i = 0; i < w.length; i++)
            MapMarker(
              w[i],
              i == 0
                  ? MarkerKind.start
                  : (i == w.length - 1 ? MarkerKind.end : MarkerKind.via),
            ),
        ],
        myLocation: location.locations,
        onTap: (p) {
          if (!planner.addWaypoint(p)) {
            showGotiSnackBar(
              context,
              'A route can have up to ${RoutePlanner.maxWaypoints} points.',
            );
          }
        },
        semanticLabel:
            'Planning map. Tap to add a point. ${w.length} points so far.',
      ),
    );
    final mapWithButton = Stack(
      children: [
        Positioned.fill(child: map),
        const Positioned(
          right: GotiSpace.lg,
          bottom: GotiSpace.lg,
          child: MyLocationButton(),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Plan a route'),
        actions: [
          IconButton(
            tooltip: 'Undo last point',
            icon: const Icon(Icons.undo),
            onPressed: plan.isEmpty ? null : planner.undo,
          ),
          IconButton(
            tooltip: 'Start over',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: plan.isEmpty ? null : planner.clear,
          ),
        ],
      ),
      body: wide
          ? Row(
              children: [
                const SizedBox(width: 400, child: _PlannerPanel()),
                const VerticalDivider(width: 1),
                Expanded(child: mapWithButton),
              ],
            )
          : Column(
              children: [
                Expanded(child: mapWithButton),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.45,
                  ),
                  child: const Material(
                    color: GotiColors.bgRaised,
                    child: _PlannerPanel(),
                  ),
                ),
              ],
            ),
    );
  }
}

class _PlannerPanel extends ConsumerWidget {
  const _PlannerPanel();

  Future<void> _save(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save route'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 120,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null) return;
    final id = await ref.read(routePlannerProvider.notifier).save(name);
    if (context.mounted) context.go(routePath(id));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(routePlannerProvider);
    final planner = ref.read(routePlannerProvider.notifier);
    final fmt = ref.watch(unitFormatterProvider);
    final route = plan.route;
    final error = plan.error;
    final w = plan.waypoints;

    return ListView(
      padding: const EdgeInsets.all(GotiSpace.lg),
      children: [
        if (w.length < 2)
          Text(
            w.isEmpty
                ? 'Tap the map to set your start. Each tap adds a point, and '
                      'GOTI finds a cycling route between them.'
                : 'Now tap where you want to go next.',
            style: GotiText.bodySecondary,
          ),
        if (!plan.hasEngine)
          const Padding(
            padding: EdgeInsets.only(top: GotiSpace.sm),
            child: InlineBanner(
              icon: Icons.info_outline,
              message:
                  'Road routing isn’t set up in this build, so points are '
                  'joined with straight lines.',
            ),
          ),
        if (error != null) ...[
          InlineBanner(icon: Icons.error_outline, message: error.message),
          Wrap(
            spacing: GotiSpace.sm,
            children: [
              if (error.failure != RoutingFailure.notConfigured &&
                  error.failure != RoutingFailure.signInRequired)
                TextButton(
                  onPressed: planner.retry,
                  child: const Text('Retry'),
                ),
              TextButton(
                onPressed: planner.useStraightForFailed,
                child: const Text('Use a straight line there'),
              ),
            ],
          ),
        ],
        if (plan.busy)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: GotiSpace.sm),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: GotiSpace.sm),
                Text('Finding a route…', style: GotiText.label),
              ],
            ),
          ),
        if (route != null) ...[
          Row(
            children: [
              Expanded(
                child: RouteStats(
                  distanceM: route.distanceM,
                  ascentM: route.ascentM,
                  durationS: plan.hasStraight ? null : route.durationS,
                  fmt: fmt,
                ),
              ),
              DifficultyChip(
                difficulty: route.ascentM == null
                    ? null
                    : difficultyOf(route.distanceM, route.ascentM!),
              ),
            ],
          ),
          const SizedBox(height: GotiSpace.xs),
          Text(
            plan.hasStraight
                ? (route.provider == straightLineProvider
                      ? 'Straight lines — not a routed path. Climb unknown.'
                      : 'Partly straight lines (dashed) — check those parts. '
                            'Climb unknown.')
                : 'Routed by ${route.provider} · © OpenStreetMap contributors',
            style: GotiText.label.copyWith(fontSize: 12),
          ),
          if (route.elevation.length >= 2) ...[
            const SizedBox(height: GotiSpace.md),
            ElevationChart(samples: route.elevation, fmt: fmt),
          ],
        ],
        const SizedBox(height: GotiSpace.lg),
        const SectionHeader('Bike'),
        const SizedBox(height: GotiSpace.sm),
        Wrap(
          spacing: GotiSpace.sm,
          runSpacing: GotiSpace.sm,
          children: [
            for (final p in RouteProfile.values)
              ChoiceChip(
                label: Text(p.label),
                selected: plan.options.profile == p,
                onSelected: plan.hasEngine
                    ? (_) =>
                          planner.setOptions(plan.options.copyWith(profile: p))
                    : null,
              ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Avoid hills'),
          value: plan.options.avoidHills,
          onChanged: plan.hasEngine
              ? (v) => planner.setOptions(plan.options.copyWith(avoidHills: v))
              : null,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Prefer quiet roads'),
          value: plan.options.preferQuietRoads,
          onChanged: plan.hasEngine
              ? (v) => planner.setOptions(
                  plan.options.copyWith(preferQuietRoads: v),
                )
              : null,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Straight lines for new points'),
          subtitle: const Text('For paths the map doesn’t know'),
          value: plan.straightLines,
          onChanged: plan.hasEngine ? planner.setStraightLines : null,
        ),
        const SizedBox(height: GotiSpace.sm),
        Wrap(
          spacing: GotiSpace.sm,
          runSpacing: GotiSpace.sm,
          children: [
            OutlinedButton.icon(
              onPressed: w.length >= 2 ? planner.reverse : null,
              icon: const Icon(Icons.swap_vert),
              label: const Text('Reverse'),
            ),
            OutlinedButton.icon(
              onPressed: w.length >= 2 ? planner.closeLoop : null,
              icon: const Icon(Icons.loop),
              label: const Text('Back to start'),
            ),
          ],
        ),
        const SizedBox(height: GotiSpace.lg),
        PrimaryButton(
          label: 'Save route',
          onPressed: plan.canSave && !plan.busy
              ? () => _save(context, ref)
              : null,
        ),
      ],
    );
  }
}
