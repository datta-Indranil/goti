import 'package:goti/features/explore/presentation/goti_map.dart';
import 'package:goti/routing/domain/route_models.dart';
import 'package:material_ui/material_ui.dart';

/// Replaces the native map in widget tests. It shows what the map would
/// draw, and a "Tap map" button that taps the next of [taps].
class MapStandIn {
  MapStandIn([this.taps = const [], this.pans = const []]);

  final List<GeoPoint> taps;

  /// Where "Pan map" moves the centre to, in turn.
  final List<GeoPoint> pans;
  var _next = 0;
  var _nextPan = 0;
  MapSpec? last;

  Widget build(MapSpec spec) {
    last = spec;
    return Column(
      children: [
        Text(
          'map: ${spec.lines.length} lines, ${spec.dashedLines.length} dashed, '
          '${spec.markers.length} markers'
          '${spec.myLocation == null ? '' : ', my location'}',
        ),
        if (spec.fitTo.isNotEmpty)
          Text(
            spec.fitTo.length == 1
                ? 'fit: ${spec.fitTo.single.lat},${spec.fitTo.single.lon}'
                : 'fit: ${spec.fitTo.length} points',
            maxLines: 1,
          ),
        if (spec.onTap != null)
          TextButton(
            onPressed: () => spec.onTap!(taps[_next++]),
            child: const Text('Tap map'),
          ),
        if (spec.onCameraIdle != null && pans.isNotEmpty)
          TextButton(
            onPressed: () => spec.onCameraIdle!(pans[_nextPan++]),
            child: const Text('Pan map'),
          ),
      ],
    );
  }
}
