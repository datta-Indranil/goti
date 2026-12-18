import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:goti/core/app_info.dart';
import 'package:goti/core/config/app_config.dart';
import 'package:goti/core/design/theme.dart';
import 'package:goti/core/licenses.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/core/router/app_gate.dart';
import 'package:goti/features/settings/presentation/about_screen.dart';
import 'package:material_ui/material_ui.dart';

Widget app({String contact = ''}) {
  final router = GoRouter(
    initialLocation: Routes.about,
    routes: [
      GoRoute(path: Routes.about, builder: (_, _) => const AboutScreen()),
      GoRoute(
        path: Routes.privacyPolicy,
        builder: (_, _) => const PrivacyPolicyScreen(),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      appConfigProvider.overrideWithValue(
        AppConfig(
          supabaseUrl: 'https://abc.supabase.co',
          supabasePublishableKey: 'sb_publishable_x',
          tileStyleUrl: 'https://tiles.openfreemap.org/styles/liberty',
          privacyContact: contact,
        ),
      ),
    ],
    child: MaterialApp.router(theme: buildGotiTheme(), routerConfig: router),
  );
}

/// Asset loading completes outside the fake clock, so wait for real until the
/// loading indicator is gone (or give up after ~2 s).
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (i > 3 && find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      return;
    }
  }
}

void main() {
  // The asset cache keeps a Future from the previous test's fake clock, which
  // never completes in the next test; start each test with an empty cache.
  setUp(() => rootBundle.clear());

  testWidgets('shows the version, services and links', (tester) async {
    await tester.pumpWidget(app());
    await settle(tester);
    expect(find.text(AppInfo.versionLabel), findsOneWidget);
    expect(find.textContaining('tiles.openfreemap.org'), findsOneWidget);
    expect(find.textContaining('abc.supabase.co'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap contributors'), findsOneWidget);
    expect(find.text('Open-source licences'), findsOneWidget);
  });

  testWidgets('privacy policy shows the operator contact', (tester) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(contact: 'privacy@goti.example'));
    await settle(tester);
    await tester.tap(find.text('Privacy policy'));
    await settle(tester);
    expect(find.text('GOTI privacy policy'), findsOneWidget);
    expect(find.text('Who can see your rides'), findsOneWidget);
    expect(find.textContaining('privacy@goti.example'), findsOneWidget);
    expect(find.textContaining('{{contact}}'), findsNothing);
  });

  testWidgets('without a contact the policy says so instead of a blank', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await settle(tester);
    await tester.tap(find.text('Privacy policy'));
    await settle(tester);
    expect(find.textContaining('no contact was set'), findsOneWidget);
  });

  test('the font and map data licences are registered', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerGotiLicenses();
    final packages = <String>{};
    await for (final entry in LicenseRegistry.licenses) {
      packages.addAll(entry.packages);
    }
    expect(
      packages,
      containsAll(['Inter (typeface)', 'OpenStreetMap (map data)']),
    );
  });
}
