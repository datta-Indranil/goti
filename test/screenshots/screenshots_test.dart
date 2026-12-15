// Renders GOTI's screens to PNG with the real Inter and Material icon fonts so
// the UI can be reviewed without a device. Skipped unless requested:
//
//   GOTI_SCREENSHOTS=1 flutter test test/screenshots
//
// Output: build/screenshots/*.png. The map area is a test stand-in (native
// MapLibre can't run under `flutter test`); it draws the real recorded route
// on a plain background and says so.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/app.dart';
import 'package:goti/core/config/app_config.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/core/design/tokens.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/core/router/app_router.dart';
import 'package:goti/features/explore/presentation/goti_map.dart';
import 'package:goti/features/record/presentation/route_map.dart';
import 'package:goti/routing/application/route_planner.dart';
import 'package:goti/routing/data/routes_repository.dart';
import 'package:goti/gps/application/recorder_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_location_source.dart';
import '../helpers/fixture_rides.dart';
import '../helpers/test_database.dart';

final _enabled = Platform.environment['GOTI_SCREENSHOTS'] == '1';
String _routeId = '';
final _now = DateTime.utc(2026, 12, 13, 15);

Future<void> _loadFonts() async {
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
Future<AppDatabase> _seed({bool withRides = true}) async {
  final db = openTestDatabase();
  await db
      .update(db.localSettings)
      .write(
        const LocalSettingsCompanion(
          onboardingCompleted: Value(true),
          guestMode: Value(true),
        ),
      );
  if (!withRides) return db;
  final rides = [
    ('hilly', 'Hill repeats', _now.subtract(const Duration(days: 1, hours: 3))),
    (
      'city_stop_start',
      'Commute to office',
      _now.subtract(const Duration(days: 2, hours: 7)),
    ),
    (
      'rough_doppler_winding',
      'Evening loop',
      _now.subtract(const Duration(days: 4, hours: 2)),
    ),
    ('tunnel_gap', 'Long ride', _now.subtract(const Duration(days: 9))),
    ('paused_walk', 'Coffee stop', _now.subtract(const Duration(days: 16))),
  ];
  var i = 0;
  for (final (fixture, title, start) in rides) {
    await FixtureRide.load(fixture)
        .recordInto(db, id: 'ride-${i++}', start: start, title: title);
  }
  final routes = RoutesRepository(db, clock: () => _now);
  _routeId = await routes.saveFromActivity('ride-0', userId: null);
  await routes.saveFromActivity('ride-3', userId: null);
  return db;
}

Widget _specStandIn(MapSpec spec) => _mapStandIn(
  route: [
    for (final l in [...spec.lines, ...spec.dashedLines])
      for (final p in l) (lat: p.lat, lon: p.lon),
  ],
);

Widget _mapStandIn({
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

Future<void> _shoot(
  WidgetTester tester, {
  required String name,
  required String location,
  required Size size,
  double ratio = 2,
  bool withRides = true,
  Future<void> Function(WidgetTester, ProviderContainer)? before,
}) async {
  tester.view.physicalSize = size * ratio;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);

  final db = (await tester.runAsync(() => _seed(withRides: withRides)))!;
  addTearDown(db.close);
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
      clockProvider.overrideWithValue(() => _now),
      locationSourceProvider.overrideWithValue(FakeLocationSource()),
      recorderTickerEnabledProvider.overrideWithValue(false),
      routeMapBuilderProvider.overrideWithValue(_mapStandIn),
      mapBuilderProvider.overrideWithValue(_specStandIn),
      routingProviderProvider.overrideWithValue(null),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const RepaintBoundary(key: Key('shot'), child: GotiApp()),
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
  container.read(routerProvider).go(location.replaceAll('ROUTE', _routeId));
  await settle();
  if (before != null) {
    await before(tester, container);
    await settle();
  }

  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('shot')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: ratio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('build/screenshots/$name.png')
      ..createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    if (_enabled) await _loadFonts();
  });

  const phone = Size(400, 860);
  const desktop = Size(1280, 800);

  final shots = <(String, String, Size, bool)>[
    ('home_empty', '/home', phone, false),
    ('home', '/home', phone, true),
    ('home_desktop', '/home', desktop, true),
    ('record_idle', '/record', phone, true),
    ('activity', '/activity/ride-0', phone, true),
    ('profile', '/profile', phone, true),
    ('settings', '/profile/settings', phone, true),
    ('history', '/profile/activities', phone, true),
    ('analytics', '/profile/analytics', phone, true),
    ('records', '/profile/records', phone, true),
    ('goals_empty', '/profile/goals', phone, true),
    ('analytics_desktop', '/profile/analytics', desktop, true),
    ('data', '/profile/data', phone, true),
    ('records_desktop', '/profile/records', desktop, true),
    ('explore', '/explore', phone, true),
    ('explore_desktop', '/explore', desktop, true),
    ('routes', '/explore/routes', phone, true),
    ('planner_empty', '/explore/plan', phone, true),
    ('route', '/route/ROUTE', phone, true),
  ];

  for (final (name, location, size, rides) in shots) {
    testWidgets(name, skip: !_enabled, (tester) async {
      await _shoot(
        tester,
        name: name,
        location: location,
        size: size,
        withRides: rides,
      );
    });
  }
}
