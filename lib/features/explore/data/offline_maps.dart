import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart';

import '../../../core/providers.dart';
import '../../../routing/domain/route_models.dart';

/// Zooms saved for a route: enough to ride by (street names from ~14).
const offlineMinZoom = 10;
const offlineMaxZoom = 15;

/// OpenFreeMap allows offline downloads of at most 3,000 tiles each
/// (MAPS_ROUTING_AND_COSTS.md §1a); GOTI applies the same cap everywhere.
const maxOfflineTiles = 3000;

/// Web-Mercator tile containing a point at zoom [z].
(int, int) tileOf(double lat, double lon, int z) {
  final n = 1 << z;
  final x = ((lon + 180) / 360 * n).floor().clamp(0, n - 1);
  final latRad = lat * math.pi / 180;
  final y =
      ((1 - math.log(math.tan(latRad) + 1 / math.cos(latRad)) / math.pi) /
              2 *
              n)
          .floor()
          .clamp(0, n - 1);
  return (x, y);
}

/// Tiles a line passes through between [minZoom] and [maxZoom] — what a
/// MapLibre geometry region over the line downloads. Segments are sampled
/// at a quarter of a tile so no crossed tile is missed.
int corridorTileCount(
  List<GeoPoint> line, {
  int minZoom = offlineMinZoom,
  int maxZoom = offlineMaxZoom,
}) {
  var total = 0;
  for (var z = minZoom; z <= maxZoom; z++) {
    final tiles = <(int, int)>{};
    final tileDeg = 360 / (1 << z);
    final step = tileDeg / 4;
    for (var i = 0; i < line.length; i++) {
      final b = line[i];
      if (i == 0) {
        tiles.add(tileOf(b.lat, b.lon, z));
        continue;
      }
      final a = line[i - 1];
      final span = math.max((b.lat - a.lat).abs(), (b.lon - a.lon).abs());
      final n = math.max(1, (span / step).ceil());
      for (var k = 1; k <= n; k++) {
        final t = k / n;
        tiles.add(
          tileOf(a.lat + (b.lat - a.lat) * t, a.lon + (b.lon - a.lon) * t, z),
        );
      }
    }
    total += tiles.length;
  }
  return total;
}

class OfflineProgress {
  const OfflineProgress({this.regionId, this.fraction, this.done = false});

  final int? regionId;

  /// 0–1, or null while the size is still being worked out.
  final double? fraction;
  final bool done;
}

/// Map caching. The ambient cache (areas already viewed) works wherever the
/// map SDK supports it; whole-route downloads also need a tile provider that
/// allows them ([AppConfig.offlineMapDownloads]).
abstract interface class OfflineMaps {
  /// The platform map SDK can store maps for offline use.
  bool get platformSupported;

  /// Route downloads are allowed by this build's tile provider.
  bool get downloadsAllowed;

  Future<void> clearCache();
  Stream<OfflineProgress> downloadRoute({
    required String routeId,
    required List<GeoPoint> line,
  });
  Future<void> deleteRegion(int regionId);
}

class MapLibreOfflineMaps implements OfflineMaps {
  MapLibreOfflineMaps({required this.styleUrl, required this.downloadsAllowed});

  final String styleUrl;
  @override
  final bool downloadsAllowed;
  Future<OfflineManager>? _manager;

  Future<OfflineManager> get _m => _manager ??= OfflineManager.createInstance();

  @override
  bool get platformSupported => OfflineManager.isSupported;

  @override
  Future<void> clearCache() async => (await _m).clearAmbientCache();

  @override
  Stream<OfflineProgress> downloadRoute({
    required String routeId,
    required List<GeoPoint> line,
  }) async* {
    final m = await _m;
    yield* m
        .downloadRegion(
          definition: OfflineGeometryRegionDefinition(
            geometry: LineString.from([
              for (final p in line) Geographic(lon: p.lon, lat: p.lat),
            ]),
            styleUrl: styleUrl,
            minZoom: offlineMinZoom.toDouble(),
            maxZoom: offlineMaxZoom.toDouble(),
            pixelRatio: 2,
          ),
          metadata: {'goti_route_id': routeId},
        )
        .map(
          (p) => OfflineProgress(
            regionId: p.region.id,
            fraction: p.progress,
            done: p.downloadCompleted,
          ),
        );
  }

  @override
  Future<void> deleteRegion(int regionId) async =>
      (await _m).deleteRegion(regionId: regionId);
}

final offlineMapsProvider = Provider<OfflineMaps>((ref) {
  final config = ref.watch(appConfigProvider);
  return MapLibreOfflineMaps(
    styleUrl: config.tileStyleUrl,
    downloadsAllowed: config.offlineMapDownloads,
  );
});
