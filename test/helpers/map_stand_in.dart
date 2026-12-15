import 'package:goti/features/explore/presentation/goti_map.dart';
import 'package:goti/routing/domain/route_models.dart';
import 'package:material_ui/material_ui.dart';

/// Replaces the native map in widget tests. It shows what the map would
/// draw, and a "Tap map" button that taps the next of [taps].
class MapStandIn {
  MapStandIn([this.taps = const []]);

  final List<GeoPoint> taps;
  var _next = 0;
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
        if (spec.onTap != null)
          TextButton(
            onPressed: () => spec.onTap!(taps[_next++]),
            child: const Text('Tap map'),
          ),
      ],
    );
  }
}
