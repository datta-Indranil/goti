import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/app_info.dart';
import 'package:goti/core/config/app_config.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/features/explore/application/explore_providers.dart';
import 'package:goti/gps/data/location_source.dart';
import 'package:goti/routing/application/place_search.dart';
import 'package:goti/routing/data/photon_geocoder.dart';
import 'package:goti/routing/data/valhalla_provider.dart';
import 'package:goti/routing/domain/places.dart';
import 'package:goti/routing/domain/route_models.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/fake_location_source.dart';

/// Photon's answer for "dhanmondi" near Dhaka, trimmed to what GOTI reads.
const photonAnswer = '''
{"type":"FeatureCollection","features":[
 {"type":"Feature","geometry":{"type":"Point","coordinates":[90.3760,23.7465]},
  "properties":{"osm_key":"natural","osm_value":"water","name":"Dhanmondi Lake",
   "district":"Dhanmondi","city":"Dhaka","state":"Dhaka Division","country":"Bangladesh"}},
 {"type":"Feature","geometry":{"type":"Point","coordinates":[90.3761,23.7466]},
  "properties":{"osm_key":"natural","osm_value":"water","name":"Dhanmondi Lake",
   "district":"Dhanmondi","city":"Dhaka","state":"Dhaka Division","country":"Bangladesh"}},
 {"type":"Feature","geometry":{"type":"Point","coordinates":[90.3742,23.7461]},
  "properties":{"osm_key":"place","osm_value":"suburb","name":"Dhanmondi",
   "city":"Dhaka","state":"Dhaka Division","country":"Bangladesh"}},
 {"type":"Feature","geometry":{"type":"Point","coordinates":[90.3700,23.7500]},
  "properties":{"osm_key":"highway","osm_value":"residential",
   "street":"Road 27","housenumber":"12","city":"Dhaka","country":"Bangladesh"}},
 {"type":"Feature","geometry":{"type":"Point","coordinates":[90.1,23.1]},
  "properties":{"osm_key":"amenity"}},
 {"type":"Feature","geometry":{"type":"LineString"},"properties":{"name":"Broken"}}
]}''';

class _CountingGeocoder implements Geocoder {
  final calls = <(String, GeoPoint?)>[];
  Object? failWith;

  @override
  Future<List<Place>> search(
    String query, {
    GeoPoint? near,
    int limit = 8,
  }) async {
    calls.add((query, near));
    if (failWith != null) throw failWith!;
    return [Place(name: 'Result for $query', point: const GeoPoint(1, 2))];
  }
}

