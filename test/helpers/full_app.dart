// The whole app, seeded with rides from the GPS fixtures, for screenshot
// renders and quality sweeps. Native maps are replaced by stand-ins.
import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/app.dart';
import 'package:goti/community/application/community_providers.dart';
import 'package:goti/community/domain/community_models.dart';
import 'package:goti/core/config/app_config.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/core/design/tokens.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/core/router/app_router.dart';
import 'package:goti/features/auth/application/auth_providers.dart';
import 'package:goti/features/auth/data/auth_repository.dart' show AuthSnapshot;
import 'package:goti/features/explore/presentation/goti_map.dart';
import 'package:goti/features/record/presentation/route_map.dart';
import 'package:goti/routing/application/route_planner.dart';
import 'package:goti/routing/data/routes_repository.dart';
import 'package:goti/gps/application/recorder_controller.dart';
import 'package:goti/routing/domain/route_models.dart' show GeoPoint;
import 'package:material_ui/material_ui.dart';

import 'fake_community.dart';
import 'fake_location_source.dart';
import 'fixture_rides.dart';
import 'test_database.dart';

/// Id of the seeded saved route (for '/route/ROUTE').
String fullAppRouteId = '';

/// The clock of the seeded app.
final fullAppNow = DateTime.utc(2026, 12, 13, 15);

/// Real Inter and Material icon fonts, so rendered text has real metrics.
Future<void> loadRealFonts() async {
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      loader.addFont(
        Future.value(ByteData.sublistView(File(f).readAsBytesSync())),
      );
    }
    await loader.load();
  }

  await family('Inter', [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold'])
      'assets/fonts/Inter-$w.ttf',
  ]);
  // flutter_tester lives in <flutter>/bin/cache/artifacts/engine/<platform>/.
  final flutterRoot =
      Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable)
          .parent
          .parent
          .parent
          .parent
          .parent
          .parent
          .path;
  await family('MaterialIcons', [
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
}

/// Seeds a guest-mode database with rides recorded from the GPS fixtures.
/// With [guest] false, onboarding is done but no way in is chosen yet, so
/// the app opens on Sign in.
Future<AppDatabase> seedFullApp({
  bool withRides = true,
  bool guest = true,
}) async {
  final db = openTestDatabase();
  await db
      .update(db.localSettings)
      .write(
        LocalSettingsCompanion(
          onboardingCompleted: const Value(true),
          guestMode: Value(guest),
        ),
      );
  if (!withRides) return db;
  final rides = [
    (
      'hilly',
      'Hill repeats',
      fullAppNow.subtract(const Duration(days: 1, hours: 3)),
    ),
    (
      'city_stop_start',
      'Commute to office',
      fullAppNow.subtract(const Duration(days: 2, hours: 7)),
    ),
    (
      'rough_doppler_winding',
      'Evening loop',
      fullAppNow.subtract(const Duration(days: 4, hours: 2)),
    ),
    ('tunnel_gap', 'Long ride', fullAppNow.subtract(const Duration(days: 9))),
    (
      'paused_walk',
      'Coffee stop',
      fullAppNow.subtract(const Duration(days: 16)),
    ),
  ];
  var i = 0;
  for (final (fixture, title, start) in rides) {
    await FixtureRide.load(fixture)
        .recordInto(db, id: 'ride-${i++}', start: start, title: title);
  }
  final routes = RoutesRepository(db, clock: () => fullAppNow);
  fullAppRouteId = await routes.saveFromActivity('ride-0', userId: null);
  await routes.saveFromActivity('ride-3', userId: null);
  return db;
}

/// Sample riders for the community screens. Their lines are the seeded
/// fixture rides with both ends cut off, as the server shares them.
Future<FakeCommunity> seedCommunity(AppDatabase db) async {
  Future<SharedLine> lineOf(String rideId) async {
    final pts =
        await (db.select(db.processedPoints)
              ..where((t) => t.activityId.equals(rideId))
              ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
            .get();
    final cut = pts.length ~/ 8;
    return SharedLine([
      [
        for (final p in pts.sublist(cut, pts.length - cut))
          GeoPoint(p.latitude, p.longitude),
      ],
    ]);
  }

  const nusrat = Person(
    id: 'nusrat',
    displayName: 'Nusrat Jahan',
    username: 'nusrat_rides',
    city: 'Dhaka',
  );
  const arif = Person(id: 'arif', displayName: 'Arif Rahman', username: 'arif');
  const mitu = Person(id: 'mitu', displayName: 'Mitu Akter', username: 'mitu');
  final f = FakeCommunity()
    ..addPerson(nusrat, bio: 'Weekend climber. Early mornings by the river.')
    ..addPerson(arif)
    ..addPerson(mitu)
    ..approvesFollowers.add('mitu')
    ..follows[('me', 'nusrat')] = FollowState.accepted
    ..follows[('me', 'arif')] = FollowState.accepted
    ..follows[('nusrat', 'me')] = FollowState.accepted
    ..follows[('mitu', 'me')] = FollowState.pending;
  f.addCard(
    card(
      'c1',
      nusrat,
      start: fullAppNow.subtract(const Duration(hours: 5)),
      title: 'Sunrise hill repeats',
      distanceM: 18420,
    ),
    line: await lineOf('ride-0'),
  );
  f.addCard(
    card(
      'c2',
      arif,
      start: fullAppNow.subtract(const Duration(days: 1, hours: 2)),
      title: 'Evening loop',
      visibility: 'followers',
      distanceM: 26310,
    ),
    line: await lineOf('ride-2'),
  );
  f.addCard(
    card(
      'c3',
      nusrat,
      start: fullAppNow.subtract(const Duration(days: 3)),
      title: 'Long Sunday ride',
      distanceM: 64250,
    ),
    line: await lineOf('ride-3'),
  );
  f.likes.addAll({('c1', 'arif'), ('c1', 'me'), ('c2', 'nusrat')});
  f.commentsBy['c1'] = [
    Comment(
      id: 'k1',
      activityId: 'c1',
      author: arif,
      body: 'Those climbs look brutal. Nice pace!',
      createdAt: fullAppNow.subtract(const Duration(hours: 3)),
    ),
  ];
  f.notes.addAll([
    AppNotification(
      id: 'n1',
      type: NotificationType.followRequest,
      createdAt: fullAppNow.subtract(const Duration(minutes: 40)),
      actor: mitu,
      requestPending: true,
    ),
    AppNotification(
      id: 'n2',
      type: NotificationType.comment,
      createdAt: fullAppNow.subtract(const Duration(hours: 2)),
      actor: nusrat,
      activityId: 'ride-0',
      activityTitle: 'Hill repeats',
      commentExcerpt: 'See you on Saturday?',
    ),
    AppNotification(
      id: 'n3',
      type: NotificationType.like,
      createdAt: fullAppNow.subtract(const Duration(hours: 6)),
      readAt: fullAppNow,
      actor: arif,
      activityId: 'ride-0',
      activityTitle: 'Hill repeats',
    ),
  ]);
  // A zone where the first ride's shared line begins, as a home might be.
  final first = (await lineOf('ride-0')).parts.first.first;
  f.zones.add(
    PrivacyZone(
      id: 'z1',
      label: 'Home',
      latitude: first.lat,
      longitude: first.lon,
      radiusM: 300,
    ),
  );
  return f;
}

Widget specStandIn(MapSpec spec) => mapStandIn(
  route: [
    for (final l in [...spec.lines, ...spec.dashedLines])
      for (final p in l) (lat: p.lat, lon: p.lon),
  ],
);

Widget mapStandIn({
  required List<RoutePoint> route,
  RoutePoint? position,
  bool follow = false,
}) => Stack(
  children: [
    Positioned.fill(child: CustomPaint(painter: _RoutePainter(route))),
    const Positioned(
      left: 8,
      bottom: 6,
      child: Text(
        'Test stand-in: map tiles are not rendered in tests',
        style: TextStyle(fontSize: 10, color: GotiColors.textSecondary),
      ),
    ),
  ],
);

class _RoutePainter extends CustomPainter {
  _RoutePainter(this.route);
  final List<RoutePoint> route;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF1B1E22),
    );
    if (route.length < 2) return;
    var minLat = route.first.lat, maxLat = minLat;
    var minLon = route.first.lon, maxLon = minLon;
    for (final p in route) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    final w = (maxLon - minLon).abs() < 1e-9 ? 1e-9 : maxLon - minLon;
    final h = (maxLat - minLat).abs() < 1e-9 ? 1e-9 : maxLat - minLat;
    final scale =
        0.8 *
        (size.width / w < size.height / h ? size.width / w : size.height / h);
    final dx = (size.width - w * scale) / 2;
    final dy = (size.height - h * scale) / 2;
    final path = Path();
    for (var i = 0; i < route.length; i++) {
      final o = Offset(
        dx + (route[i].lon - minLon) * scale,
        size.height - dy - (route[i].lat - minLat) * scale,
      );
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = GotiColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_RoutePainter old) => old.route != route;
}

