import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/router/app_gate.dart';
import '../../../files/file_exporter.dart';
import '../../../files/gpx.dart';
import '../../../routing/application/route_planner.dart';
import '../../../routing/data/routes_repository.dart';
import '../../../routing/domain/route_math.dart';
import '../../../routing/domain/route_models.dart';
import '../../../sync/sync_providers.dart';
import '../../auth/application/auth_providers.dart';
import '../../settings/application/settings_providers.dart';
import '../application/explore_providers.dart';
import 'goti_map.dart';
import 'route_widgets.dart';

/// Round button that shows the user's position, asking first.
class MyLocationButton extends ConsumerWidget {
  const MyLocationButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(myLocationProvider);
    final on = s.status == MyLocationStatus.on;
    return FloatingActionButton.small(
      heroTag: 'my-location',
      tooltip: on ? 'Hide my position' : 'Show my position',
      backgroundColor: GotiColors.bgRaised,
      foregroundColor: on ? GotiColors.accent : GotiColors.textPrimary,
      onPressed: s.status == MyLocationStatus.asking
          ? null
          : () => on
                ? ref.read(myLocationProvider.notifier).hide()
                : showMyLocation(context, ref),
      child: Icon(on ? Icons.my_location : Icons.location_searching),
    );
  }
}

/// Explains, then asks for location only for this map.
Future<void> showMyLocation(BuildContext context, WidgetRef ref) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Show your position on the map?'),
      content: const Text(
        'GOTI uses your location only while a map is open, to put a dot '
        'where you are. It isn’t recorded, saved or sent anywhere.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Not now'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Show my position'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final c = ref.read(myLocationProvider.notifier);
  await c.show();
  if (!context.mounted) return;
  final status = ref.read(myLocationProvider).status;
  final message = switch (status) {
    MyLocationStatus.denied => 'Location permission was declined.',
    MyLocationStatus.serviceDisabled =>
      'Location services are off on this device.',
    MyLocationStatus.unsupported => 'This device has no location source.',
    _ => null,
  };
  if (message != null) showGotiSnackBar(context, message);
  if (status == MyLocationStatus.deniedForever) {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Location is turned off for GOTI'),
        content: const Text(
          'To show your position, allow location for GOTI in the system '
          'settings.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              c.openSettings();
            },
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
  }
}

/// Picks a GPX route or track and saves it as a route.
Future<void> importGpxRoute(BuildContext context, WidgetRef ref) async {
  try {
    final picked = await ref.read(fileExporterProvider).pickGpx();
    if (picked == null) return;
    final gpx = parseGpxRoute(picked.text);
    final points = [
      for (final p in gpx.points)
        GeoPoint(p.latitude, p.longitude, p.elevation),
    ];
    final climb = gpx.hasElevation
        ? climbOf([
            for (final p in points)
              if (p.ele != null) p.ele!,
          ])
        : null;
    final id = await ref
        .read(routesRepositoryProvider)
        .save(
          RouteDraft(
            name: gpx.name ?? picked.name.replaceAll(RegExp(r'\.gpx$'), ''),
            description: gpx.description,
            points: points,
            distanceM: lineLengthM(points),
            ascentM: climb?.ascent,
            descentM: climb?.descent,
            source: 'imported',
            routedBy: 'GPX file',
          ),
          userId: ref.read(currentUserIdProvider),
        );
    ref.read(activitySyncServiceProvider).syncPending().ignore();
    if (!context.mounted) return;
    showGotiSnackBar(
      context,
      gpx.skippedPoints == 0
          ? 'Route imported.'
          : 'Route imported. ${gpx.skippedPoints} invalid points were skipped.',
    );
    await context.push(routePath(id));
  } on GpxImportException catch (e) {
    if (context.mounted) _explain(context, e.message);
  } on Object {
    if (context.mounted) _explain(context, "The file couldn't be read.");
  }
}

void _explain(BuildContext context, String message) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text("This file can't be imported"),
    content: Text(message),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('OK'),
      ),
    ],
  ),
);

/// Exports a saved route as GPX.
Future<void> exportRouteGpx(
  BuildContext context,
  WidgetRef ref,
  String routeId,
  Rect? origin,
) async {
  final repo = ref.read(routesRepositoryProvider);
  final route = await repo.watch(routeId).first;
  if (route == null) return;
  final points = await repo.points(routeId);
  final gpx = writeGpxRoute(
    name: route.name,
    description: route.description,
    points: [
      for (final p in points)
        GpxPoint(latitude: p.lat, longitude: p.lon, elevation: p.ele),
    ],
  );
  final slug = route.name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final name = '${slug.isEmpty ? 'route' : slug}.gpx';
  final outcome = await ref
      .read(fileExporterProvider)
      .export(
        fileName: name,
        bytes: utf8.encode(gpx),
        mimeType: 'application/gpx+xml',
        shareOrigin: origin,
      );
  if (context.mounted && outcome == ExportOutcome.saved) {
    showGotiSnackBar(context, 'Saved $name');
  }
}

