// Frame timing on a real device. Run in profile mode with the driver, which
// writes build/perf_timeline.timeline_summary.json:
//
//   flutter drive --profile -d <device> \
//     --driver=test_driver/perf_driver.dart --target=integration_test/perf_test.dart
//
// Budget (docs/RELEASE_CHECKLIST.md): 90th-percentile frame build and raster
// times under 16 ms (60 fps) on a mid-range Android phone.
//
// The app runs on an in-memory database with 60 synthetic 20-minute rides and
// a scripted location source (no permission prompts, no real GPS), so every
// device measures the same work.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/app.dart';
import 'package:goti/core/config/app_config.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/core/router/app_router.dart';
import 'package:goti/gps/application/recorder_controller.dart';
import 'package:goti/gps/data/location_source.dart';
import 'package:integration_test/integration_test.dart';
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers/fake_location_source.dart';
import '../test/helpers/synthetic_ride.dart';

Future<void> pumpFor(WidgetTester tester, Duration d) async {
  final end = DateTime.now().add(d);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('history, analytics, ride summary and live recording', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    final now = DateTime.now();
    await seedSyntheticRides(db, count: 60, minutes: 20, latest: now);
    final location = FakeLocationSource();
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          const AppConfig(
            supabaseUrl: '',
            supabasePublishableKey: '',
            tileStyleUrl: 'https://tiles.openfreemap.org/styles/liberty',
          ),
        ),
        databaseProvider.overrideWithValue(db),
        locationSourceProvider.overrideWithValue(location),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const GotiApp()),
    );
    await pumpFor(tester, const Duration(seconds: 3));
    final router = container.read(routerProvider);

    await binding.traceAction(() async {
      router.go('/profile/activities');
      await pumpFor(tester, const Duration(seconds: 2));
      for (var i = 0; i < 4; i++) {
        await tester.fling(
          find.byType(Scrollable).first,
          const Offset(0, -900),
          3000,
        );
        await pumpFor(tester, const Duration(seconds: 1));
      }

      router.go('/profile/analytics');
      await pumpFor(tester, const Duration(seconds: 2));

      router.go('/activity/synthetic-0');
      await pumpFor(tester, const Duration(seconds: 3));
      await tester.fling(
        find.byType(Scrollable).first,
        const Offset(0, -1200),
        3000,
      );
      await pumpFor(tester, const Duration(seconds: 2));

      // Live recording: one scripted fix per second for 15 s.
      router.go('/record');
      await pumpFor(tester, const Duration(seconds: 2));
      await tester.tap(find.text('Start'));
      await pumpFor(tester, const Duration(seconds: 1));
      final samples = syntheticRide(15, startMs: now.millisecondsSinceEpoch);
      for (final s in samples) {
        location.emit(
          GpsFix(
            timestampMs: DateTime.now().millisecondsSinceEpoch,
            latitude: s.latitude,
            longitude: s.longitude,
            altitude: s.altitude,
            horizontalAccuracy: s.horizontalAccuracy,
            speed: s.speed,
            speedAccuracy: s.speedAccuracy,
          ),
        );
        await pumpFor(tester, const Duration(seconds: 1));
      }
    }, reportKey: 'timeline');

    expect(container.read(recorderTickerEnabledProvider), isTrue);
    expect(tester.takeException(), isNull);
  });
}
