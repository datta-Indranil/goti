/// Route paths. Mobile and desktop share them, so deep links are identical.
abstract final class Routes {
  static const splash = '/splash';
  static const onboarding = '/onboarding';
  static const signIn = '/auth/sign-in';
  static const signUp = '/auth/sign-up';
  static const verify = '/auth/verify';
  static const forgotPassword = '/auth/forgot-password';
  static const resetPassword = '/auth/reset-password';
  static const home = '/home';
  static const explore = '/explore';
  static const planRoute = '/explore/plan';
  static const savedRoutes = '/explore/routes';
  static String route(String id) => '/route/$id';
  static const record = '/record';
  static const community = '/community';
  static const communitySearch = '/community/search';
  static const notifications = '/community/notifications';
  static String athlete(String id) => '/athlete/$id';
  static String followers(String id) => '/athlete/$id/followers';
  static String following(String id) => '/athlete/$id/following';
  static String post(String id) => '/post/$id';
  static const profile = '/profile';
  static const editProfile = '/profile/edit';
  static const settings = '/profile/settings';
  static const syncIssues = '/profile/settings/sync';
  static const privacyZones = '/profile/settings/privacy-zones';
  static const blockedPeople = '/profile/settings/blocked';
  static const about = '/profile/settings/about';
  static const privacyPolicy = '/profile/settings/about/privacy';
  static const history = '/profile/activities';
  static const analytics = '/profile/analytics';
  static const records = '/profile/records';
  static const goals = '/profile/goals';
  static const data = '/profile/data';
  static String activity(String id) => '/activity/$id';
}

/// Everything the router needs to decide where a user may go.
class AppGate {
  const AppGate({
    required this.onboardingCompleted,
    required this.guestMode,
    required this.signedIn,
  });

  final bool onboardingCompleted;
  final bool guestMode;
  final bool signedIn;

  bool get hasAppAccess => signedIn || guestMode;

  @override
  bool operator ==(Object other) =>
      other is AppGate &&
      other.onboardingCompleted == onboardingCompleted &&
      other.guestMode == guestMode &&
      other.signedIn == signedIn;

  @override
  int get hashCode => Object.hash(onboardingCompleted, guestMode, signedIn);
}

/// Pure redirect rules (unit-tested in test/core/router/app_gate_test.dart).
///
/// * Still loading → splash.
/// * Onboarding first.
/// * No session and not a guest → sign-in.
/// * Signed-in users don't see auth screens (guests may, to sign in). The
///   reset-password screen is the exception: verifying the recovery code signs
///   the user in *before* the new password is saved, and the screen must stay
///   up until that finishes.
String? resolveRedirect(AppGate? gate, String location) {
  final atSplash = location == Routes.splash;
  if (gate == null) return atSplash ? null : Routes.splash;

  final atOnboarding = location.startsWith(Routes.onboarding);
  final atAuth = location.startsWith('/auth');

  if (!gate.onboardingCompleted) return atOnboarding ? null : Routes.onboarding;
  if (!gate.hasAppAccess) return atAuth ? null : Routes.signIn;
  if (atSplash || atOnboarding) return Routes.home;
  if (atAuth && gate.signedIn && !location.startsWith(Routes.resetPassword)) {
    return Routes.home;
  }
  return null;
}

/// True when this change makes the user a guest ("Use without an account").
///
/// Guests may stay on the auth screens (to sign in later), so
/// [resolveRedirect] alone leaves them on Sign in, and navigating Home right
/// after saving the choice loses a race with the preferences stream. The
/// router therefore sends them Home when the gate itself changes. Found by
/// the emulator smoke test.
bool becameGuest(AppGate? previous, AppGate? next) =>
    previous != null &&
    next != null &&
    next.onboardingCompleted &&
    !previous.hasAppAccess &&
    next.hasAppAccess &&
    next.guestMode &&
    !next.signedIn;
