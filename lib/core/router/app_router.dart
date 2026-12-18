import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/activities/presentation/activity_summary_screen.dart';
import '../../features/auth/application/auth_providers.dart';
import '../../features/auth/presentation/password_reset_screens.dart';
import '../../features/auth/presentation/sign_in_screen.dart';
import '../../features/auth/presentation/sign_up_screen.dart';
import '../../features/auth/presentation/verify_email_screen.dart';
import '../../community/domain/community_models.dart' show FollowListKind;
import '../../features/community/presentation/activity_post_screen.dart';
import '../../features/community/presentation/athlete_screen.dart';
import '../../features/community/presentation/community_screen.dart';
import '../../features/community/presentation/notifications_screen.dart';
import '../../features/community/presentation/privacy_screens.dart';
import '../../features/community/presentation/search_screen.dart';
import '../../features/data/presentation/data_screen.dart';
import '../../features/settings/presentation/about_screen.dart';
import '../../features/explore/presentation/explore_screen.dart';
import '../../features/explore/presentation/route_detail_screen.dart';
import '../../features/explore/presentation/route_planner_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/onboarding/presentation/onboarding_screen.dart';
import '../../features/profile/presentation/edit_profile_screen.dart';
import '../../features/profile/presentation/profile_screen.dart';
import '../../features/progress/presentation/analytics_screen.dart';
import '../../features/progress/presentation/goals_screen.dart';
import '../../features/progress/presentation/history_screen.dart';
import '../../features/progress/presentation/records_screen.dart';
import '../../features/record/presentation/record_screen.dart';
import '../../features/settings/application/settings_providers.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/settings/presentation/sync_screens.dart';
import '../../features/shell/adaptive_shell.dart';
import '../../features/splash/splash_screen.dart';
import 'app_gate.dart';

/// Combines local preferences and auth state. Null while either is loading.
final appGateProvider = Provider<AppGate?>((ref) {
  final prefs = ref.watch(preferencesProvider).value;
  final auth = ref.watch(authStateProvider).value;
  if (prefs == null || auth == null) return null;
  return AppGate(
    onboardingCompleted: prefs.onboardingCompleted,
    guestMode: prefs.guestMode,
    signedIn: auth.isSignedIn,
  );
});

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<AppGate?>(null);
  late final GoRouter router;
  ref.listen<AppGate?>(appGateProvider, (previous, next) {
    refresh.value = next;
    if (becameGuest(previous, next)) router.go(Routes.home);
  }, fireImmediately: true);

  router = GoRouter(
    initialLocation: Routes.splash,
    refreshListenable: refresh,
    redirect: (context, state) =>
        resolveRedirect(refresh.value, state.matchedLocation),
    routes: [
      GoRoute(
        path: Routes.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: Routes.onboarding,
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: Routes.signIn,
        builder: (context, state) => const SignInScreen(),
      ),
      GoRoute(
        path: Routes.signUp,
        builder: (context, state) => const SignUpScreen(),
      ),
      GoRoute(
        path: Routes.verify,
        builder: (context, state) =>
            VerifyEmailScreen(email: state.uri.queryParameters['email'] ?? ''),
      ),
      GoRoute(
        path: Routes.forgotPassword,
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: Routes.resetPassword,
        builder: (context, state) => ResetPasswordScreen(
          email: state.uri.queryParameters['email'] ?? '',
        ),
      ),
      GoRoute(
        path: '/route/:id',
        builder: (context, state) =>
            RouteDetailScreen(routeId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/activity/:id',
        builder: (context, state) =>
            ActivitySummaryScreen(activityId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/post/:id',
        builder: (context, state) =>
            ActivityPostScreen(activityId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/athlete/:id',
        builder: (context, state) =>
            AthleteScreen(userId: state.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'followers',
            builder: (context, state) => FollowListScreen(
              userId: state.pathParameters['id']!,
              kind: FollowListKind.followers,
            ),
          ),
          GoRoute(
            path: 'following',
            builder: (context, state) => FollowListScreen(
              userId: state.pathParameters['id']!,
              kind: FollowListKind.following,
            ),
          ),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            AdaptiveShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.home,
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.explore,
                builder: (context, state) => const ExploreScreen(),
                routes: [
                  GoRoute(
                    path: 'plan',
                    builder: (context, state) => const RoutePlannerScreen(),
                  ),
                  GoRoute(
                    path: 'routes',
                    builder: (context, state) => const SavedRoutesScreen(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.record,
                builder: (context, state) => const RecordScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.community,
                builder: (context, state) => const CommunityScreen(),
                routes: [
                  GoRoute(
                    path: 'search',
                    builder: (context, state) => const CommunitySearchScreen(),
                  ),
                  GoRoute(
                    path: 'notifications',
                    builder: (context, state) => const NotificationsScreen(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.profile,
                builder: (context, state) => const ProfileScreen(),
                routes: [
                  GoRoute(
                    path: 'edit',
                    builder: (context, state) => const EditProfileScreen(),
                  ),
                  GoRoute(
                    path: 'settings',
                    builder: (context, state) => const SettingsScreen(),
                    routes: [
                      GoRoute(
                        path: 'sync',
                        builder: (context, state) => const SyncIssuesScreen(),
                      ),
                      GoRoute(
                        path: 'privacy-zones',
                        builder: (context, state) => const PrivacyZonesScreen(),
                      ),
                      GoRoute(
                        path: 'blocked',
                        builder: (context, state) =>
                            const BlockedPeopleScreen(),
                      ),
                      GoRoute(
                        path: 'about',
                        builder: (context, state) => const AboutScreen(),
                        routes: [
                          GoRoute(
                            path: 'privacy',
                            builder: (context, state) =>
                                const PrivacyPolicyScreen(),
                          ),
                        ],
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'activities',
                    builder: (context, state) => const HistoryScreen(),
                  ),
                  GoRoute(
                    path: 'analytics',
                    builder: (context, state) => const AnalyticsScreen(),
                  ),
                  GoRoute(
                    path: 'records',
                    builder: (context, state) => const RecordsScreen(),
                  ),
                  GoRoute(
                    path: 'goals',
                    builder: (context, state) => const GoalsScreen(),
                  ),
                  GoRoute(
                    path: 'data',
                    builder: (context, state) => const DataScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );

  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});
