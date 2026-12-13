import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/features/activities/presentation/activity_summary_screen.dart';
import 'package:goti/features/auth/application/auth_providers.dart';
import 'package:goti/features/record/presentation/route_map.dart';
import 'package:goti/features/settings/application/settings_providers.dart';
import 'package:goti/features/settings/domain/user_preferences.dart';
import 'package:goti/sync/activity_sync_service.dart';
import 'package:goti/sync/pull_service.dart';
import 'package:goti/sync/sync_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_server.dart';
import '../../helpers/fixture_rides.dart';
import '../../helpers/harness.dart';
import '../../helpers/test_database.dart';

void main() {
  testWidgets(
    'a ride from another device downloads its route on open, with retry',
    (tester) async {
      useSurface(tester, width: 420, height: 2400);
      final server = FakeServer();
      final phone = openTestDatabase();
      final laptop = openTestDatabase();
      addTearDown(phone.close);
      addTearDown(laptop.close);
      await tester.runAsync(() async {
        await FixtureRide.load('hilly').recordInto(
          phone,
          id: 'r1',
          start: DateTime.utc(2026, 12, 12, 7),
          userId: 'u1',
          title: 'Hill repeats',
        );
        await ActivitySyncService(
          db: phone,
          remote: server,
          currentUserId: () => 'u1',
          random: math.Random(1),
        ).syncPending();
        await PullService(
          db: laptop,
          remote: server,
          currentUserId: () => 'u1',
        ).pull();
      });
      server.offline = const SocketException('offline');

      await tester.pumpWidget(
        harness(
          const ActivitySummaryScreen(activityId: 'r1'),
          overrides: [
            databaseProvider.overrideWithValue(laptop),
            syncRemoteProvider.overrideWithValue(server),
            currentUserIdProvider.overrideWithValue('u1'),
            preferencesProvider.overrideWith(
              (ref) => Stream.value(
                const UserPreferences(onboardingCompleted: true),
              ),
            ),
            routeMapBuilderProvider.overrideWithValue(
              ({required route, position, follow = false}) =>
                  Text('route with ${route.length} points'),
            ),
          ],
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await settle();
      expect(find.text('Hill repeats'), findsWidgets);
      expect(
        find.text('3.29 km'),
        findsOneWidget,
        reason: 'summary works offline',
      );
      expect(find.text('Try again'), findsOneWidget);
      expect(find.textContaining('route with'), findsNothing);

      server.offline = null;
      await tester.tap(find.text('Try again'));
      await settle();
      expect(find.text('Try again'), findsNothing);
      expect(find.textContaining('route with'), findsOneWidget);
      expect(
        find.text('ELEVATION (M)'),
        findsOneWidget,
        reason: 'charts from the downloaded track',
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
