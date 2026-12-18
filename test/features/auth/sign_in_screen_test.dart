import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:goti/core/design/theme.dart';
import 'package:goti/core/errors/app_failure.dart';
import 'package:goti/core/router/app_gate.dart';
import 'package:goti/features/auth/application/auth_providers.dart';
import 'package:goti/features/auth/data/auth_repository.dart';
import 'package:goti/features/auth/presentation/sign_in_screen.dart';
import 'package:goti/features/settings/application/settings_providers.dart';
import 'package:goti/features/settings/data/settings_repository.dart';
import 'package:goti/features/settings/domain/user_preferences.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/harness.dart';

class _MockSettings extends Mock implements SettingsRepository {}

class _MockAuth extends Mock implements AuthRepository {}

void main() {
  late _MockSettings settings;

  setUp(() {
    settings = _MockSettings();
    when(() => settings.setGuestMode(any())).thenAnswer((_) async {});
  });

  Widget screen(AuthRepository auth) => harness(
    const SignInScreen(),
    overrides: [
      authRepositoryProvider.overrideWithValue(auth),
      settingsRepositoryProvider.overrideWithValue(settings),
      preferencesProvider.overrideWith(
        (ref) => Stream.value(const UserPreferences(onboardingCompleted: true)),
      ),
    ],
  );

  testWidgets('without a configured backend, explains and offers guest mode', (
    tester,
  ) async {
    useSurface(tester);
    await tester.pumpWidget(screen(const UnavailableAuthRepository()));
    await tester.pumpAndSettle();

    expect(find.textContaining('Accounts are not configured'), findsOneWidget);
    final signIn = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Sign in'),
    );
    expect(signIn.onPressed, isNull, reason: 'no fake working buttons');
    // Tapping it is tested with a router below.
    expect(find.text('Use without an account'), findsOneWidget);
  });

  testWidgets('"Use without an account" goes to Home', (tester) async {
    useSurface(tester);
    final router = GoRouter(
      initialLocation: Routes.signIn,
      routes: [
        GoRoute(path: Routes.signIn, builder: (_, _) => const SignInScreen()),
        GoRoute(path: Routes.home, builder: (_, _) => const Text('HOME PAGE')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            const UnavailableAuthRepository(),
          ),
          settingsRepositoryProvider.overrideWithValue(settings),
          preferencesProvider.overrideWith(
            (ref) =>
                Stream.value(const UserPreferences(onboardingCompleted: true)),
          ),
        ],
        child: MaterialApp.router(
          theme: buildGotiTheme(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Use without an account'));
    await tester.tap(find.text('Use without an account'));
    await tester.pumpAndSettle();
    verify(() => settings.setGuestMode(true)).called(1);
    expect(find.text('HOME PAGE'), findsOneWidget);
  });

  testWidgets('validates input, then signs in with trimmed email', (
    tester,
  ) async {
    useSurface(tester);
    final auth = _MockAuth();
    when(() => auth.isAvailable).thenReturn(true);
    when(
      () => auth.signIn(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(screen(auth));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    expect(find.text('Enter your email address.'), findsOneWidget);
    expect(find.text('Password is required.'), findsOneWidget);
    verifyNever(
      () => auth.signIn(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'rider@goti.app',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'abc12345',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    verify(() => auth.signIn(email: 'rider@goti.app', password: 'abc12345'))
        .called(1);
  });

  testWidgets('shows the mapped error message when sign-in fails', (
    tester,
  ) async {
    useSurface(tester);
    final auth = _MockAuth();
    when(() => auth.isAvailable).thenReturn(true);
    when(
      () => auth.signIn(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenThrow(const AuthFailure('Email or password is incorrect.'));

    await tester.pumpWidget(screen(auth));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'rider@goti.app',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'wrongpass1',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Email or password is incorrect.'), findsOneWidget);
  });
}
