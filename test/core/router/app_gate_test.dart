import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/router/app_gate.dart';

AppGate gate({
  bool onboarded = true,
  bool guest = false,
  bool signedIn = false,
}) => AppGate(
  onboardingCompleted: onboarded,
  guestMode: guest,
  signedIn: signedIn,
);

void main() {
  test('stays on splash while loading, sends other locations there', () {
    expect(resolveRedirect(null, Routes.splash), isNull);
    expect(resolveRedirect(null, Routes.home), Routes.splash);
  });

  test('onboarding comes first', () {
    final g = gate(onboarded: false);
    expect(resolveRedirect(g, Routes.home), Routes.onboarding);
    expect(resolveRedirect(g, Routes.signIn), Routes.onboarding);
    expect(resolveRedirect(g, Routes.onboarding), isNull);
  });

  test('no session and not a guest goes to sign-in', () {
    final g = gate();
    expect(resolveRedirect(g, Routes.home), Routes.signIn);
    expect(resolveRedirect(g, Routes.profile), Routes.signIn);
    expect(resolveRedirect(g, Routes.signUp), isNull);
    expect(resolveRedirect(g, Routes.forgotPassword), isNull);
  });

  test('guests use the app and may open auth screens to sign in', () {
    final g = gate(guest: true);
    expect(resolveRedirect(g, Routes.home), isNull);
    expect(resolveRedirect(g, Routes.settings), isNull);
    expect(resolveRedirect(g, Routes.signIn), isNull);
    expect(resolveRedirect(g, Routes.splash), Routes.home);
  });

  test('signed-in users skip auth screens, except password reset', () {
    final g = gate(signedIn: true);
    expect(resolveRedirect(g, Routes.signIn), Routes.home);
    expect(resolveRedirect(g, Routes.verify), Routes.home);
    expect(resolveRedirect(g, Routes.onboarding), Routes.home);
    expect(resolveRedirect(g, '${Routes.resetPassword}?email=a@b.co'), isNull);
    expect(resolveRedirect(g, Routes.editProfile), isNull);
  });

  test('choosing guest mode is detected once, and only then', () {
    final before = gate();
    final guest = gate(guest: true);
    expect(becameGuest(before, guest), isTrue);
    // Loading, unchanged, already a guest, or signing in instead: no.
    expect(becameGuest(null, guest), isFalse);
    expect(becameGuest(before, null), isFalse);
    expect(becameGuest(guest, guest), isFalse);
    expect(becameGuest(before, gate(signedIn: true)), isFalse);
    expect(becameGuest(gate(signedIn: true), gate(guest: true)), isFalse);
    expect(
      becameGuest(gate(onboarded: false), gate(onboarded: false, guest: true)),
      isFalse,
    );
  });
}
