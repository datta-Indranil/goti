import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../gps/application/recorder_controller.dart';
import '../../../gps/data/location_source.dart';
import '../../../routing/application/place_search.dart';
import '../../../routing/application/route_planner.dart';
import '../../../routing/domain/places.dart';
import '../../../routing/domain/route_math.dart';
import '../../../routing/domain/route_models.dart';
import '../../settings/application/settings_providers.dart';
import '../application/explore_providers.dart';
import 'explore_screen.dart';
import 'goti_map.dart';
import 'route_widgets.dart';

/// Route planning: search a place, paste coordinates, start from your
/// position, tap the map, or place a point exactly under a cross-hair. Every
/// gap is routed by the configured engine; straight lines appear only when
/// the user chooses them, and are dashed and labelled.
class RoutePlannerScreen extends ConsumerStatefulWidget {
  const RoutePlannerScreen({super.key});

  @override
  ConsumerState<RoutePlannerScreen> createState() => _RoutePlannerScreenState();
}

/// Off, adding a new point, or moving point [index].
class _Pin {
  const _Pin.add() : index = null;
  const _Pin.move(int this.index);
  final int? index;
}

class _RoutePlannerScreenState extends ConsumerState<RoutePlannerScreen> {
  /// Where the map is looking; Dhaka until the map reports.
  GeoPoint _center = const GeoPoint(23.8103, 90.4125);

  /// What the camera should show next (search results, a point to move).
  List<GeoPoint> _focus = const [];
  _Pin? _pin;
  bool _searching = false;
  bool _locating = false;

  RoutePlanner get _planner => ref.read(routePlannerProvider.notifier);

  void _tooMany() => showGotiSnackBar(
    context,
    'A route can have up to ${RoutePlanner.maxWaypoints} points.',
  );

  void _add(GeoPoint p, {String? name}) {
    if (!_planner.addWaypoint(p, name: name)) _tooMany();
  }

  void _choose(Place place) {
    final pin = _pin;
    if (pin?.index case final i?) {
      _planner.moveWaypoint(i, place.point, name: place.name);
    } else {
      _add(place.point, name: place.name);
    }
    setState(() {
      _pin = null;
      _focus = [place.point];
    });
  }

  void _startPin(_Pin pin) {
    final w = ref.read(routePlannerProvider).waypoints;
    setState(() {
      _pin = pin;
      if (pin.index case final i? when i < w.length) _focus = [w[i]];
    });
  }

  void _confirmPin() {
    final pin = _pin;
    if (pin == null) return;
    if (pin.index case final i?) {
      _planner.moveWaypoint(i, _center);
    } else {
      _add(_center);
    }
    setState(() => _pin = null);
  }

  Future<void> _useMyLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    final result = await currentPosition(ref.read(locationSourceProvider));
    if (!mounted) return;
    setState(() => _locating = false);
    final p = result.point;
    if (p != null) {
      _choose(Place(name: 'My location', point: p, kind: PlaceKind.myLocation));
      return;
    }
    switch (result.access) {
      case LocationAccess.deniedForever:
        await _askForSettings();
      case LocationAccess.denied:
        showGotiSnackBar(context, 'Location permission was declined.');
      case LocationAccess.serviceDisabled:
        showGotiSnackBar(context, 'Location services are off on this device.');
      case LocationAccess.unsupported:
        showGotiSnackBar(context, 'This device has no location source.');
      case LocationAccess.granted:
        showGotiSnackBar(
          context,
          'No GPS position yet. Try outdoors, or search for the place.',
        );
    }
  }

  Future<void> _askForSettings() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Location is turned off for GOTI'),
      content: const Text(
        'To start from your position, allow location for GOTI in the '
        'system settings.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            Navigator.pop(context);
            ref.read(locationSourceProvider).openAppSettings();
          },
          child: const Text('Open settings'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final plan = ref.watch(routePlannerProvider);
    final location = ref.watch(myLocationProvider);
    final wide = MediaQuery.sizeOf(context).width >= GotiBreakpoints.sidebar;
    final pin = _pin;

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
        fitTo: _focus,
        onCameraIdle: (c) => _center = c,
        // While placing under the cross-hair, taps would add stray points.
        onTap: pin == null ? (p) => _add(p) : null,
        semanticLabel: pin == null
            ? 'Planning map. Tap to add a point. ${w.length} points so far.'
            : 'Planning map. Move the map to put the cross where the point '
                  'goes.',
      ),
    );

    final mapArea = Stack(
      children: [
        Positioned.fill(child: map),
        if (pin != null)
          const Positioned.fill(child: IgnorePointer(child: _CrossHair())),
        Positioned(
          left: GotiSpace.md,
          right: GotiSpace.md,
          top: GotiSpace.md,
          child: _PlaceSearchBar(
            center: () => _center,
            onChoose: _choose,
            onMyLocation: _useMyLocation,
            onFocusChanged: (f) => setState(() => _searching = f),
          ),
        ),
        if (pin == null)
          Positioned(
            right: GotiSpace.lg,
            bottom: GotiSpace.lg,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton.small(
                  heroTag: 'pin-point',
                  tooltip: 'Place a point exactly',
                  backgroundColor: GotiColors.bgRaised,
                  foregroundColor: GotiColors.textPrimary,
                  onPressed: () => _startPin(const _Pin.add()),
                  child: const Icon(Icons.add_location_alt_outlined),
                ),
                const SizedBox(height: GotiSpace.sm),
                const MyLocationButton(),
              ],
            ),
          )
        else
          Positioned(
            left: GotiSpace.md,
            right: GotiSpace.md,
            bottom: GotiSpace.md,
            child: _PinBar(
              moving: pin.index,
              onCancel: () => setState(() => _pin = null),
              onConfirm: _confirmPin,
            ),
          ),
      ],
    );

    final panel = _PlannerPanel(
      locating: _locating,
      onMyLocation: _useMyLocation,
      onMovePoint: (i) => _startPin(_Pin.move(i)),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Plan a route'),
        actions: [
          IconButton(
            tooltip: 'Undo last point',
            icon: const Icon(Icons.undo),
            onPressed: plan.isEmpty ? null : _planner.undo,
          ),
          IconButton(
            tooltip: 'Start over',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: plan.isEmpty ? null : _planner.clear,
          ),
        ],
      ),
      body: wide
          ? Row(
              children: [
                SizedBox(width: 400, child: panel),
                const VerticalDivider(width: 1),
                Expanded(child: mapArea),
              ],
            )
          : Column(
              children: [
                Expanded(child: mapArea),
                // While typing, the keyboard needs the room.
                if (!_searching)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.45,
                    ),
                    child: Material(color: GotiColors.bgRaised, child: panel),
                  ),
              ],
            ),
    );
  }
}

