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

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/photos/photo_processing.dart';
import 'package:goti/photos/photos_repository.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../helpers/full_app.dart';

final _enabled = Platform.environment['GOTI_SCREENSHOTS'] == '1';

Future<void> _shoot(
  WidgetTester tester, {
  required String name,
  required String location,
  required Size size,
  double ratio = 2,
  bool withRides = true,
  bool community = false,
  Future<void> Function(WidgetTester, ProviderContainer)? before,
}) async {
  await pumpFullApp(
    tester,
    location: location,
    size: size,
    ratio: ratio,
    withRides: withRides,
    community: community,
    boundaryKey: const Key('shot'),
    before: before,
  );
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
    if (_enabled) await loadRealFonts();
  });
  // The privacy policy is an asset; don't reuse a load from another test.
  setUp(rootBundle.clear);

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
    ('about', '/profile/settings/about', phone, true),
    ('privacy_policy', '/profile/settings/about/privacy', phone, true),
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

  // Community screens, against a fake server with sample riders.
  final social = <(String, String, Size)>[
    ('community', '/community', phone),
    ('community_desktop', '/community', desktop),
    ('post', '/post/c1', phone),
    ('athlete', '/athlete/nusrat', phone),
    ('notifications', '/community/notifications', phone),
    ('followers', '/athlete/me/followers', phone),
    ('privacy_zones', '/profile/settings/privacy-zones', phone),
  ];
  for (final (name, location, size) in social) {
    testWidgets(name, skip: !_enabled, (tester) async {
      await _shoot(
        tester,
        name: name,
        location: location,
        size: size,
        community: true,
      );
    });
  }

  testWidgets('activity_photos', skip: !_enabled, (tester) async {
    await _shoot(
      tester,
      name: 'activity_photos',
      location: '/activity/ride-0',
      size: const Size(400, 2400),
      before: (tester, container) async {
        await tester.runAsync(() async {
          final colours = [(252, 90, 24), (67, 199, 122), (70, 120, 220)];
          await container.read(photosRepositoryProvider).add('ride-0', [
            for (final (r, g, b) in colours)
              preparePhotoSync(
                img.encodePng(
                  img.fill(
                    img.Image(width: 400, height: 300),
                    color: img.ColorRgb8(r, g, b),
                  ),
                ),
              ),
          ]);
        });
      },
    );
  });

  testWidgets('records_history', skip: !_enabled, (tester) async {
    await _shoot(
      tester,
      name: 'records_history',
      location: '/profile/records',
      size: phone,
      before: (tester, container) async {
        await tester.tap(find.byTooltip('How this record improved').first);
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
  });
}
