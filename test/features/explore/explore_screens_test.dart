import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/core/design/theme.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/features/auth/application/auth_providers.dart';
import 'package:goti/features/explore/data/offline_maps.dart';
import 'package:goti/features/explore/presentation/explore_screen.dart';
import 'package:goti/features/explore/presentation/goti_map.dart';
import 'package:goti/features/explore/presentation/route_detail_screen.dart';
import 'package:goti/features/explore/presentation/route_planner_screen.dart';
import 'package:goti/features/settings/application/settings_providers.dart';
import 'package:goti/features/settings/domain/user_preferences.dart';
import 'package:goti/files/file_exporter.dart';
import 'package:goti/files/gpx.dart';
import 'package:goti/gps/application/recorder_controller.dart';
import 'package:goti/gps/data/location_source.dart';
import 'package:goti/routing/application/place_search.dart';
import 'package:goti/routing/application/route_planner.dart';
import 'package:goti/routing/data/routes_repository.dart';
import 'package:goti/routing/domain/places.dart';
import 'package:goti/routing/domain/route_math.dart';
import 'package:goti/routing/domain/route_models.dart';
import 'package:goti/sync/sync_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_location_source.dart';
import '../../helpers/map_stand_in.dart';
import '../../helpers/test_database.dart';
import '../data/data_screen_test.dart' show FakeExporter;

/// Routes each gap instantly with a three-point line and 10 m of climb.
class FakeGeocoder implements Geocoder {
  final queries = <String>[];
  GeoPoint? lastNear;

  @override
  Future<List<Place>> search(
    String query, {
    GeoPoint? near,
    int limit = 8,
  }) async {
    queries.add(query);
    lastNear = near;
    return const [
      Place(
        name: 'Dhanmondi Lake',
        detail: 'Dhanmondi, Dhaka, Bangladesh',
        point: GeoPoint(23.746, 90.376),
      ),
    ];
  }
}

class InstantEngine implements RoutingProvider {
  RoutingFailure? failWith;

  @override
  String get name => 'test engine';

  @override
  Future<RoutingResult> route(List<GeoPoint> w, RouteOptions o) async {
    if (failWith != null) throw RoutingException(failWith!);
    final mid = GeoPoint(
      (w[0].lat + w[1].lat) / 2,
      (w[0].lon + w[1].lon) / 2 + 0.001,
      20,
    );
    final pts = [
      GeoPoint(w[0].lat, w[0].lon, 10),
      mid,
      GeoPoint(w[1].lat, w[1].lon, 20),
    ];
    return RoutingResult(
      points: pts,
      distanceM: lineLengthM(pts),
      ascentM: 10,
      descentM: 0,
      durationS: 300,
      elevation: elevationAlong(pts),
      provider: 'test engine',
    );
  }
}

class FakeOfflineMaps implements OfflineMaps {
  FakeOfflineMaps({this.downloadsAllowed = true});

  @override
  final bool downloadsAllowed;
  @override
  bool get platformSupported => true;
  final deleted = <int>[];

  @override
  Future<void> clearCache() async {}

  @override
  Stream<OfflineProgress> downloadRoute({
    required String routeId,
    required List<GeoPoint> line,
  }) => Stream.fromIterable(const [
    OfflineProgress(regionId: 7, fraction: 0.5),
    OfflineProgress(regionId: 7, fraction: 1, done: true),
  ]);

  @override
  Future<void> deleteRegion(int regionId) async => deleted.add(regionId);
}

