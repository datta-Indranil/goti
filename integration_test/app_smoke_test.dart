// Runs on a real device or emulator (not under `flutter test`):
//
//   flutter test integration_test/app_smoke_test.dart -d <device>
//
// Starts the real app as built (real database file, real plugins, native
// maps), goes through onboarding in guest mode if this is a fresh install,
// and opens every tab plus About, the privacy policy and the licences. It
// grants no permissions and records nothing.
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/app_info.dart';
import 'package:goti/main.dart' as app;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> pumpFor(WidgetTester tester, Duration d) async {
  final end = DateTime.now().add(d);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Progress lines in the CI log, so a hang shows where it happened.
void step(String what) => debugPrint('smoke: $what');

Future<void> tapIfPresent(WidgetTester tester, Finder f) async {
  if (f.evaluate().isNotEmpty) {
    await tester.tap(f.first);
    await pumpFor(tester, const Duration(seconds: 1));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'starts, onboards as a guest and opens every main screen',
    timeout: const Timeout(Duration(minutes: 8)),
    (tester) async {
      step('start');
      await app.main();
      await pumpFor(tester, const Duration(seconds: 4));
      step('launched');

      // Fresh install: onboarding, then guest mode.
      for (var i = 0; i < 5 && find.text('Next').evaluate().isNotEmpty; i++) {
        await tapIfPresent(tester, find.text('Next'));
      }
      await tapIfPresent(tester, find.text('Get started'));
      await tapIfPresent(tester, find.text('Use without an account'));
      step('onboarding done');

      expect(find.text('Home'), findsWidgets);
      for (final tab in ['Explore', 'Record', 'Community', 'Profile', 'Home']) {
        step('open $tab');
        await tester.tap(find.text(tab).last);
        await pumpFor(tester, const Duration(seconds: 3));
        expect(tester.takeException(), isNull, reason: tab);
      }

      await tester.tap(find.text('Profile').last);
      await pumpFor(tester, const Duration(seconds: 2));
      step('open Settings');
      await tester.tap(find.byTooltip('Settings').first);
      await pumpFor(tester, const Duration(seconds: 2));
      await tester.scrollUntilVisible(
        find.text('About GOTI'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      step('open About');
      await tester.tap(find.text('About GOTI'));
      await pumpFor(tester, const Duration(seconds: 2));
      expect(find.text(AppInfo.versionLabel), findsOneWidget);

      await tester.tap(find.text('Privacy policy'));
      await pumpFor(tester, const Duration(seconds: 2));
      expect(find.text('GOTI privacy policy'), findsOneWidget);
      await tester.pageBack();
      await pumpFor(tester, const Duration(seconds: 1));

      step('open licences');
      await tester.tap(find.text('Open-source licences'));
      await pumpFor(tester, const Duration(seconds: 3));
      expect(find.byType(LicensePage), findsOneWidget);
      expect(tester.takeException(), isNull);
      step('done');
    },
  );
}
