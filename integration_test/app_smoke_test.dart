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
    // Small screens put some buttons below the fold: scroll to them first,
    // like a person would.
    await tester.ensureVisible(f.first);
    await pumpFor(tester, const Duration(milliseconds: 500));
    await tester.tap(f.first);
    await pumpFor(tester, const Duration(seconds: 1));
  }
}

/// Waits until [f] shows up (the device may be slow), or fails with what
/// the screen shows instead.
Future<void> waitFor(
  WidgetTester tester,
  Finder f, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (f.evaluate().isEmpty && DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  if (f.evaluate().isEmpty) {
    final shown = find
        .byType(Text)
        .evaluate()
        .map((e) => (e.widget as Text).data)
        .whereType<String>()
        .take(40)
        .join(' | ');
    fail('Not found: $f\nThe screen shows: $shown');
  }
}

/// Taps something that must be there, scrolling to it first.
Future<void> tapOn(
  WidgetTester tester,
  Finder f, {
  Duration wait = const Duration(seconds: 2),
}) async {
  expect(f, findsWidgets);
  await tester.ensureVisible(f.first);
  await pumpFor(tester, const Duration(milliseconds: 300));
  await tester.tap(f.first);
  await pumpFor(tester, wait);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // A tap that would miss its target is a failure, not a warning.
  WidgetController.hitTestWarningShouldBeFatal = true;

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

      await waitFor(tester, find.text('Home'));
      for (final tab in ['Explore', 'Record', 'Community', 'Profile', 'Home']) {
        step('open $tab');
        await tester.tap(find.text(tab).last);
        await pumpFor(tester, const Duration(seconds: 3));
        expect(tester.takeException(), isNull, reason: tab);
      }

      // The route planner, without network: coordinates are read on the
      // device, so this works offline and calls no public service.
      step('open the route planner');
      await tester.tap(find.text('Explore').last);
      await pumpFor(tester, const Duration(seconds: 2));
      await tapOn(tester, find.text('Plan a route'));
      final search = find.byType(TextField).first;
      await waitFor(tester, search);
      await tester.tap(search);
      await tester.enterText(search, '23.7465, 90.3760');
      await pumpFor(tester, const Duration(seconds: 1));
      await tapOn(tester, find.text('23.74650, 90.37600'));
      await waitFor(tester, find.text('Start'));
      await tapOn(tester, find.byTooltip('Place a point exactly'));
      await waitFor(tester, find.text('Add point here'));
      await tapOn(tester, find.text('Cancel'));
      expect(tester.takeException(), isNull);
      await tapOn(tester, find.byTooltip('Back'));

      await tester.tap(find.text('Profile').last);
      await pumpFor(tester, const Duration(seconds: 2));
      step('open Settings');
      await tapOn(tester, find.byTooltip('Settings'));
      await tester.scrollUntilVisible(
        find.text('About GOTI'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      step('open About');
      await tapOn(tester, find.text('About GOTI'));
      await waitFor(tester, find.text(AppInfo.versionLabel));

      await tapOn(tester, find.text('Privacy policy'));
      await waitFor(tester, find.text('GOTI privacy policy'));
      await tester.pageBack();
      await pumpFor(tester, const Duration(seconds: 1));

      step('open licences');
      await tapOn(
        tester,
        find.text('Open-source licences'),
        wait: const Duration(seconds: 3),
      );
      await waitFor(tester, find.byType(LicensePage));
      expect(tester.takeException(), isNull);
      step('done');
    },
  );
}
