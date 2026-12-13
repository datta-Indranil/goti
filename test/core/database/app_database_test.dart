import 'package:drift/drift.dart' show InvalidDataException;
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/database/app_database.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  test(
    'opening the database creates the single settings row with defaults',
    () async {
      final rows = await db.select(db.localSettings).get();
      expect(rows, hasLength(1));
      final row = rows.single;
      expect(row.id, 1);
      expect(row.onboardingCompleted, isFalse);
      expect(row.guestMode, isFalse);
      expect(row.distanceUnit, 'metric');
      expect(
        row.defaultVisibility,
        'followers',
        reason: 'privacy-first default',
      );
      expect(row.hideStartEnd, isTrue);
      expect(row.startEndTrimM, 200);
    },
  );

  test('activity titles must be 1–120 characters', () async {
    final now = DateTime.utc(2026, 12, 7);
    await expectLater(
      db
          .into(db.activities)
          .insert(
            ActivitiesCompanion.insert(
              id: 'a',
              title: '',
              status: 'finished',
              startTime: now,
              clientUpdatedAt: now,
            ),
          ),
      throwsA(isA<InvalidDataException>()),
    );
    await insertActivity(db, id: 'b', start: now);
    expect(await db.select(db.activities).get(), hasLength(1));
  });
}
