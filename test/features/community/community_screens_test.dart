import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:goti/community/application/community_providers.dart';
import 'package:goti/community/data/community_remote.dart';
import 'package:goti/community/domain/community_models.dart';
import 'package:goti/core/design/theme.dart';
import 'package:goti/core/router/app_gate.dart';
import 'package:goti/core/units/units.dart';
import 'package:goti/features/auth/application/auth_providers.dart';
import 'package:goti/features/community/presentation/activity_post_screen.dart';
import 'package:goti/features/community/presentation/athlete_screen.dart';
import 'package:goti/features/community/presentation/community_screen.dart';
import 'package:goti/features/community/presentation/community_widgets.dart';
import 'package:goti/features/community/presentation/notifications_screen.dart';
import 'package:goti/features/community/presentation/privacy_screens.dart';
import 'package:goti/features/community/presentation/search_screen.dart';
import 'package:goti/features/explore/presentation/goti_map.dart';
import 'package:goti/features/settings/application/settings_providers.dart';
import 'package:goti/features/settings/domain/user_preferences.dart';
import 'package:goti/routing/domain/route_models.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_community.dart';
import '../../helpers/map_stand_in.dart';

const ann = Person(
  id: 'ann',
  displayName: 'Ann Rider',
  username: 'ann_rider',
  city: 'Dhaka',
);
const ben = Person(id: 'ben', displayName: 'Ben Hossain', username: 'ben100');

final line = SharedLine.parse(
  '{"type":"LineString","coordinates":[[90.41,23.78],[90.42,23.79],[90.43,23.785]]}',
)!;

