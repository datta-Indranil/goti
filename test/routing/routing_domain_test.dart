import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/files/gpx.dart';
import 'package:goti/routing/data/goti_routing_provider.dart';
import 'package:goti/routing/data/valhalla_provider.dart';
import 'package:goti/routing/domain/route_math.dart';
import 'package:goti/routing/domain/route_models.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('polyline', () {
    test("decodes Google's documented example (precision 5)", () {
      final p = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@', precision: 5);
      expect(p.map((x) => (x.lat, x.lon)), [
        (38.5, -120.2),
        (40.7, -120.95),
        (43.252, -126.453),
      ]);
    });

    test('round-trips at precision 6', () {
      final pts = [
        const GeoPoint(23.810331, 90.412521),
        const GeoPoint(23.811, 90.4131),
        const GeoPoint(-33.9, 151.2),
      ];
      final back = decodePolyline(encodePolyline(pts));
      for (var i = 0; i < pts.length; i++) {
        expect(back[i].lat, closeTo(pts[i].lat, 1e-6));
        expect(back[i].lon, closeTo(pts[i].lon, 1e-6));
      }
      expect(() => decodePolyline('_p~iF~'), throwsFormatException);
    });
  });

  group('climb and difficulty', () {
    test('hysteresis ignores noise but counts real climbs', () {
      expect(climbOf([10, 11, 10, 12, 11, 10]).ascent, 0);
      final c = climbOf([10, 20, 15, 40, 38, 5]);
      expect(c.ascent, 35);
      expect(c.descent, 40, reason: '5 down to 15, then 35 down to 5');
    });

    test('difficulty bands', () {
      expect(difficultyOf(12000, 40), RouteDifficulty.easy);
      expect(difficultyOf(28000, 150), RouteDifficulty.moderate); // 31 eq-km
      expect(difficultyOf(20000, 200), RouteDifficulty.moderate); // 10 m/km
      expect(
        difficultyOf(60000, 1200),
        RouteDifficulty.hard,
      ); // 84 eq-km, 20 m/km
      expect(difficultyOf(90000, 300), RouteDifficulty.hard);
      expect(difficultyOf(160000, 0), RouteDifficulty.expert);
      expect(difficultyOf(40000, 1100), RouteDifficulty.expert); // 27.5 m/km
      expect(
        difficultyOf(3000, 300),
        RouteDifficulty.easy,
        reason: 'short ramp',
      );
    });

    test('joining legs keeps one copy of shared points and sums figures', () {
      final a = RoutingResult(
        points: const [GeoPoint(0, 0), GeoPoint(0, 1)],
        distanceM: 100,
        ascentM: 5,
        descentM: 1,
        elevation: const [ElevationSample(0, 10), ElevationSample(100, 15)],
        provider: 'openrouteservice',
      );
      final b = RoutingResult(
        points: const [GeoPoint(0, 1), GeoPoint(0, 2)],
        distanceM: 50,
        ascentM: 2,
        descentM: 0,
        elevation: const [ElevationSample(0, 15), ElevationSample(50, 17)],
        provider: 'openrouteservice',
      );
      final j = joinLegs([a, b]);
      expect(j.points, hasLength(3));
      expect(j.distanceM, 150);
      expect(j.ascentM, 7);
      expect(j.elevation.last.distanceM, 150);
      final withStraight = joinLegs([
        a,
        straightSegment(const GeoPoint(0, 2), const GeoPoint(0, 3)),
      ]);
      expect(
        withStraight.ascentM,
        isNull,
        reason: 'unknown for straight segments',
      );
      expect(withStraight.provider, 'openrouteservice + straight line');
    });
  });

  group('Valhalla', () {
    // Shaped like the documented /route response with elevation_interval.
    String response() => jsonEncode({
      'trip': {
        'summary': {'length': 1.25, 'time': 300.0},
        'units': 'kilometers',
        'legs': [
          {
            'summary': {'length': 1.25, 'time': 300.0},
            'shape': encodePolyline(const [
              GeoPoint(23.78, 90.41),
              GeoPoint(23.785, 90.412),
              GeoPoint(23.79, 90.415),
            ]),
            'elevation_interval': 30.0,
            'elevation': [10.0, 12.0, 18.0, 22.0, 21.0],
          },
        ],
        'status': 0,
      },
    });

    test('request uses documented bicycle costing', () {
      final body = ValhallaRoutingProvider.requestBody(const [
        GeoPoint(1, 2),
        GeoPoint(3, 4),
      ], const RouteOptions(profile: RouteProfile.road, avoidHills: true));
      final bike = (body['costing_options']! as Map)['bicycle'] as Map;
      expect(body['costing'], 'bicycle');
      expect(bike['bicycle_type'], 'road');
      expect(bike['use_hills'], lessThan(0.25));
      expect(body['elevation_interval'], 30.0);
      expect((body['locations']! as List).first, {
        'lat': 1,
        'lon': 2,
        'type': 'break',
      });
    });

    test('parses shape, distance and elevation', () async {
      final client = MockClient((req) async {
        expect(req.url.toString(), 'https://route.example.org/route');
        return http.Response(response(), 200);
      });
      final r =
          await ValhallaRoutingProvider(
            client,
            'https://route.example.org/',
          ).route(const [
            GeoPoint(23.78, 90.41),
            GeoPoint(23.79, 90.415),
          ], const RouteOptions());
      expect(r.points, hasLength(3));
      expect(r.points.first.lat, closeTo(23.78, 1e-6));
      expect(r.distanceM, 1250);
      expect(r.durationS, 300);
      expect(r.elevation.map((e) => e.distanceM), [0, 30, 60, 90, 120]);
      expect(r.ascentM, 12);
      expect(r.provider, 'Valhalla');
    });

    test('maps errors', () async {
      Future<RoutingFailure> failureOf(int status, Object body) async {
        try {
          await ValhallaRoutingProvider(
            MockClient((_) async => http.Response(jsonEncode(body), status)),
            'https://x',
          ).route(const [GeoPoint(0, 0), GeoPoint(1, 1)], const RouteOptions());
        } on RoutingException catch (e) {
          return e.failure;
        }
        throw TestFailure('no exception');
      }

      expect(
        await failureOf(400, {
          'error_code': 442,
          'error': 'No path could be found for input',
        }),
        RoutingFailure.noRoute,
      );
      expect(await failureOf(400, {'error_code': 171}), RoutingFailure.noRoute);
      expect(await failureOf(500, {'error_code': 1}), RoutingFailure.server);
      expect(await failureOf(429, {}), RoutingFailure.rateLimited);
      final offline = ValhallaRoutingProvider(
        MockClient((_) async => throw http.ClientException('no network')),
        'https://x',
      );
      await expectLater(
        offline.route(const [
          GeoPoint(0, 0),
          GeoPoint(1, 1),
        ], const RouteOptions()),
        throwsA(
          isA<RoutingException>().having(
            (e) => e.failure,
            'failure',
            RoutingFailure.offline,
          ),
        ),
      );
    });
  });

  group('GOTI routing (Edge Function)', () {
    test('request and normalised response', () {
      final body = GotiRoutingProvider.requestBody(
        const [GeoPoint(23.78, 90.41), GeoPoint(23.79, 90.415)],
        const RouteOptions(
          profile: RouteProfile.electric,
          preferQuietRoads: false,
        ),
      );
      expect(body['waypoints'], [
        [90.41, 23.78],
        [90.415, 23.79],
      ], reason: '[lon, lat]');
      expect(body['profile'], 'cycling-electric');
      expect(body['prefer_quiet'], false);

      final r = GotiRoutingProvider.parse({
        'provider': 'openrouteservice',
        'distance_m': 2345.6,
        'ascent_m': 12.4,
        'descent_m': 3.1,
        'duration_s': 512.3,
        'coordinates': [
          [90.41, 23.78, 9.5],
          [90.412, 23.781, 12.0],
          [90.415, 23.783, 18.9],
        ],
      });
      expect(r.points.first, const GeoPoint(23.78, 90.41, 9.5));
      expect(r.ascentM, 12.4);
      expect(r.elevation, hasLength(3));
      expect(r.elevation.last.distanceM, greaterThan(0));
    });

    test('computes climb when the engine sends none, rejects empty lines', () {
      final r = GotiRoutingProvider.parse({
        'distance_m': 100,
        'coordinates': [
          [0, 0, 10],
          [0, 0.001, 20],
        ],
      });
      expect(r.ascentM, 10);
      expect(
        () => GotiRoutingProvider.parse({'distance_m': 0, 'coordinates': []}),
        throwsA(isA<RoutingException>()),
      );
    });

    test('without a server or account it says so', () async {
      await expectLater(
        GotiRoutingProvider(
          null,
          isSignedIn: () => true,
        ).route(const [GeoPoint(0, 0), GeoPoint(1, 1)], const RouteOptions()),
        throwsA(
          isA<RoutingException>().having(
            (e) => e.failure,
            'f',
            RoutingFailure.notConfigured,
          ),
        ),
      );
    });
  });

  group('GPX routes', () {
    test('reads rte, or trk without times', () {
      final rte = parseGpxRoute(
        '''<gpx xmlns="http://www.topografix.com/GPX/1/1"><rte><name>Lake</name>
        <rtept lat="23.78" lon="90.41"><ele>8</ele></rtept><rtept lat="23.79" lon="90.42"/>
        <rtept lat="95" lon="1"/></rte></gpx>''',
      );
      expect(rte.name, 'Lake');
      expect(rte.points, hasLength(2));
      expect(rte.skippedPoints, 1);
      final trk = parseGpxRoute('''<gpx><trk><trkseg><trkpt lat="1" lon="1"/><trkpt lat="1" lon="1.1"/></trkseg>
        <trkseg><trkpt lat="1" lon="1.2"/></trkseg></trk></gpx>''');
      expect(trk.points, hasLength(3));
      expect(trk.hasElevation, isFalse);
      expect(() => parseGpxRoute('<gpx/>'), throwsA(isA<GpxImportException>()));
    });

    test('write → read keeps the line', () {
      final pts = [
        const GpxPoint(latitude: 23.78, longitude: 90.41, elevation: 8),
        const GpxPoint(latitude: 23.79, longitude: 90.42, elevation: 12.5),
      ];
      final back = parseGpxRoute(writeGpxRoute(name: 'A & B', points: pts));
      expect(back.name, 'A & B');
      expect(back.points.map((p) => (p.latitude, p.longitude, p.elevation)), [
        (23.78, 90.41, 8.0),
        (23.79, 90.42, 12.5),
      ]);
    });
  });
}
