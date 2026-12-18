// Release checks on every main screen of the real app (seeded data, fake
// server for Community):
//
// * accessibility: Android 48 dp and iOS 44 pt tap targets, a label on every
//   tappable element, WCAG text contrast;
// * layout: a 320×568 phone at 200 % text size, a tablet in portrait, the
//   smallest desktop window (360×560) and a 1280×800 desktop window, with no
//   overflow or other layout errors.
//
// Real fonts are loaded so text sizes and contrast are measured as shipped.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/full_app.dart';

/// (name, location, needs the community fake)
const screens = <(String, String, bool)>[
  ('home', '/home', false),
  ('record', '/record', false),
  ('activity', '/activity/ride-0', false),
  ('profile', '/profile', false),
  ('settings', '/profile/settings', false),
  ('about', '/profile/settings/about', false),
  ('history', '/profile/activities', false),
  ('analytics', '/profile/analytics', false),
  ('records', '/profile/records', false),
  ('goals', '/profile/goals', false),
  ('data', '/profile/data', false),
  ('explore', '/explore', false),
  ('routes', '/explore/routes', false),
  ('planner', '/explore/plan', false),
  ('route', '/route/ROUTE', false),
  ('community', '/community', true),
  ('post', '/post/c1', true),
  ('athlete', '/athlete/nusrat', true),
  ('notifications', '/community/notifications', true),
  ('followers', '/athlete/me/followers', true),
  ('search', '/community/search', true),
  ('privacy_zones', '/profile/settings/privacy-zones', true),
  ('blocked', '/profile/settings/blocked', true),
  ('profile_signed_in', '/profile', true),
  ('settings_signed_in', '/profile/settings', true),
  ('sign_in', '/auth/sign-in', false),
];

void main() {
  setUpAll(loadRealFonts);

  group('accessibility', () {
    for (final (name, location, community) in screens) {
      testWidgets(name, (tester) async {
        final semantics = tester.ensureSemantics();
        await pumpFullApp(
          tester,
          location: location,
          size: const Size(400, 860),
          community: community,
        );
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        semantics.dispose();
      });
    }
  });

  group('small phone, 200 % text', () {
    for (final (name, location, community) in screens) {
      testWidgets(name, (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpFullApp(
          tester,
          location: location,
          size: const Size(320, 568),
          community: community,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('tablet portrait', () {
    for (final (name, location, community) in screens) {
      testWidgets(name, (tester) async {
        await pumpFullApp(
          tester,
          location: location,
          size: const Size(820, 1180),
          community: community,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('smallest desktop window (360 × 560)', () {
    for (final (name, location, community) in screens) {
      testWidgets(name, (tester) async {
        await pumpFullApp(
          tester,
          location: location,
          size: const Size(360, 560),
          ratio: 1,
          community: community,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('desktop window', () {
    for (final (name, location, community) in screens) {
      testWidgets(name, (tester) async {
        await pumpFullApp(
          tester,
          location: location,
          size: const Size(1280, 800),
          ratio: 1,
          community: community,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}
