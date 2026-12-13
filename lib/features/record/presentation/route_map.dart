import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/tokens.dart';
import '../../../core/providers.dart';
import '../../../gps/application/recorder_controller.dart' show RoutePoint;

typedef RouteMapBuilder = Widget Function({
  required List<RoutePoint> route,
  RoutePoint? position,
  bool follow,
});

/// Builds the map. Overridden in widget tests, where native maps can't run.
final routeMapBuilderProvider = Provider<RouteMapBuilder>((ref) {
  final style = ref.watch(appConfigProvider).tileStyleUrl;
  return ({required route, position, follow = false}) => RouteMap(
    styleUrl: style,
    route: route,
    position: position,
    follow: follow,
  );
});

/// MapLibre map with the ride's route (orange) and the current position.
/// Attribution is always shown (OpenStreetMap ODbL + the tile provider).
class RouteMap extends StatefulWidget {
  const RouteMap({
    required this.styleUrl,
    required this.route,
    this.position,
    this.follow = false,
    super.key,
  });

  final String styleUrl;
  final List<RoutePoint> route;
  final RoutePoint? position;

  /// Keep the camera centred on [position] (live recording).
  final bool follow;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> {
  MapController? _controller;

  static const _dhaka = Geographic(lon: 90.4125, lat: 23.8103);

  Geographic? get _focus {
    final p =
        widget.position ?? (widget.route.isEmpty ? null : widget.route.last);
    return p == null ? null : Geographic(lon: p.lon, lat: p.lat);
  }

  @override
  void didUpdateWidget(RouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final focus = _focus;
    if (widget.follow &&
        focus != null &&
        widget.position != oldWidget.position) {
      _controller?.moveCamera(CameraUpdate.position(center: focus));
    }
  }

  void _fitRoute() {
    if (widget.follow || widget.route.length < 2) return;
    _controller?.moveCamera(
      CameraUpdate.points([
        for (final p in widget.route) Geographic(lon: p.lon, lat: p.lat),
      ], padding: const EdgeInsets.all(48)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final position = widget.position;
    return MapLibreMap(
      options: MapOptions(
        style: MapStyle.url(widget.styleUrl),
        initCamera: CameraUpdate.position(center: _focus ?? _dhaka, zoom: 15),
      ),
      onMapCreated: (controller) => _controller = controller,
      onStyleLoaded: (_) => _fitRoute(),
      layers: [
        if (widget.route.length >= 2)
          PolylineLayer(
            polylines: [
              Feature(
                geometry: LineString.from([
                  for (final p in widget.route)
                    Geographic(lon: p.lon, lat: p.lat),
                ]),
              ),
            ],
            color: const Expression.literal(GotiColors.accent),
            width: const Expression.literal(5),
          ),
        if (position != null)
          CircleLayer(
            points: [
              Feature(
                geometry: Point(
                  Geographic(lon: position.lon, lat: position.lat),
                ),
              ),
            ],
            radius: const Expression.literal(7),
            color: const Expression.literal(Color(0xFFFFFFFF)),
            strokeWidth: const Expression.literal(3),
            strokeColor: const Expression.literal(GotiColors.accent),
          ),
      ],
      children: const [SourceAttribution()],
    );
  }
}