/// The Explore tab: a map with your position, route planning and saved
/// routes.
class ExploreScreen extends ConsumerWidget {
  const ExploreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = MediaQuery.sizeOf(context).width >= GotiBreakpoints.sidebar;
    final location = ref.watch(myLocationProvider);
    final map = ref.watch(mapBuilderProvider)(
      MapSpec(
        myLocation: location.locations,
        semanticLabel: 'Map of your area',
      ),
    );
    final panel = const _ExplorePanel();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Explore'),
        actions: [
          IconButton(
            tooltip: 'Saved routes',
            icon: const Icon(Icons.bookmarks_outlined),
            onPressed: () => context.go(Routes.savedRoutes),
          ),
        ],
      ),
      body: wide
          ? Row(
              children: [
                SizedBox(width: 380, child: panel),
                const VerticalDivider(width: 1),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(child: map),
                      const Positioned(
                        right: GotiSpace.lg,
                        bottom: GotiSpace.xl,
                        child: MyLocationButton(),
                      ),
                    ],
                  ),
                ),
              ],
            )
          : Stack(
              children: [
                Positioned.fill(child: map),
                const Positioned(
                  right: GotiSpace.lg,
                  bottom: 168,
                  child: MyLocationButton(),
                ),
                Positioned(
                  left: GotiSpace.lg,
                  right: GotiSpace.lg,
                  bottom: GotiSpace.lg,
                  child: GotiCard(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PrimaryButton(
                          label: 'Plan a route',
                          onPressed: () => context.go(Routes.planRoute),
                        ),
                        const SizedBox(height: GotiSpace.sm),
                        SecondaryButton(
                          label: 'Saved routes',
                          onPressed: () => context.go(Routes.savedRoutes),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _ExplorePanel extends ConsumerWidget {
  const _ExplorePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routes = ref.watch(savedRoutesProvider).value ?? const [];
    final fmt = ref.watch(unitFormatterProvider);
    return ListView(
      padding: const EdgeInsets.all(GotiSpace.lg),
      children: [
        PrimaryButton(
          label: 'Plan a route',
          onPressed: () => context.go(Routes.planRoute),
        ),
        const SizedBox(height: GotiSpace.sm),
        SecondaryButton(
          label: 'Import a GPX route',
          onPressed: () => importGpxRoute(context, ref),
        ),
        const SizedBox(height: GotiSpace.xl),
        SectionHeader(
          'Saved routes',
          trailing: routes.isEmpty
              ? null
              : TextButton(
                  onPressed: () => context.go(Routes.savedRoutes),
                  child: const Text('All'),
                ),
        ),
        const SizedBox(height: GotiSpace.sm),
        if (routes.isEmpty)
          const Text(
            'Routes you plan or import appear here.',
            style: GotiText.bodySecondary,
          )
        else
          for (final r in routes.take(8))
            Padding(
              padding: const EdgeInsets.only(bottom: GotiSpace.sm),
              child: RouteCard(route: r, fmt: fmt),
            ),
      ],
    );
  }
}

class SavedRoutesScreen extends ConsumerWidget {
  const SavedRoutesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routes = ref.watch(savedRoutesProvider);
    final fmt = ref.watch(unitFormatterProvider);
    final wide = MediaQuery.sizeOf(context).width >= GotiBreakpoints.sidebar;
    final gutter = wide ? GotiSpace.gutterDesktop : GotiSpace.gutterMobile;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Saved routes'),
        actions: [
          IconButton(
            tooltip: 'Import a GPX route',
            icon: const Icon(Icons.upload_file_outlined),
            onPressed: () => importGpxRoute(context, ref),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'plan',
        onPressed: () => context.go(Routes.planRoute),
        icon: const Icon(Icons.add_road),
        label: const Text('Plan a route'),
      ),
      body: switch (routes) {
        AsyncData(:final value) when value.isEmpty => Padding(
          padding: EdgeInsets.all(gutter),
          child: const EmptyState(
            icon: Icons.route_outlined,
            title: 'No saved routes yet',
            message:
                'Plan a route on the map, import a GPX file, or save a ride '
                'you recorded as a route.',
          ),
        ),
        AsyncData(:final value) => ListView(
          padding: EdgeInsets.fromLTRB(gutter, GotiSpace.md, gutter, 96),
          children: [
            ReadableWidth(
              maxWidth: 720,
              child: Column(
                children: [
                  for (final r in value)
                    Padding(
                      padding: const EdgeInsets.only(bottom: GotiSpace.sm),
                      child: RouteCard(route: r, fmt: fmt),
                    ),
                ],
              ),
            ),
          ],
        ),
        AsyncError() => const Center(
          child: Text(
            "Routes couldn't be loaded.",
            style: GotiText.bodySecondary,
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
