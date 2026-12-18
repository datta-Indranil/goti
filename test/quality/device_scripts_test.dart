// Checks, on the host, the parts of the on-device tests that don't need a
// device: the seed data and the labels the scripts tap.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/full_app.dart';
import '../helpers/synthetic_ride.dart';
import '../helpers/test_database.dart';

void main() {
  test(
    'perf seed: 60 finished 20-minute rides through the real repository',
    () async {
      final db = openTestDatabase();
      addTearDown(db.close);
      await seedSyntheticRides(
        db,
        count: 60,
        minutes: 20,
        latest: DateTime.utc(2026, 12, 18, 8),
      );
      final rides = await db.select(db.activities).get();
      expect(rides, hasLength(60));
      expect(rides.every((r) => r.status == 'finished'), isTrue);
      expect(rides.first.distanceM, greaterThan(7000));
      expect((await db.select(db.localSettings).getSingle()).guestMode, isTrue);
    },
  );

  testWidgets('the Record screen offers "Start", as the perf script taps', (
    tester,
  ) async {
    await pumpFullApp(tester, location: '/record', size: const Size(400, 860));
    expect(find.text('Start'), findsOneWidget);
  });
}