/// Boots the whole app (guest mode, seeded rides; with [community], signed in
/// against a fake community server) at [location] on a [size] screen.
Future<ProviderContainer> pumpFullApp(
  WidgetTester tester, {
  required String location,
  required Size size,
  double ratio = 2,
  bool withRides = true,
  bool guest = true,
  bool community = false,
  Key? boundaryKey,
  Future<void> Function(WidgetTester, ProviderContainer)? before,
}) async {
  tester.view.physicalSize = size * ratio;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);

  final db = (await tester.runAsync(
    () => seedFullApp(withRides: withRides, guest: guest),
  ))!;
  addTearDown(db.close);
  final fake = community
      ? await tester.runAsync(() => seedCommunity(db))
      : null;
  final container = ProviderContainer(
    overrides: [
      appConfigProvider.overrideWithValue(
        const AppConfig(
          supabaseUrl: '',
          supabasePublishableKey: '',
          tileStyleUrl: '',
        ),
      ),
      databaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => fullAppNow),
      locationSourceProvider.overrideWithValue(FakeLocationSource()),
      recorderTickerEnabledProvider.overrideWithValue(false),
      routeMapBuilderProvider.overrideWithValue(mapStandIn),
      mapBuilderProvider.overrideWithValue(specStandIn),
      routingProviderProvider.overrideWithValue(null),
      if (fake != null) ...[
        communityRemoteProvider.overrideWithValue(fake),
        authStateProvider.overrideWith(
          (ref) => Stream.value(
            const AuthSnapshot(userId: 'me', email: 'me@example.com'),
          ),
        ),
      ],
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(key: boundaryKey, child: const GotiApp()),
    ),
  );
  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  await settle();
  container
      .read(routerProvider)
      .go(location.replaceAll('ROUTE', fullAppRouteId));
  await settle();
  if (before != null) {
    await before(tester, container);
    await settle();
  }

  return container;
}
