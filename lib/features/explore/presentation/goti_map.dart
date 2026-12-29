import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/tokens.dart';
import '../../../core/providers.dart';
import '../../../routing/domain/route_models.dart';

enum MarkerKind { start, via, end }

class MapMarker {
  const MapMarker(this.at, this.kind);
  final GeoPoint at;
  final MarkerKind kind;
}

/// Everything a GOTI map shows. Native maps can't run in widget tests, so
/// screens describe the map with this and a builder draws it.
class MapSpec {
  const MapSpec({
    this.lines = const [],
    this.dashedLines = const [],
    this.markers = const [],
    this.myLocation,
    this.onTap,
    this.onCameraIdle,
    this.fitTo = const [],
    this.semanticLabel = 'Map',
  });

  /// Routes, in the accent colour.
  final List<List<GeoPoint>> lines;

  /// Straight, unrouted segments: dashed, so they never pass for roads.
  final List<List<GeoPoint>> dashedLines;
  final List<MapMarker> markers;

  /// The user's position, when they asked to show it.
  final Stream<UserLocation>? myLocation;
  final void Function(GeoPoint point)? onTap;

  /// The centre of the map once it stops moving (and when it first shows).
  final void Function(GeoPoint center)? onCameraIdle;

  /// Points the camera should show when they change.
  final List<GeoPoint> fitTo;
  final String semanticLabel;
}

typedef MapBuilder = Widget Function(MapSpec spec);

final mapBuilderProvider = Provider<MapBuilder>((ref) {
  final style = ref.watch(appConfigProvider).tileStyleUrl;
  return (spec) => GotiMap(styleUrl: style, spec: spec);
});

/// MapLibre with GOTI's layers. Attribution is always visible (OpenStreetMap
/// ODbL plus the tile provider's own credit).
class GotiMap extends StatefulWidget {
  const GotiMap({required this.styleUrl, required this.spec, super.key});

  final String styleUrl;
  final MapSpec spec;

  @override
  State<GotiMap> createState() => _GotiMapState();
}

class _GotiMapState extends State<GotiMap> {
  MapController? _controller;
  var _styleReady = false;

  static const _dhaka = Geographic(lon: 90.4125, lat: 23.8103);

  static Geographic _g(GeoPoint p) => Geographic(lon: p.lon, lat: p.lat);

  @override
  void didUpdateWidget(GotiMap old) {
    super.didUpdateWidget(old);
    if (!_sameFit(old.spec.fitTo, widget.spec.fitTo)) _fit();
  }

  static bool _sameFit(List<GeoPoint> a, List<GeoPoint> b) =>
      a.length == b.length &&
      (a.isEmpty || (a.first == b.first && a.last == b.last));

  void _fit() {
    final pts = widget.spec.fitTo;
    final c = _controller;
    if (c == null || !_styleReady || pts.isEmpty) return;
    if (pts.length == 1) {
      c.moveCamera(CameraUpdate.position(center: _g(pts.single), zoom: 14));
    } else {
      c.moveCamera(
        CameraUpdate.points([
          for (final p in pts) _g(p),
        ], padding: const EdgeInsets.all(56)),
      );
    }
  }

  void _reportCenter() {
    final c = _controller?.camera;
    final cb = widget.spec.onCameraIdle;
    if (c == null || cb == null) return;
    cb(GeoPoint(c.center.lat, c.center.lon));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final markerColor = {
      MarkerKind.start: GotiColors.success,
      MarkerKind.via: const Color(0xFFFFFFFF),
      MarkerKind.end: GotiColors.accent,
    };
    return Semantics(
      label: s.semanticLabel,
      child: MapLibreMap(
        options: MapOptions(
          style: MapStyle.url(widget.styleUrl),
          initCamera: CameraUpdate.position(
            center: s.fitTo.isEmpty ? _dhaka : _g(s.fitTo.first),
            zoom: 12,
          ),
        ),
        onMapCreated: (c) => _controller = c,
        onStyleLoaded: (_) {
          _styleReady = true;
          _fit();
          _reportCenter();
        },
        onCameraMoveEnd: s.onCameraIdle == null ? null : (_) => _reportCenter(),
        onClick: s.onTap == null
            ? null
            : (e) => s.onTap!(GeoPoint(e.point.lat, e.point.lon)),
        layers: [
          for (final line in s.lines)
            if (line.length >= 2)
              PolylineLayer(
                polylines: [
                  Feature(
                    geometry: LineString.from([for (final p in line) _g(p)]),
                  ),
                ],
                color: const Expression.literal(GotiColors.accent),
                width: const Expression.literal(5),
              ),
          for (final line in s.dashedLines)
            if (line.length >= 2)
              PolylineLayer(
                polylines: [
                  Feature(
                    geometry: LineString.from([for (final p in line) _g(p)]),
                  ),
                ],
                color: const Expression.literal(GotiColors.accent),
                width: const Expression.literal(3),
                dashArray: const Expression.literal([2, 2]),
              ),
          for (final kind in MarkerKind.values)
            if (s.markers.any((m) => m.kind == kind))
              CircleLayer(
                points: [
                  for (final m in s.markers.where((m) => m.kind == kind))
                    Feature(geometry: Point(_g(m.at))),
                ],
                radius: Expression.literal(kind == MarkerKind.via ? 6 : 8),
                color: Expression.literal(markerColor[kind]!),
                strokeWidth: const Expression.literal(2.5),
                strokeColor: const Expression.literal(Color(0xFF101010)),
              ),
        ],
        children: [
          if (s.myLocation != null) UserLocationLayer(locations: s.myLocation!),
          const SourceAttribution(),
        ],
      ),
    );
  }
}
