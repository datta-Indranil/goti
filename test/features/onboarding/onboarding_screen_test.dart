import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/units/units.dart';
import 'package:goti/features/onboarding/presentation/onboarding_screen.dart';
import 'package:goti/features/settings/application/settings_providers.dart';
import 'package:goti/features/settings/data/settings_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/harness.dart';

class _MockSettings extends Mock implements SettingsRepository {}

void main() {
  setUpAll(() => registerFallbackValue(DistanceUnit.imperial));

  testWidgets('three pages, unit choice saved on Get started', (tester) async {
    useSurface(tester);
    final settings = _MockSettings();
    when(() => settings.completeOnboarding(any())).thenAnswer((_) async {});

    await tester.pumpWidget(
      harness(
        const OnboardingScreen(),
        overrides: [settingsRepositoryProvider.overrideWithValue(settings)],
      ),
    );

    expect(find.textContaining('Track your movement.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pumpAndSettle();

    expect(find.text('Your rides stay on your device first'), findsOneWidget);
    expect(find.text('Location only when you record'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pumpAndSettle();

    expect(find.text('Choose your units'), findsOneWidget);
    // The test locale is en_US, so miles are preselected; the explicit choice
    // must win over the locale default.
    await tester.tap(find.text('Kilometres'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Get started'));
    await tester.pumpAndSettle();

    verify(() => settings.completeOnboarding(DistanceUnit.metric)).called(1);
  });

  testWidgets('Next works with "remove animations" turned on', (tester) async {
    // Found on the Android emulator, which runs with animations off: a page
    // animation of zero length threw instead of moving on.
    useSurface(tester);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final settings = _MockSettings();
    when(() => settings.completeOnboarding(any())).thenAnswer((_) async {});

    await tester.pumpWidget(
      harness(
        const OnboardingScreen(),
        overrides: [settingsRepositoryProvider.overrideWithValue(settings)],
      ),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Your rides stay on your device first'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pump();
    expect(find.text('Choose your units'), findsOneWidget);
  });
}
