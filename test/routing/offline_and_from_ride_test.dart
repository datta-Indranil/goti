import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/features/explore/data/offline_maps.dart';
import 'package:goti/routing/data/routes_repository.dart';
import 'package:goti/routing/domain/route_models.dart';

import '../helpers/fixture_rides.dart';
import '../helpers/test_database.dart';

void main() {
  group('offline tile estimate', () {
    test('tile maths matches the slippy-map formula', () {
      expect(tileOf(0, 0, 0), (0, 0));
      expect(tileOf(85, -180, 1), (0, 0));
      expect(tileOf(-85, 179.9, 1), (1, 1));
      // Dhaka at zoom 15 (cross-checked with the OSM wiki formula by hand).
      final n = 1 << 15;
      final x = ((90.4125 + 180) / 360 * n).floor();
      final latRad = 23.8103 * math.pi / 180;
      final y =
          ((1 - math.log(math.tan(latRad) + 1 / math.cos(latRad)) / math.pi) /
                  2 *
                  n)
              .floor();
      expect(tileOf(23.8103, 90.4125, 15), (x, y));
    });

    test('a single point costs one tile per zoom', () {
      expect(corridorTileCount(const [GeoPoint(23.81, 90.41)]), 6);
    });

    test('longer routes cost more, roughly in proportion at high zoom', () {
      List<GeoPoint> east(double km) => [
        const GeoPoint(23.81, 90.41),
        GeoPoint(
          23.81,
          90.41 + km / (111.32 * math.cos(23.81 * math.pi / 180)),
        ),
      ];
      final ten = corridorTileCount(east(10));
      final forty = corridorTileCount(east(40));
      // At zoom 15 a tile is ~1.12 km wide here, so 10 km crosses ~10 tiles.
      expect(ten, inInclusiveRange(15, 30));
      expect(forty, greaterThan(ten * 3));
      expect(forty, lessThan(maxOfflineTiles));
      // A 400 km ride is over the per-download limit.
      expect(
        corridorTileCount(east(400)),
        lessThan(maxOfflineTiles),
        reason: 'a straight line is cheap',
      );
      final zigzag = [
        for (var i = 0; i < 400; i++)
          GeoPoint(23.6 + (i.isEven ? 0 : 0.3), 90.0 + i * 0.01),
      ];
      expect(corridorTileCount(zigzag), greaterThan(maxOfflineTiles));
    });
  });

  test('a recorded ride saved as a route keeps its line and figures', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    await FixtureRide.load('hilly').recordInto(
      db,
      id: 'r',
      start: DateTime.utc(2026, 12, 12, 7),
      title: 'Hill repeats',
    );
    final ride = await db.select(db.activities).getSingle();
    final id = await RoutesRepository(db).saveFromActivity('r', userId: null);
    final route = await (db.select(
      db.savedRoutes,
    )..where((t) => t.id.equals(id))).getSingle();
    final points = await RoutesRepository(db).points(id);
    expect(route.name, 'Hill repeats');
    expect(route.source, 'from_activity');
    expect(route.distanceM, ride.distanceM);
    expect(route.elevationGainM, ride.elevationGainM);
    expect(
      points.length,
      lessThan(ride.acceptedPoints),
      reason: 'thinned to ≥ 10 m',
    );
    expect(points.length, greaterThan(ride.distanceM / 20));
  });
}
