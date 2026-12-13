import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/features/auth/application/auth_providers.dart';
import 'package:goti/features/progress/presentation/analytics_screen.dart';
import 'package:goti/features/progress/presentation/goals_screen.dart';
import 'package:goti/features/progress/presentation/history_screen.dart';
import 'package:goti/features/progress/presentation/records_screen.dart';
import 'package:goti/features/settings/application/settings_providers.dart';
import 'package:goti/features/settings/domain/user_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fixture_rides.dart';
import '../../helpers/harness.dart';
import '../../helpers/test_database.dart';

final now = DateTime(2026, 12, 13, 18); // local Sunday evening

List<Override> overrides(AppDatabase db) => [
  databaseProvider.overrideWithValue(db),
  currentUserIdProvider.overrideWithValue(null),
  clockProvider.overrideWithValue(() => now),
  preferencesProvider.overrideWith(
    (ref) => Stream.value(const UserPreferences(onboardingCompleted: true)),
  ),
];

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Disposes the tree (and its database streams) before the test ends, so no
/// Drift timer is left pending.
Future<void> finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

Future<void> rename(AppDatabase db, String id, String title) =>
    (db.update(db.activities)..where((t) => t.id.equals(id))).write(
      ActivitiesCompanion(title: Value(title)),
    );

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  testWidgets('history groups by month, searches and opens the calendar', (
    tester,
  ) async {
    useSurface(tester, width: 420, height: 1600);
    await tester.runAsync(() async {
      await insertActivity(
        db,
        id: 'a',
        start: DateTime(2026, 12, 12, 8).toUtc(),
      );
      await insertActivity(
        db,
        id: 'b',
        start: DateTime(2026, 12, 3, 8).toUtc(),
      );
      await insertActivity(
        db,
        id: 'c',
        start: DateTime(2026, 11, 20, 8).toUtc(),
      );
      await rename(db, 'a', 'Hill repeats');
      await rename(db, 'b', 'Commute');
      await rename(db, 'c', 'Long ride');
    });
    await tester.pumpWidget(
      harness(const HistoryScreen(), overrides: overrides(db)),
    );
    await settle(tester);

    expect(find.text('DECEMBER 2026'), findsOneWidget);
    expect(find.text('NOVEMBER 2026'), findsOneWidget);
    expect(find.text('2 · 20.00 km'), findsOneWidget, reason: 'month totals');
    expect(find.text('Hill repeats'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'hill');
    await settle(tester);
    expect(find.text('Hill repeats'), findsOneWidget);
    expect(find.text('Commute'), findsNothing);
    expect(find.text('1 of 3 activities'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.byTooltip('Calendar view'));
    await settle(tester);
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('2 activities · 20.00 km · 1h 0m'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('December 12, 1 activity'));
    await settle(tester);
    expect(find.text('Hill repeats'), findsOneWidget);
    expect(find.text('Commute'), findsNothing);

    await tester.tap(find.byTooltip('Previous month'));
    await settle(tester);
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('1 activity · 10.00 km · 30m'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('analytics totals follow the selected period', (tester) async {
    useSurface(tester, width: 420, height: 1800);
    await tester.runAsync(() async {
      await insertActivity(
        db,
        id: 'a',
        start: DateTime(2026, 12, 12, 8).toUtc(),
        distanceM: 20000,
      );
      await insertActivity(
        db,
        id: 'b',
        start: DateTime(2026, 11, 20, 8).toUtc(),
        distanceM: 30000,
      );
      await insertActivity(
        db,
        id: 'c',
        start: DateTime(2026, 11, 1, 8).toUtc(),
        distanceM: 40000,
      );
    });
    await tester.pumpWidget(
      harness(const AnalyticsScreen(), overrides: overrides(db)),
    );
    await settle(tester);

    // Default: last 30 days (Nov 14 – Dec 13) holds a and b.
    expect(find.text('LAST 30 DAYS'), findsOneWidget);
    expect(find.text('50.00 km'), findsOneWidget);

    await tester.tap(find.text('7D'));
    await settle(tester);
    expect(find.text('20.00 km'), findsWidgets);
    expect(
      find.text('No rides in the previous 7 days to compare with.'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text('All'));
    await tester.tap(find.text('All'));
    await settle(tester);
    expect(find.text('90.00 km'), findsOneWidget);
    expect(
      find.textContaining('compare'),
      findsNothing,
      reason: 'no previous period',
    );
    await finish(tester);
  });

  testWidgets('a goal can be created and shows real progress', (tester) async {
    useSurface(tester, width: 420, height: 1600);
    await tester.runAsync(() async {
      await insertActivity(
        db,
        id: 'a',
        start: DateTime(2026, 12, 8, 8).toUtc(),
        distanceM: 30000,
      );
      await insertActivity(
        db,
        id: 'b',
        start: DateTime(2026, 12, 6, 8).toUtc(),
        distanceM: 99000,
      );
    });
    await tester.pumpWidget(
      harness(const GoalsScreen(), overrides: overrides(db)),
    );
    await settle(tester);
    expect(find.text('Set your first goal'), findsOneWidget);

    await tester.tap(find.text('New goal'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), '0');
    await tester.tap(find.text('Create goal'));
    await settle(tester);
    expect(find.text('Enter a target greater than zero.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '100');
    await tester.tap(find.text('Create goal'));
    await settle(tester);

    expect(find.text('Weekly distance'), findsOneWidget);
    expect(
      find.text('30.00 km / 100.0 km'),
      findsOneWidget,
      reason: 'only this week counts',
    );
    expect(find.text('70.00 km to go'), findsOneWidget);
    final rows = await tester.runAsync(() => db.select(db.goals).get());
    expect(rows!.single.targetValue, 100000);
    expect(rows.single.syncState, 'local_only');
    await finish(tester);
  });

  testWidgets('records show best efforts and achievements from real rides', (
    tester,
  ) async {
    useSurface(tester, width: 420, height: 2600);
    await tester.runAsync(
      () => FixtureRide.load('hilly').recordInto(
        db,
        id: 'r',
        start: DateTime(2026, 12, 12, 8).toUtc(),
        title: 'Hill repeats',
      ),
    );
    await tester.pumpWidget(
      harness(const RecordsScreen(), overrides: overrides(db)),
    );
    await settle(tester);

    expect(find.text('BEST EFFORTS'), findsOneWidget);
    expect(find.text('400 m'), findsOneWidget);
    expect(find.text('1 km'), findsOneWidget);
    expect(find.textContaining('Not set yet: 5 km'), findsOneWidget);
    expect(find.text('Longest ride'), findsOneWidget);
    expect(find.text('3.29 km'), findsWidgets);
    expect(find.text('1 of 18'), findsOneWidget);
    expect(find.text('First ride'), findsOneWidget);
    await finish(tester);
  });
}
