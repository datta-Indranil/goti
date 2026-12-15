import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../routing/application/route_planner.dart';
import '../../../routing/domain/route_math.dart';
import '../../../sync/sync_providers.dart';
import '../../data/presentation/data_screen.dart' show shareOriginOf;
import '../../settings/application/settings_providers.dart';
import '../application/explore_providers.dart';
import 'explore_screen.dart';
import 'goti_map.dart';
import 'offline_map_section.dart';
import 'route_widgets.dart';

class RouteDetailScreen extends ConsumerWidget {
  const RouteDetailScreen({required this.routeId, super.key});

  final String routeId;

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    String current,
  ) async {
    final c = TextEditingController(text: current);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename route'),
        content: TextField(
          controller: c,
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
            onPressed: () => Navigator.pop(context, c.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    c.dispose();
    if (name == null || name.trim().isEmpty) return;
    await ref.read(routesRepositoryProvider).updateDetails(routeId, name: name);
    ref.read(activitySyncServiceProvider).syncPending().ignore();
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this route?'),
        content: const Text(
          'It is removed from this device and, if it is in your account, '
          'from your other devices.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: GotiColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(routesRepositoryProvider).delete(routeId);
    ref.read(activitySyncServiceProvider).syncPending().ignore();
    if (context.mounted) context.pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final route = ref.watch(savedRouteProvider(routeId));
    final points = ref.watch(routePointsProvider(routeId)).value ?? const [];
    final elevation =
        ref.watch(routeElevationProvider(routeId)).value ?? const [];
    final fmt = ref.watch(unitFormatterProvider);
    final wide = MediaQuery.sizeOf(context).width >= GotiBreakpoints.sidebar;
    final r = route.value;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Route'),
        actions: r == null
            ? null
            : [
                Builder(
                  builder: (b) => IconButton(
                    tooltip: 'Export GPX',
                    icon: const Icon(Icons.ios_share),
                    onPressed: () =>
                        exportRouteGpx(context, ref, routeId, shareOriginOf(b)),
                  ),
                ),
                IconButton(
                  tooltip: 'Rename',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _rename(context, ref, r.name),
                ),
                IconButton(
                  tooltip: 'Delete route',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _delete(context, ref),
                ),
              ],
      ),
      body: switch (route) {
        AsyncData(value: null) => const Center(
          child: Text(
            'This route no longer exists.',
            style: GotiText.bodySecondary,
          ),
        ),
        AsyncData(value: final r?) => ListView(
          padding: EdgeInsets.all(
            wide ? GotiSpace.gutterDesktop : GotiSpace.gutterMobile,
          ),
          children: [
            ReadableWidth(
              maxWidth: 820,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(r.name, style: GotiText.headline),
                  const SizedBox(height: GotiSpace.xs),
                  Text(
                    '${routeSourceLabel(r)} · '
                    '${DateFormat.yMMMd().format(r.createdAt.toLocal())}'
                    '${r.routedBy == null || r.source != 'planned' ? '' : ' · routed by ${r.routedBy}'}',
                    style: GotiText.label,
                  ),
                  const SizedBox(height: GotiSpace.lg),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(GotiRadius.lg),
                    child: SizedBox(
                      height: wide ? 380 : 260,
                      child: ref.watch(mapBuilderProvider)(
                        MapSpec(
                          lines: [
                            if (r.routedBy != straightLineProvider) points,
                          ],
                          dashedLines: [
                            if (r.routedBy == straightLineProvider) points,
                          ],
                          markers: [
                            if (points.isNotEmpty)
                              MapMarker(points.first, MarkerKind.start),
                            if (points.length > 1)
                              MapMarker(points.last, MarkerKind.end),
                          ],
                          fitTo: points,
                          semanticLabel: 'Map of the route ${r.name}',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: GotiSpace.lg),
                  GotiCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: RouteStats(
                                distanceM: r.distanceM,
                                ascentM: r.elevationGainM,
                                descentM: r.elevationLossM,
                                fmt: fmt,
                              ),
                            ),
                            DifficultyChip(
                              difficulty: RouteDifficulty.fromDb(r.difficulty),
                            ),
                          ],
                        ),
                        if (elevation.length >= 2) ...[
                          const SizedBox(height: GotiSpace.lg),
                          SectionHeader('Elevation (${fmt.elevationLabel})'),
                          const SizedBox(height: GotiSpace.sm),
                          ElevationChart(
                            samples: elevation,
                            fmt: fmt,
                            height: 140,
                          ),
                        ] else ...[
                          const SizedBox(height: GotiSpace.md),
                          const Text(
                            'No elevation data for this route.',
                            style: GotiText.label,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: GotiSpace.lg),
                  OfflineMapSection(routeId: r.id, points: points),
                  if (r.description != null && r.description!.isNotEmpty) ...[
                    const SizedBox(height: GotiSpace.lg),
                    Text(r.description!, style: GotiText.body),
                  ],
                ],
              ),
            ),
          ],
        ),
        AsyncError() => const Center(
          child: Text(
            "This route couldn't be loaded.",
            style: GotiText.bodySecondary,
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