/// The community screens inside a router, with everything else stubbed.
Widget communityApp(
  CommunityRemote? server, {
  required String initial,
  MapStandIn? map,
  List<Override> extra = const [],
}) {
  Widget stub(String name) => Scaffold(body: Text('stub: $name'));
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(
        path: Routes.community,
        builder: (_, _) => const CommunityScreen(),
        routes: [
          GoRoute(
            path: 'search',
            builder: (_, _) => const CommunitySearchScreen(),
          ),
          GoRoute(
            path: 'notifications',
            builder: (_, _) => const NotificationsScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/post/:id',
        builder: (_, s) =>
            ActivityPostScreen(activityId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/athlete/:id',
        builder: (_, s) => AthleteScreen(userId: s.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'followers',
            builder: (_, s) => FollowListScreen(
              userId: s.pathParameters['id']!,
              kind: FollowListKind.followers,
            ),
          ),
          GoRoute(
            path: 'following',
            builder: (_, s) => FollowListScreen(
              userId: s.pathParameters['id']!,
              kind: FollowListKind.following,
            ),
          ),
        ],
      ),
      GoRoute(
        path: Routes.privacyZones,
        builder: (_, _) => const PrivacyZonesScreen(),
      ),
      GoRoute(
        path: Routes.blockedPeople,
        builder: (_, _) => const BlockedPeopleScreen(),
      ),
      GoRoute(path: '/activity/:id', builder: (_, _) => stub('ride details')),
      GoRoute(path: Routes.signIn, builder: (_, _) => stub('sign in')),
    ],
  );
  final stand = map ?? MapStandIn();
  return ProviderScope(
    overrides: [
      communityRemoteProvider.overrideWithValue(server),
      currentUserIdProvider.overrideWithValue(server == null ? null : 'me'),
      unitFormatterProvider.overrideWithValue(
        UnitFormatter(DistanceUnit.metric),
      ),
      preferencesProvider.overrideWith(
        (ref) => Stream.value(const UserPreferences()),
      ),
      mapBuilderProvider.overrideWithValue(stand.build),
      communityConfiguredProvider.overrideWithValue(true),
      ...extra,
    ],
    child: MaterialApp.router(
      theme: buildGotiTheme(),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
    ),
  );
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late FakeCommunity server;

  setUp(() {
    server = FakeCommunity()
      ..addPerson(ann, bio: 'Weekend climber')
      ..addPerson(ben);
  });

  void useTall(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('feed', () {
    testWidgets('shows rides of people you follow with a route sketch', (
      tester,
    ) async {
      useTall(tester);
      server
        ..follows[('me', 'ann')] = FollowState.accepted
        ..addCard(
          card(
            'a1',
            ann,
            start: DateTime.utc(2026, 12, 17, 0),
            title: 'Hatirjheel loop',
          ),
          line: line,
        );
      await tester.pumpWidget(communityApp(server, initial: Routes.community));
      await settle(tester);
      expect(find.text('Hatirjheel loop'), findsOneWidget);
      expect(find.text('Ann Rider'), findsOneWidget);
      expect(find.text('21.50 km'), findsOneWidget);
      expect(find.byType(RouteSketch), findsOneWidget);
    });

    testWidgets('empty feed points to search', (tester) async {
      useTall(tester);
      await tester.pumpWidget(communityApp(server, initial: Routes.community));
      await settle(tester);
      expect(find.text('Nothing here yet'), findsOneWidget);
      await tester.tap(find.text('Find riders').last);
      await settle(tester);
      expect(find.byType(CommunitySearchScreen), findsOneWidget);
    });

    testWidgets('without an account it asks to sign in', (tester) async {
      await tester.pumpWidget(communityApp(null, initial: Routes.community));
      await settle(tester);
      expect(find.text('Sign in to ride with others'), findsOneWidget);
      expect(find.byTooltip('Find riders'), findsNothing);
    });

    testWidgets('like shows at once; a refusal puts it back', (tester) async {
      useTall(tester);
      server
        ..follows[('me', 'ann')] = FollowState.accepted
        ..addCard(card('a1', ann, start: DateTime.utc(2026, 12, 17)));
      await tester.pumpWidget(communityApp(server, initial: Routes.community));
      await settle(tester);

      await tester.tap(find.bySemanticsLabel('Like, 0 likes'));
      await settle(tester);
      expect(find.bySemanticsLabel('Unlike, 1 likes'), findsOneWidget);
      expect(server.likes, contains(('a1', 'me')));

      server.failOn.add('unlike');
      await tester.tap(find.bySemanticsLabel('Unlike, 1 likes'));
      await settle(tester);
      expect(find.bySemanticsLabel('Unlike, 1 likes'), findsOneWidget);
      expect(find.text(communityOffline.message), findsOneWidget);
    });

    testWidgets('your own rides cannot be liked by you', (tester) async {
      useTall(tester);
      server.addCard(
        card('m1', server.people['me']!, start: DateTime.utc(2026, 12, 17)),
      );
      await tester.pumpWidget(communityApp(server, initial: Routes.community));
      await settle(tester);
      expect(find.bySemanticsLabel('0 likes'), findsOneWidget);
    });

    testWidgets('the notification badge shows the unread count', (
      tester,
    ) async {
      server.notes.add(
        AppNotification(
          id: 'n1',
          type: NotificationType.like,
          createdAt: DateTime.utc(2026, 12, 18),
          actor: ann,
        ),
      );
      await tester.pumpWidget(communityApp(server, initial: Routes.community));
      await settle(tester);
      expect(find.byTooltip('Notifications, 1 unread'), findsOneWidget);
    });
  });

  group('activity page', () {
    setUp(() {
      server
        ..follows[('me', 'ann')] = FollowState.accepted
        ..addCard(
          card(
            'a1',
            ann,
            start: DateTime.utc(2026, 12, 17),
            title: 'Hatirjheel loop',
          ),
          line: line,
        );
    });

    testWidgets('shows the shared map, stats and comments; post and delete', (
      tester,
    ) async {
      useTall(tester);
      final map = MapStandIn();
      await tester.pumpWidget(
        communityApp(server, initial: Routes.post('a1'), map: map),
      );
      await settle(tester);
      expect(find.text('Hatirjheel loop'), findsOneWidget);
      expect(find.text('map: 1 lines, 0 dashed, 0 markers'), findsOneWidget);
      expect(find.text('Map as shared by Ann Rider.'), findsOneWidget);
      expect(find.text('No comments yet. Say something nice.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '  Strong ride!  ');
      await tester.pump();
      await tester.tap(find.byTooltip('Post comment'));
      await settle(tester);
      expect(find.text('Strong ride!'), findsOneWidget);
      expect(server.commentsBy['a1']!.single.body, 'Strong ride!');

      await tester.tap(find.byTooltip('Comment options'));
      await settle(tester);
      await tester.tap(find.text('Delete').last);
      await settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await settle(tester);
      expect(find.text('Strong ride!'), findsNothing);
      expect(server.commentsBy['a1'], isEmpty);
    });

    testWidgets('report an activity', (tester) async {
      useTall(tester);
      await tester.pumpWidget(communityApp(server, initial: Routes.post('a1')));
      await settle(tester);
      await tester.tap(find.byTooltip('More'));
      await settle(tester);
      await tester.tap(find.text('Report activity'));
      await settle(tester);
      final send = find.widgetWithText(FilledButton, 'Send report');
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await tester.tap(find.text('Fake or misleading activity'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).last, 'Rode in a car');
      await tester.tap(send);
      await settle(tester);
      expect(server.reports.single.$1.activityId, 'a1');
      expect(server.reports.single.$2, ReportReason.fakeActivity);
      expect(server.reports.single.$3, 'Rode in a car');
      expect(find.text('Report sent. Thank you.'), findsOneWidget);
    });

    testWidgets('an activity you may not see is explained', (tester) async {
      await tester.pumpWidget(
        communityApp(server, initial: Routes.post('nope')),
      );
      await settle(tester);
      expect(find.text('Activity not available'), findsOneWidget);
    });

    testWidgets('your own ride explains the trimmed map and links details', (
      tester,
    ) async {
      useTall(tester);
      server.addCard(
        card('m1', server.people['me']!, start: DateTime.utc(2026, 12, 17)),
      );
      await tester.pumpWidget(communityApp(server, initial: Routes.post('m1')));
      await settle(tester);
      expect(find.textContaining('too short to share'), findsOneWidget);
      await tester.tap(find.text('Ride details'));
      await settle(tester);
      expect(find.text('stub: ride details'), findsOneWidget);
    });
  });

  group('athlete profile', () {
    testWidgets('follow, then unfollow after confirming', (tester) async {
      useTall(tester);
      server.addCard(
        card(
          'a1',
          ann,
          start: DateTime.utc(2026, 12, 17),
          title: 'Public spin',
        ),
      );
      await tester.pumpWidget(
        communityApp(server, initial: Routes.athlete('ann')),
      );
      await settle(tester);
      expect(find.text('Weekend climber'), findsOneWidget);
      expect(find.text('Public spin'), findsOneWidget);
      expect(find.text('0 followers'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Follow'));
      await settle(tester);
      expect(server.follows[('me', 'ann')], FollowState.accepted);
      expect(find.text('Following'), findsOneWidget);
      expect(find.text('1 follower'), findsOneWidget);

      await tester.tap(find.text('Following'));
      await settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Unfollow'));
      await settle(tester);
      expect(server.follows, isEmpty);
      expect(find.widgetWithText(FilledButton, 'Follow'), findsOneWidget);
    });

    testWidgets('a person who approves followers gets a request', (
      tester,
    ) async {
      useTall(tester);
      server.approvesFollowers.add('ann');
      await tester.pumpWidget(
        communityApp(server, initial: Routes.athlete('ann')),
      );
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Follow'));
      await settle(tester);
      expect(find.text('Requested'), findsOneWidget);
      expect(find.textContaining('They approve followers'), findsOneWidget);
    });

    testWidgets('block after confirming', (tester) async {
      useTall(tester);
      server.follows[('me', 'ann')] = FollowState.accepted;
      await tester.pumpWidget(
        communityApp(server, initial: Routes.athlete('ann')),
      );
      await settle(tester);
      await tester.tap(find.byTooltip('More'));
      await settle(tester);
      await tester.tap(find.text('Block'));
      await settle(tester);
      expect(find.text('Block Ann Rider?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Block'));
      await settle(tester);
      expect(server.blocked, contains(('me', 'ann')));
      expect(server.follows, isEmpty);
    });

    testWidgets('a hidden profile says so', (tester) async {
      server.blocked.add(('ann', 'me'));
      await tester.pumpWidget(
        communityApp(server, initial: Routes.athlete('ann')),
      );
      await settle(tester);
      expect(find.text('Profile not available'), findsOneWidget);
    });

    testWidgets('your followers list approves and declines requests', (
      tester,
    ) async {
      useTall(tester);
      server
        ..follows[('ann', 'me')] = FollowState.pending
        ..follows[('ben', 'me')] = FollowState.pending;
      await tester.pumpWidget(
        communityApp(server, initial: Routes.followers('me')),
      );
      await settle(tester);
      expect(find.text('Wants to follow you'), findsNWidgets(2));
      await tester.tap(find.widgetWithText(FilledButton, 'Approve').first);
      await settle(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Decline').first);
      await settle(tester);
      expect(server.follows.values, [FollowState.accepted]);
      expect(find.text('Wants to follow you'), findsNothing);
    });
  });

  group('notifications', () {
    testWidgets('lists what happened, answers requests, clears the badge', (
      tester,
    ) async {
      useTall(tester);
      server
        ..follows[('ben', 'me')] = FollowState.pending
        ..notes.addAll([
          AppNotification(
            id: 'n1',
            type: NotificationType.comment,
            createdAt: DateTime.utc(2026, 12, 18, 9),
            actor: ann,
            activityId: 'm1',
            activityTitle: 'Morning ride',
            commentExcerpt: 'Nice!',
          ),
          AppNotification(
            id: 'n2',
            type: NotificationType.followRequest,
            createdAt: DateTime.utc(2026, 12, 18, 8),
            actor: ben,
            requestPending: true,
          ),
        ]);
      await tester.pumpWidget(
        communityApp(server, initial: Routes.notifications),
      );
      await settle(tester);
      expect(
        find.text('Ann Rider commented on Morning ride: “Nice!”'),
        findsOneWidget,
      );
      expect(find.text('Ben Hossain asked to follow you'), findsOneWidget);
      expect(server.notes.every((n) => !n.unread), isTrue);

      await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
      await settle(tester);
      expect(server.follows[('ben', 'me')], FollowState.accepted);
      expect(find.text('Answered'), findsOneWidget);
    });
  });

  testWidgets('search finds riders and follows from the result', (
    tester,
  ) async {
    useTall(tester);
    await tester.pumpWidget(
      communityApp(server, initial: Routes.communitySearch),
    );
    await settle(tester);
    expect(find.text('Type at least 2 characters.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'ann');
    await tester.pump(CommunitySearchScreen.debounce);
    await settle(tester);
    expect(find.text('Ann Rider'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Follow'));
    await settle(tester);
    expect(server.follows[('me', 'ann')], FollowState.accepted);
  });

  group('privacy', () {
    testWidgets('add a zone on the map; maps are rebuilt', (tester) async {
      useTall(tester);
      for (var i = 0; i < 30; i++) {
        server.addCard(
          card('m$i', server.people['me']!, start: DateTime.utc(2026, 11, 1)),
        );
      }
      final map = MapStandIn([const GeoPoint(23.7806, 90.4193)]);
      await tester.pumpWidget(
        communityApp(server, initial: Routes.privacyZones, map: map),
      );
      await settle(tester);
      expect(find.text('No privacy zones yet.'), findsOneWidget);
      await tester.tap(find.text('Tap map'));
      await tester.pump();
      expect(find.text('New zone at 23.78060, 90.41930'), findsOneWidget);
      expect(map.last!.lines, hasLength(1)); // the candidate circle
      await tester.enterText(find.byType(TextField), 'Home');
      await tester.tap(find.text('Add zone'));
      await settle(tester);
      expect(server.zones.single.label, 'Home');
      expect(server.zones.single.radiusM, 300);
      expect(find.text('Home'), findsOneWidget);
      expect(server.calls.where((c) => c == 'rebuildSharedRoutes'), isNotEmpty);
      expect(server.staleRoutes, 0);
    });

    testWidgets('a failed rebuild offers to try again', (tester) async {
      useTall(tester);
      server
        ..staleRoutes = 4
        ..failOn.add('rebuildSharedRoutes');
      await tester.pumpWidget(
        communityApp(server, initial: Routes.privacyZones),
      );
      await settle(tester);
      expect(find.textContaining("don't show a map to others"), findsOneWidget);
      server.failOn.clear();
      await tester.tap(find.text('Update now'));
      await settle(tester);
      expect(find.textContaining("don't show a map to others"), findsNothing);
    });

    testWidgets('unblock from the blocked list', (tester) async {
      server.blocked.add(('me', 'ann'));
      await tester.pumpWidget(
        communityApp(server, initial: Routes.blockedPeople),
      );
      await settle(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Unblock'));
      await settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Unblock'));
      await settle(tester);
      expect(server.blocked, isEmpty);
      expect(find.text("You haven't blocked anyone"), findsOneWidget);
    });
  });

  group('pure helpers', () {
    test('socialTime', () {
      final now = DateTime(2026, 12, 18, 12);
      expect(
        socialTime(DateTime(2026, 12, 18, 6, 5), now: now),
        'Today at 06:05',
      );
      expect(
        socialTime(DateTime(2026, 12, 17, 18, 40), now: now),
        'Yesterday at 18:40',
      );
      expect(socialTime(DateTime(2026, 12, 14, 7), now: now), 'Mon 14 Dec');
      expect(socialTime(DateTime(2026, 3, 1), now: now), '1 Mar');
      expect(socialTime(DateTime(2025, 3, 1), now: now), '1 Mar 2025');
    });

    test('route sketch fits the box and keeps the shape', () {
      // 1 km east and 1 km north at 60°N: should come out square.
      const dLat = 1000 / 111195.0;
      const dLon = 1000 / (111195.0 * 0.5);
      const l = SharedLine([
        [
          GeoPoint(60, 10),
          GeoPoint(60, 10 + dLon),
          GeoPoint(60 + dLat, 10 + dLon),
        ],
      ]);
      final parts = RouteSketchPainter.project(l, const Size(300, 300));
      final pts = parts.single;
      for (final p in pts) {
        expect(p.dx, inInclusiveRange(0, 300));
        expect(p.dy, inInclusiveRange(0, 300));
      }
      final width = (pts[1].dx - pts[0].dx).abs();
      final height = (pts[2].dy - pts[1].dy).abs();
      expect(width / height, closeTo(1, 0.01));
      expect(pts[2].dy, lessThan(pts[1].dy), reason: 'north is up');
    });

    test('circleAround has the right radius', () {
      const c = GeoPoint(23.78, 90.41);
      final ring = circleAround(c, 500);
      expect(ring.first.lat, closeTo(c.lat + 500 / 111195.0, 1e-5));
      expect(ring.first.lat, ring.last.lat);
    });
  });
}
