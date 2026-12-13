import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/features/activities/presentation/activity_summary_screen.dart';
import 'package:goti/features/record/presentation/route_map.dart';
import 'package:goti/features/settings/application/settings_providers.dart';
import 'package:goti/features/settings/domain/user_preferences.dart';
import 'package:goti/gps/data/recording_repository.dart';
import 'package:goti/gps/domain/location_sample.dart';
import 'package:goti/gps/domain/track_processor.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_location_source.dart';
import '../../helpers/harness.dart';
import '../../helpers/test_database.dart';

const t0 = 1765000000000;

void main() {
  testWidgets('shows saved statistics and saves edited details', (
    tester,
  ) async {
    useSurface(tester, width: 420, height: 2200);
    final db = openTestDatabase();
    addTearDown(db.close);
    final start = DateTime.fromMillisecondsSinceEpoch(t0, isUtc: true);
    final repo = RecordingRepository(db, clock: () => start);

    await tester.runAsync(() async {
      await repo.createActivity(
        id: 'a',
        userId: null,
        title: 'Morning ride',
        start: start,
        visibility: 'followers',
      );
      final raw = [
        for (var i = 0; i < 61; i++)
          LocationSample(
            seq: i,
            timestampMs: fixAt(t0, i).timestampMs,
            latitude: fixAt(t0, i).latitude,
            longitude: startLon,
            horizontalAccuracy: 5,
            speed: 5,
            speedAccuracy: 0.3,
          ),
      ];
      await repo.appendSamples('a', raw);
      final processed = replay(raw, const []);
      await repo.finish(
        activityId: 'a',
        end: start.add(const Duration(seconds: 60)),
        summary: processed.summary(startMs: t0, endMs: t0 + 60000),
        points: processed.points,
        samplesBySeq: {for (final s in raw) s.seq: s},
        gpsConfigVersion: 1,
      );
    });

    await tester.pumpWidget(
      harness(
        const ActivitySummaryScreen(activityId: 'a'),
        overrides: [
          databaseProvider.overrideWithValue(db),
          preferencesProvider.overrideWith(
            (ref) =>
                Stream.value(const UserPreferences(onboardingCompleted: true)),
          ),
          routeMapBuilderProvider.overrideWithValue(
            ({required route, position, follow = false}) =>
                Text('route with ${route.length} points'),
          ),
        ],
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Morning ride'), findsWidgets);
    expect(find.text('0.30 km'), findsOneWidget);
    expect(find.text('1:00'), findsWidgets); // moving and elapsed time
    expect(find.text('Saved on this device only'), findsOneWidget);
    expect(find.textContaining('61 of 61 location fixes used'), findsOneWidget);
    expect(find.textContaining('route with'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Title'),
      'Hatirjheel loop',
    );
    await tester.tap(find.text('Everyone'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    final saved = await tester.runAsync(
      () => db.select(db.activities).getSingle(),
    );
    expect(saved!.title, 'Hatirjheel loop');
    expect(saved.visibility, 'public');

    // Dispose the widget tree (and its database streams) before the test ends.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
