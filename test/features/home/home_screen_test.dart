import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/config/app_config.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/core/units/units.dart';
import 'package:goti/features/auth/application/auth_providers.dart';
import 'package:goti/features/home/application/home_providers.dart';
import 'package:goti/features/home/data/activity_stats_repository.dart';
import 'package:goti/features/home/presentation/home_screen.dart';
import 'package:goti/features/settings/application/settings_providers.dart';
import 'package:goti/features/settings/domain/user_preferences.dart';

import '../../helpers/harness.dart';

void main() {
  testWidgets('new users see real zeros and an explanation, not fake rides', (
    tester,
  ) async {
    useSurface(tester, width: 420, height: 1400);
    await tester.pumpWidget(
      harness(
        const HomeScreen(),
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(
              supabaseUrl: '',
              supabasePublishableKey: '',
              tileStyleUrl: '',
            ),
          ),
          preferencesProvider.overrideWith(
            (ref) => Stream.value(
              const UserPreferences(onboardingCompleted: true, guestMode: true),
            ),
          ),
          currentUserIdProvider.overrideWithValue(null),
          thisWeekTotalsProvider.overrideWith(
            (ref) => Stream.value(PeriodTotals.zero),
          ),
          recentActivitiesProvider.overrideWith(
            (ref) => Stream.value(const []),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('THIS WEEK'), findsOneWidget);
    expect(find.text('0.00 km'), findsOneWidget);
    expect(find.text('0m'), findsOneWidget);
    expect(find.text('0 m'), findsOneWidget);
    expect(find.text('No rides yet'), findsOneWidget);
    expect(find.textContaining('no server configured'), findsOneWidget);
  });

  testWidgets('distance follows the unit preference', (tester) async {
    useSurface(tester, width: 420, height: 1400);
    await tester.pumpWidget(
      harness(
        const HomeScreen(),
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(
              supabaseUrl: 'https://x.supabase.co',
              supabasePublishableKey: 'sb_publishable_x',
              tileStyleUrl: '',
            ),
          ),
          preferencesProvider.overrideWith(
            (ref) => Stream.value(
              const UserPreferences(
                onboardingCompleted: true,
                distanceUnit: DistanceUnit.imperial,
              ),
            ),
          ),
          currentUserIdProvider.overrideWithValue('u1'),
          thisWeekTotalsProvider.overrideWith(
            (ref) => Stream.value(
              const PeriodTotals(
                rides: 2,
                distanceM: 16093.44,
                movingTime: Duration(hours: 1, minutes: 5),
                elevationGainM: 100,
              ),
            ),
          ),
          recentActivitiesProvider.overrideWith(
            (ref) => Stream.value(const []),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('10.00 mi'), findsOneWidget);
    expect(find.text('1h 5m'), findsOneWidget);
    expect(find.text('328 ft'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });
}
