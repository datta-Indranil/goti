import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../routing/application/route_planner.dart';
import '../../../routing/domain/route_models.dart';
import '../application/explore_providers.dart';
import '../data/offline_maps.dart';

/// "Save map for offline" on a route, when the platform and the tile
/// provider allow it. Otherwise it says what works instead.
class OfflineMapSection extends ConsumerStatefulWidget {
  const OfflineMapSection({
    required this.routeId,
    required this.points,
    super.key,
  });

  final String routeId;
  final List<GeoPoint> points;

  @override
  ConsumerState<OfflineMapSection> createState() => _OfflineMapSectionState();
}

class _OfflineMapSectionState extends ConsumerState<OfflineMapSection> {
  double? _progress;
  var _downloading = false;
  String? _error;

  Future<void> _download() async {
    final maps = ref.read(offlineMapsProvider);
    setState(() {
      _downloading = true;
      _error = null;
      _progress = null;
    });
    try {
      int? region;
      await for (final p in maps.downloadRoute(
        routeId: widget.routeId,
        line: widget.points,
      )) {
        region = p.regionId ?? region;
        if (mounted) setState(() => _progress = p.fraction);
        if (p.done) break;
      }
      if (region != null) {
        await ref
            .read(routesRepositoryProvider)
            .setOfflineRegion(widget.routeId, region);
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = "The map couldn't be saved ($e).");
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _remove(int region) async {
    await ref.read(offlineMapsProvider).deleteRegion(region);
    await ref
        .read(routesRepositoryProvider)
        .setOfflineRegion(widget.routeId, null);
  }

  @override
  Widget build(BuildContext context) {
    final maps = ref.watch(offlineMapsProvider);
    final route = ref.watch(savedRouteProvider(widget.routeId)).value;
    final region = route?.offlineRegionId;

    final String text;
    Widget? action;
    if (!maps.platformSupported) {
      text = 'Offline maps aren’t available on this device.';
    } else if (region != null) {
      text = 'The map along this route is saved for offline use.';
      action = TextButton(
        onPressed: () => _remove(region),
        child: const Text('Remove'),
      );
    } else if (!maps.downloadsAllowed) {
      text =
          'Maps you have viewed stay available offline for a while. Saving '
          'a whole route’s map needs a tile provider that allows downloads, '
          'which this build doesn’t use.';
    } else {
      final tiles = corridorTileCount(widget.points);
      if (tiles > maxOfflineTiles) {
        text =
            'This route is too long to save in one go ($tiles map tiles; the '
            'limit is $maxOfflineTiles).';
      } else {
        text = 'Save the map along this route (about $tiles map tiles).';
        action = _downloading
            ? null
            : TextButton(onPressed: _download, child: const Text('Save map'));
      }
    }
    return GotiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader('Offline map'),
          const SizedBox(height: GotiSpace.sm),
          Row(
            children: [
              Expanded(child: Text(text, style: GotiText.bodySecondary)),
              ?action,
            ],
          ),
          if (_downloading) ...[
            const SizedBox(height: GotiSpace.sm),
            LinearProgressIndicator(value: _progress),
          ],
          if (_error != null) ...[
            const SizedBox(height: GotiSpace.sm),
            Text(
              _error!,
              style: GotiText.label.copyWith(color: GotiColors.danger),
            ),
          ],
        ],
      ),
    );
  }
}