void main() {
  late AppDatabase db;
  late MapStandIn map;
  late InstantEngine engine;
  late FakeGeocoder geocoder;
  late FakeExporter exporter;
  late FakeLocationSource location;
  late FakeOfflineMaps offline;

  setUp(() {
    db = openTestDatabase();
    map = MapStandIn(
      const [
        GeoPoint(23.780, 90.410),
        GeoPoint(23.790, 90.410),
        GeoPoint(23.790, 90.425),
      ],
      const [GeoPoint(23.770, 90.400), GeoPoint(23.775, 90.405)],
    );
    geocoder = FakeGeocoder();
    engine = InstantEngine();
    exporter = FakeExporter();
    location = FakeLocationSource();
    offline = FakeOfflineMaps();
  });
  tearDown(() => db.close());

  Widget app(String initial, {List<Override> extra = const []}) {
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: '/explore',
          builder: (_, _) => const ExploreScreen(),
          routes: [
            GoRoute(
              path: 'plan',
              builder: (_, _) => const RoutePlannerScreen(),
            ),
            GoRoute(
              path: 'routes',
              builder: (_, _) => const SavedRoutesScreen(),
            ),
          ],
        ),
        GoRoute(
          path: '/route/:id',
          builder: (_, s) =>
              RouteDetailScreen(routeId: s.pathParameters['id']!),
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        currentUserIdProvider.overrideWithValue(null),
        syncRemoteProvider.overrideWithValue(null),
        routingProviderProvider.overrideWithValue(engine),
        geocoderProvider.overrideWithValue(geocoder),
        mapBuilderProvider.overrideWithValue(map.build),
        fileExporterProvider.overrideWithValue(exporter),
        locationSourceProvider.overrideWithValue(location),
        offlineMapsProvider.overrideWithValue(offline),
        preferencesProvider.overrideWith(
          (ref) =>
              Stream.value(const UserPreferences(onboardingCompleted: true)),
        ),
        ...extra,
      ],
      child: MaterialApp.router(
        theme: buildGotiTheme(),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: router,
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('plan by tapping, then save and open the route', (tester) async {
    useSurfaceTall(tester);
    await tester.pumpWidget(app('/explore/plan'));
    await settle(tester);
    expect(
      find.textContaining('Search for a place, tap the map'),
      findsOneWidget,
    );
    expect(find.text('Save route'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save route'))
          .onPressed,
      isNull,
    );

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Tap map'));
      await settle(tester);
    }
    expect(find.text('map: 2 lines, 0 dashed, 3 markers'), findsOneWidget);
    expect(find.textContaining('Routed by test engine'), findsOneWidget);
    expect(find.text('20 m'), findsOneWidget, reason: 'climb of two legs');

    await tester.tap(find.text('Save route'));
    await settle(tester);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Save'))
          .onPressed,
      isNull,
      reason: 'no saving without a name',
    );
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Office loop',
    );
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);

    expect(find.byType(RouteDetailScreen), findsOneWidget);
    expect(find.text('Office loop'), findsOneWidget);
    final saved = await tester.runAsync(
      () => db.select(db.savedRoutes).getSingle(),
    );
    expect(saved!.routedBy, 'test engine');
    expect(
      find.textContaining('Save the map along this route'),
      findsOneWidget,
    );

    await tester.tap(find.text('Save map'));
    await settle(tester);
    expect(find.textContaining('saved for offline use'), findsOneWidget);
    expect(
      (await tester.runAsync(() => db.select(db.savedRoutes).getSingle()))!
          .offlineRegionId,
      7,
    );
    await finish(tester);
  });

  testWidgets('a failed gap is reported, never drawn straight silently', (
    tester,
  ) async {
    useSurfaceTall(tester);
    engine.failWith = RoutingFailure.offline;
    await tester.pumpWidget(app('/explore/plan'));
    await settle(tester);
    await tester.tap(find.text('Tap map'));
    await tester.tap(find.text('Tap map'));
    await settle(tester);
    expect(find.text("The routing service can't be reached."), findsOneWidget);
    expect(find.text('map: 0 lines, 0 dashed, 2 markers'), findsOneWidget);

    await tester.tap(find.text('Use a straight line there'));
    await settle(tester);
    expect(find.text('map: 0 lines, 1 dashed, 2 markers'), findsOneWidget);
    expect(
      find.textContaining('Straight lines — not a routed path'),
      findsOneWidget,
    );
    expect(
      find.text('Unrated'),
      findsOneWidget,
      reason: 'no climb data, no rating',
    );
    await finish(tester);
  });

  testWidgets('search a place or coordinates, then place, move and remove '
      'points exactly', (tester) async {
    useSurfaceTall(tester);
    await tester.pumpWidget(app('/explore/plan'));
    await settle(tester);
    final search = find.byType(TextField).first;

    // A name: results appear after a pause in typing, nearest the map first.
    await tester.tap(search);
    await tester.pump();
    expect(find.text('Your location'), findsOneWidget);
    await tester.enterText(search, 'dhanmondi');
    await tester.pump(const Duration(milliseconds: 100));
    expect(geocoder.queries, isEmpty, reason: 'waits for a pause in typing');
    await tester.pump(PlaceSearch.debounce);
    await settle(tester);
    expect(geocoder.queries, ['dhanmondi']);
    expect(geocoder.lastNear, isNotNull, reason: 'ranked near the map');
    expect(find.text('Dhanmondi, Dhaka, Bangladesh'), findsOneWidget);
    expect(find.textContaining('Search by Photon'), findsOneWidget);
    await tester.tap(find.text('Dhanmondi Lake'));
    await settle(tester);
    expect(find.text('map: 0 lines, 0 dashed, 1 markers'), findsOneWidget);
    expect(find.text('fit: 23.746,90.376'), findsOneWidget);
    expect(find.text('Dhanmondi Lake'), findsOneWidget, reason: 'point list');
    expect(find.text('Start'), findsOneWidget);

    // Coordinates are read on the device, no search request.
    await tester.tap(search);
    await tester.enterText(search, '23.79, 90.41');
    await tester.pump();
    expect(find.text('23.79000, 90.41000'), findsOneWidget);
    await tester.tap(find.text('23.79000, 90.41000'));
    await settle(tester);
    expect(geocoder.queries, ['dhanmondi']);
    expect(find.text('map: 1 lines, 0 dashed, 2 markers'), findsOneWidget);
    expect(find.text('Finish'), findsOneWidget);

    // Exactly under the cross-hair: taps can't add stray points meanwhile.
    await tester.tap(find.byTooltip('Place a point exactly'));
    await tester.pump();
    expect(find.text('Add point here'), findsOneWidget);
    expect(find.text('Tap map'), findsNothing);
    await tester.tap(find.text('Pan map'));
    await tester.tap(find.text('Add point here'));
    await settle(tester);
    expect(find.text('map: 2 lines, 0 dashed, 3 markers'), findsOneWidget);
    expect(find.text('23.77000, 90.40000'), findsOneWidget);

    // Move the middle point: the camera goes to it, both legs are redone.
    await tester.tap(find.byTooltip('Move point 2'));
    await tester.pump();
    expect(find.text('fit: 23.79,90.41'), findsOneWidget);
    await tester.tap(find.text('Pan map'));
    await tester.tap(find.text('Move point 2 here'));
    await settle(tester);
    expect(find.text('23.79000, 90.41000'), findsNothing);
    expect(find.text('23.77500, 90.40500'), findsOneWidget);
    expect(find.text('map: 2 lines, 0 dashed, 3 markers'), findsOneWidget);

    // Remove the start: the next point becomes the start.
    await tester.tap(find.byTooltip('Remove point 1'));
    await settle(tester);
    expect(find.text('Dhanmondi Lake'), findsNothing);
    expect(find.text('map: 1 lines, 0 dashed, 2 markers'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('start from my location after a tap, or explain why not', (
    tester,
  ) async {
    useSurfaceTall(tester);
    await tester.pumpWidget(app('/explore/plan'));
    await settle(tester);
    expect(location.previewListens, 0, reason: 'nothing before the user asks');

    await tester.tap(find.text('Start from my location'));
    await tester.pump();
    expect(find.text('Finding your position…'), findsOneWidget);
    await settle(tester);
    location.emit(
      const GpsFix(
        timestampMs: 0,
        latitude: 23.81,
        longitude: 90.41,
        horizontalAccuracy: 8,
      ),
    );
    await settle(tester);
    expect(find.text('My location'), findsOneWidget);
    expect(find.text('map: 0 lines, 0 dashed, 1 markers'), findsOneWidget);
    expect(find.text('fit: 23.81,90.41'), findsOneWidget);

    await tester.tap(find.byTooltip('Start over'));
    await settle(tester);
    location.access = LocationAccess.denied;
    await tester.tap(find.text('Start from my location'));
    await settle(tester);
    expect(find.text('Location permission was declined.'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('my position needs a tap and an explanation first', (
    tester,
  ) async {
    useSurfaceTall(tester);
    await tester.pumpWidget(app('/explore'));
    await settle(tester);
    expect(location.previewListens, 0, reason: 'nothing before the user asks');
    expect(find.text('map: 0 lines, 0 dashed, 0 markers'), findsOneWidget);

    await tester.tap(find.byTooltip('Show my position'));
    await settle(tester);
    expect(find.text('Show your position on the map?'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await settle(tester);
    expect(location.previewListens, 0);

    await tester.tap(find.byTooltip('Show my position'));
    await settle(tester);
    await tester.tap(find.text('Show my position'));
    await settle(tester);
    expect(
      find.text('map: 0 lines, 0 dashed, 0 markers, my location'),
      findsOneWidget,
    );

    location.access = LocationAccess.denied;
    await tester.tap(find.byTooltip('Hide my position'));
    await settle(tester);
    await tester.tap(find.byTooltip('Show my position'));
    await settle(tester);
    await tester.tap(find.text('Show my position'));
    await settle(tester);
    expect(find.text('Location permission was declined.'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('import a GPX route, export it again, delete it', (tester) async {
    useSurfaceTall(tester);
    exporter.toPick = PickedText(
      'lake.gpx',
      writeGpxRoute(
        name: 'Lake loop',
        points: const [
          GpxPoint(latitude: 23.78, longitude: 90.41, elevation: 5),
          GpxPoint(latitude: 23.79, longitude: 90.41, elevation: 25),
          GpxPoint(latitude: 23.79, longitude: 90.42, elevation: 15),
        ],
      ),
    );
    await tester.pumpWidget(app('/explore/routes'));
    await settle(tester);
    expect(find.text('No saved routes yet'), findsOneWidget);

    await tester.tap(find.byTooltip('Import a GPX route'));
    await settle(tester);
    expect(find.byType(RouteDetailScreen), findsOneWidget);
    expect(find.text('Lake loop'), findsWidgets);
    expect(
      find.textContaining('Imported GPX'),
      findsWidgets,
      reason: 'page and list',
    );
    expect(find.text('ELEVATION (M)'), findsOneWidget);

    await tester.tap(find.byTooltip('Export GPX'));
    await settle(tester);
    final back = parseGpxRoute(
      String.fromCharCodes(exporter.exported['lake-loop.gpx']!),
    );
    expect(back.points, hasLength(3));

    await tester.tap(find.byTooltip('Delete route'));
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(
      await tester.runAsync(() => db.select(db.savedRoutes).get()),
      isEmpty,
    );
    await finish(tester);
  });

  testWidgets('without download permission, the offline section explains', (
    tester,
  ) async {
    useSurfaceTall(tester);
    offline = FakeOfflineMaps(downloadsAllowed: false);
    final id = await tester.runAsync(
      () => RoutesRepository(db).save(
        const RouteDraft(
          name: 'Short',
          points: [GeoPoint(23.78, 90.41), GeoPoint(23.79, 90.41)],
          distanceM: 1100,
          source: 'planned',
          routedBy: 'test engine',
        ),
        userId: null,
      ),
    );
    await tester.pumpWidget(app('/route/$id'));
    await settle(tester);
    expect(
      find.textContaining('needs a tile provider that allows downloads'),
      findsOneWidget,
    );
    expect(
      find.text('Save map'),
      findsNothing,
      reason: 'no button that cannot work',
    );
    await finish(tester);
  });
}

void useSurfaceTall(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