/// A cross at the exact centre of the map.
class _CrossHair extends StatelessWidget {
  const _CrossHair();

  @override
  Widget build(BuildContext context) => const Center(
    child: Stack(
      alignment: Alignment.center,
      children: [
        Icon(Icons.add, size: 44, color: Color(0xFF101010)),
        Icon(Icons.add, size: 36, color: GotiColors.accent),
      ],
    ),
  );
}

class _PinBar extends StatelessWidget {
  const _PinBar({
    required this.moving,
    required this.onCancel,
    required this.onConfirm,
  });

  /// The point being moved, or null when adding one.
  final int? moving;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) => Material(
    color: GotiColors.bgRaised,
    borderRadius: BorderRadius.circular(GotiRadius.md),
    elevation: 2,
    child: Padding(
      padding: const EdgeInsets.all(GotiSpace.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Move the map until the cross is exactly where the point goes. '
            'Zoom in for precision.',
            style: GotiText.bodySecondary,
          ),
          const SizedBox(height: GotiSpace.sm),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: GotiSpace.sm,
            runSpacing: GotiSpace.sm,
            children: [
              OutlinedButton(onPressed: onCancel, child: const Text('Cancel')),
              FilledButton(
                onPressed: onConfirm,
                child: Text(
                  moving == null
                      ? 'Add point here'
                      : 'Move point ${moving! + 1} here',
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Search box over the map, with results below it.
class _PlaceSearchBar extends ConsumerStatefulWidget {
  const _PlaceSearchBar({
    required this.center,
    required this.onChoose,
    required this.onMyLocation,
    required this.onFocusChanged,
  });

  final GeoPoint Function() center;
  final void Function(Place place) onChoose;
  final VoidCallback onMyLocation;
  final void Function(bool focused) onFocusChanged;

  @override
  ConsumerState<_PlaceSearchBar> createState() => _PlaceSearchBarState();
}

class _PlaceSearchBarState extends ConsumerState<_PlaceSearchBar> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      widget.onFocusChanged(_focus.hasFocus);
      setState(() {});
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _done() {
    _text.clear();
    ref.read(placeSearchProvider.notifier).clear();
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final search = ref.watch(placeSearchProvider);
    final open = _focus.hasFocus;
    final hasPlaceSearch = ref.watch(geocoderProvider) != null;

    final rows = <Widget>[
      if (search.query.trim().isEmpty)
        ListTile(
          leading: const Icon(Icons.my_location, color: GotiColors.accent),
          title: const Text('Your location'),
          subtitle: const Text('Used once for this point, not tracked'),
          onTap: () {
            _done();
            widget.onMyLocation();
          },
        ),
      for (final p in search.results)
        ListTile(
          leading: Icon(_iconFor(p.kind), color: GotiColors.textSecondary),
          title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: p.detail.isEmpty
              ? null
              : Text(p.detail, maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () {
            _done();
            widget.onChoose(p);
          },
        ),
      if (search.loading && search.results.isEmpty)
        const ListTile(
          leading: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          title: Text('Searching…'),
        ),
      if (search.error case final e?)
        ListTile(leading: const Icon(Icons.error_outline), title: Text(e)),
      if (search.nothingFound)
        const ListTile(
          leading: Icon(Icons.search_off),
          title: Text('No places found'),
          subtitle: Text('Try another spelling, or paste coordinates.'),
        ),
    ];

    return Material(
      color: GotiColors.bgRaised,
      borderRadius: BorderRadius.circular(GotiRadius.md),
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _text,
            focusNode: _focus,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: hasPlaceSearch
                  ? 'Search a place or paste coordinates'
                  : 'Paste coordinates (23.7465, 90.3760)',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: open || _text.text.isNotEmpty
                  ? IconButton(
                      tooltip: 'Close search',
                      icon: const Icon(Icons.close),
                      onPressed: _done,
                    )
                  : null,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
            ),
            onChanged: (q) {
              setState(() {});
              ref
                  .read(placeSearchProvider.notifier)
                  .setQuery(q, near: widget.center());
            },
            onSubmitted: (_) {
              final first = ref.read(placeSearchProvider).results.firstOrNull;
              if (first != null) {
                _done();
                widget.onChoose(first);
              }
            },
          ),
          if (open && rows.isNotEmpty) ...[
            const Divider(height: 1),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.4,
              ),
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  ...rows,
                  if (search.results.isNotEmpty &&
                      search.results.first.kind != PlaceKind.coordinates)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        GotiSpace.lg,
                        GotiSpace.xs,
                        GotiSpace.lg,
                        GotiSpace.sm,
                      ),
                      child: Text(
                        'Search by Photon · © OpenStreetMap contributors',
                        style: GotiText.label.copyWith(fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static IconData _iconFor(PlaceKind k) => switch (k) {
    PlaceKind.coordinates => Icons.pin_drop_outlined,
    PlaceKind.myLocation => Icons.my_location,
    PlaceKind.street => Icons.add_road,
    PlaceKind.area => Icons.location_city_outlined,
    PlaceKind.poi => Icons.place_outlined,
  };
}

class _PlannerPanel extends ConsumerWidget {
  const _PlannerPanel({
    required this.locating,
    required this.onMyLocation,
    required this.onMovePoint,
  });

  final bool locating;
  final VoidCallback onMyLocation;
  final void Function(int index) onMovePoint;

  Future<void> _save(BuildContext context, WidgetRef ref) async {
    final name = await showNameDialog(
      context,
      title: 'Save route',
      action: 'Save',
    );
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
                ? 'Search for a place, tap the map, or start from your '
                      'location. GOTI finds a cycling route between the '
                      'points.'
                : 'Now add where you want to go next.',
            style: GotiText.bodySecondary,
          ),
        if (w.isEmpty) ...[
          const SizedBox(height: GotiSpace.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: locating ? null : onMyLocation,
              icon: locating
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location),
              label: Text(
                locating ? 'Finding your position…' : 'Start from my location',
              ),
            ),
          ),
        ],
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
        if (w.isNotEmpty) ...[
          const SizedBox(height: GotiSpace.lg),
          const SectionHeader('Points'),
          const SizedBox(height: GotiSpace.xs),
          for (var i = 0; i < w.length; i++)
            _WaypointRow(
              index: i,
              count: w.length,
              point: w[i],
              name: plan.nameAt(i),
              onMove: () => onMovePoint(i),
              onRemove: () => planner.removeWaypoint(i),
            ),
          const SizedBox(height: GotiSpace.sm),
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

class _WaypointRow extends StatelessWidget {
  const _WaypointRow({
    required this.index,
    required this.count,
    required this.point,
    required this.name,
    required this.onMove,
    required this.onRemove,
  });

  final int index;
  final int count;
  final GeoPoint point;
  final String? name;
  final VoidCallback onMove;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final (role, color) = index == 0
        ? ('Start', GotiColors.success)
        : index == count - 1
        ? ('Finish', GotiColors.accent)
        : ('Point ${index + 1}', GotiColors.textPrimary);
    final n = index + 1;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 14,
        backgroundColor: color,
        foregroundColor: GotiColors.bg,
        child: Text('$n', style: const TextStyle(fontSize: 12)),
      ),
      title: Text(
        name ?? formatCoordinates(point),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(role),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Move point $n',
            icon: const Icon(Icons.edit_location_alt_outlined),
            onPressed: onMove,
          ),
          IconButton(
            tooltip: 'Remove point $n',
            icon: const Icon(Icons.close),
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}