void main() {
  group('parseCoordinates', () {
    test('reads the formats people paste', () {
      const lake = GeoPoint(23.7465, 90.376);
      for (final s in [
        '23.7465, 90.376',
        '23.7465,90.376',
        '  23.7465   90.376 ',
        '23.7465; 90.376',
        '23.7465° N, 90.376° E',
        '23.7465N 90.376E',
        'N 23.7465 E 90.376',
        '23,7465 90,376',
      ]) {
        expect(parseCoordinates(s), lake, reason: s);
      }
      final dms = parseCoordinates('23°44\'47.4"N 90°22\'33.6"E')!;
      expect(dms.lat, closeTo(23.7465, 1e-6));
      expect(dms.lon, closeTo(90.376, 1e-6));
      expect(
        parseCoordinates('-33.8688, 151.2093'),
        const GeoPoint(-33.8688, 151.2093),
      );
      expect(
        parseCoordinates('33.8688 S, 151.2093 E'),
        const GeoPoint(-33.8688, 151.2093),
      );
      expect(parseCoordinates('40.7 N 74.0 W'), const GeoPoint(40.7, -74.0));
    });

    test('rejects names, half pairs and impossible values', () {
      for (final s in [
        '',
        'Dhanmondi 27',
        'Road 27, 12',
        '23.7465',
        '91, 90',
        '23, 181',
        '23°61\'N 90°00\'E',
        'abc, def',
      ]) {
        expect(parseCoordinates(s), isNull, reason: s);
      }
    });

    test('formats to five decimals (about a metre)', () {
      expect(
        formatCoordinates(const GeoPoint(23.7465, 90.376)),
        '23.74650, 90.37600',
      );
    });
  });

  group('PhotonGeocoder', () {
    test('asks for English names near the map, with GOTI identified', () async {
      late http.Request sent;
      final g = PhotonGeocoder(
        MockClient((r) async {
          sent = r;
          return http.Response(photonAnswer, 200);
        }),
        'https://photon.example/',
      );
      final places = await g.search(
        'dhanmondi',
        near: const GeoPoint(23.81034, 90.41252),
      );
      expect(
        sent.url.toString(),
        'https://photon.example/api?q=dhanmondi&limit=8&lang=en&lat=23.8103&lon=90.4125',
      );
      expect(sent.headers['User-Agent'], AppInfo.userAgent);
      expect(
        places,
        hasLength(3),
        reason: 'duplicate and broken features dropped',
      );
      expect(places[0].name, 'Dhanmondi Lake');
      expect(places[0].detail, 'Dhanmondi, Dhaka, Dhaka Division, Bangladesh');
      expect(places[0].point, const GeoPoint(23.7465, 90.376));
      expect(places[1].kind, PlaceKind.area);
      expect(places[2].name, 'Road 27 12');
      expect(places[2].kind, PlaceKind.street);
      expect(places[2].detail, 'Dhaka, Bangladesh');
    });

    test('Bengali names come back as sent (UTF-8)', () async {
      final g = PhotonGeocoder(
        MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(
              '{"features":[{"geometry":{"coordinates":[90.4,23.8]},'
              '"properties":{"name":"ধানমন্ডি লেক","country":"বাংলাদেশ"}}]}',
            ),
            200,
          ),
        ),
        'https://photon.example',
      );
      final p = (await g.search('ধানমন্ডি')).single;
      expect(p.name, 'ধানমন্ডি লেক');
      expect(p.detail, 'বাংলাদেশ');
    });

    test('failures become readable messages', () async {
      Future<String> messageFor(MockClient c) async {
        try {
          await PhotonGeocoder(c, 'https://photon.example').search('x y z');
          return 'no error';
        } on GeocodingException catch (e) {
          return e.message;
        }
      }

      expect(
        await messageFor(MockClient((_) async => http.Response('', 429))),
        contains('Too many searches'),
      );
      expect(
        await messageFor(MockClient((_) async => http.Response('', 503))),
        contains('503'),
      );
      expect(
        await messageFor(MockClient((_) async => http.Response('<html>', 200))),
        contains('unreadable'),
      );
      expect(
        await messageFor(
          MockClient((_) async => throw http.ClientException('x')),
        ),
        contains("can't be reached"),
      );
    });
  });

  group('PlaceSearch', () {
    late _CountingGeocoder geocoder;
    late ProviderContainer c;

    setUp(() {
      geocoder = _CountingGeocoder();
      c = ProviderContainer(
        overrides: [geocoderProvider.overrideWithValue(geocoder)],
      );
      c.listen(placeSearchProvider, (_, _) {});
    });
    tearDown(() => c.dispose());

    PlaceSearch search() => c.read(placeSearchProvider.notifier);
    PlaceSearchState state() => c.read(placeSearchProvider);

    test('waits for a pause in typing and sends only the last query', () {
      fakeAsync((async) {
        search()
          ..setQuery('dha')
          ..setQuery('dhan')
          ..setQuery('dhanm');
        expect(state().loading, isTrue);
        async.elapse(const Duration(milliseconds: 300));
        expect(geocoder.calls, isEmpty);
        async.elapse(PlaceSearch.debounce);
        async.flushMicrotasks();
        expect(geocoder.calls.map((c) => c.$1), ['dhanm']);
        expect(state().results.single.name, 'Result for dhanm');
        expect(state().loading, isFalse);
      });
    });

    test('short queries and coordinates send nothing', () {
      fakeAsync((async) {
        search().setQuery('dh');
        async.elapse(const Duration(seconds: 1));
        expect(state().results, isEmpty);
        expect(state().nothingFound, isFalse);
        search().setQuery('23.7465, 90.376');
        expect(state().results.single.kind, PlaceKind.coordinates);
        async.elapse(const Duration(seconds: 1));
        expect(geocoder.calls, isEmpty);
      });
    });

    test('remembers answers for the same area', () {
      fakeAsync((async) {
        const dhaka = GeoPoint(23.81, 90.41), nearby = GeoPoint(23.82, 90.42);
        search().setQuery('lake', near: dhaka);
        async.elapse(const Duration(seconds: 1));
        search().setQuery('Lake ', near: nearby);
        expect(state().results, isNotEmpty);
        async.elapse(const Duration(seconds: 1));
        expect(geocoder.calls, hasLength(1));
        search().setQuery('lake', near: const GeoPoint(22.35, 91.78));
        async.elapse(const Duration(seconds: 1));
        expect(geocoder.calls, hasLength(2), reason: 'Chattogram is elsewhere');
      });
    });

    test('an error is shown, and clearing drops a late answer', () {
      fakeAsync((async) {
        geocoder.failWith = const GeocodingException('Place search is down.');
        search().setQuery('lake');
        async.elapse(const Duration(seconds: 1));
        expect(state().error, 'Place search is down.');

        geocoder.failWith = null;
        search().setQuery('river');
        search().clear();
        async.elapse(const Duration(seconds: 1));
        expect(state().query, isEmpty);
        expect(state().results, isEmpty);
      });
    });

    test('without a geocoder, says so and still reads coordinates', () {
      final off = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(
              supabaseUrl: '',
              supabasePublishableKey: '',
              tileStyleUrl: 'https://tiles.example/style.json',
            ),
          ),
        ],
      );
      addTearDown(off.dispose);
      off.listen(placeSearchProvider, (_, _) {});
      off.read(placeSearchProvider.notifier).setQuery('dhanmondi');
      expect(
        off.read(placeSearchProvider).error,
        contains('off in this build'),
      );
      off.read(placeSearchProvider.notifier).setQuery('23.7, 90.4');
      expect(
        off.read(placeSearchProvider).results.single.point,
        const GeoPoint(23.7, 90.4),
      );
    });
  });

  group('currentPosition', () {
    test('waits for a good fix, or uses the best one in time', () async {
      final source = FakeLocationSource();
      final f = currentPosition(source, timeout: const Duration(seconds: 5));
      await pumpEventQueue();
      source
        ..emit(
          const GpsFix(
            timestampMs: 0,
            latitude: 1,
            longitude: 1,
            horizontalAccuracy: 80,
          ),
        )
        ..emit(
          const GpsFix(
            timestampMs: 1,
            latitude: 2,
            longitude: 2,
            horizontalAccuracy: 12,
          ),
        );
      final r = await f;
      expect(r.point, const GeoPoint(2, 2));
      expect(r.accuracyM, 12);

      fakeAsync((async) {
        final s = FakeLocationSource();
        CurrentPosition? got;
        currentPosition(
          s,
          timeout: const Duration(seconds: 5),
        ).then((v) => got = v);
        async.flushMicrotasks();
        s.emit(
          const GpsFix(
            timestampMs: 0,
            latitude: 3,
            longitude: 3,
            horizontalAccuracy: 90,
          ),
        );
        async.elapse(const Duration(seconds: 6));
        expect(got!.point, const GeoPoint(3, 3), reason: 'best seen');
      });
    });

    test('reports why when there is no position', () async {
      final denied = await currentPosition(
        FakeLocationSource(access: LocationAccess.deniedForever),
      );
      expect(denied.point, isNull);
      expect(denied.access, LocationAccess.deniedForever);

      fakeAsync((async) {
        CurrentPosition? got;
        currentPosition(
          FakeLocationSource(),
          timeout: const Duration(seconds: 2),
        ).then((v) => got = v);
        async.elapse(const Duration(seconds: 3));
        expect(got!.timedOut, isTrue);
      });
    });
  });

  group('Valhalla politeness', () {
    test('identifies GOTI and spaces requests a second apart', () {
      fakeAsync((async) {
        final sentAt = <Duration>[];
        final agents = <String?>[];
        final start = async.elapsed;
        final v = ValhallaRoutingProvider(
          MockClient((r) async {
            sentAt.add(async.elapsed - start);
            agents.add(r.headers['User-Agent']);
            return http.Response('{"error_code":442}', 400);
          }),
          ValhallaRoutingProvider.fossgisUrl,
        );
        for (var i = 0; i < 3; i++) {
          v
              .route(const [
                GeoPoint(1, 1),
                GeoPoint(2, 2),
              ], const RouteOptions())
              .catchError(
                (_) =>
                    const RoutingResult(points: [], distanceM: 0, provider: ''),
              );
        }
        async.elapse(const Duration(seconds: 3));
        expect(sentAt, [
          Duration.zero,
          const Duration(seconds: 1),
          const Duration(seconds: 2),
        ]);
        expect(agents, everyElement(AppInfo.userAgent));
        expect(v.name, 'Valhalla (FOSSGIS)');
      });
    });
  });
}
