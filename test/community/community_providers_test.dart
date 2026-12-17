import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/community/application/community_providers.dart';
import 'package:goti/community/domain/community_models.dart';
import 'package:goti/core/errors/app_failure.dart';
import 'package:goti/features/auth/application/auth_providers.dart';

import '../helpers/fake_community.dart';

const ann = Person(id: 'ann', displayName: 'Ann Rider', username: 'ann_rider');
const ben = Person(id: 'ben', displayName: 'Ben Hossain', username: 'ben100');

void main() {
  late FakeCommunity server;
  late ProviderContainer c;

  setUp(() {
    server = FakeCommunity()
      ..addPerson(ann)
      ..addPerson(ben);
    c = ProviderContainer(
      overrides: [
        communityRemoteProvider.overrideWithValue(server),
        currentUserIdProvider.overrideWithValue('me'),
      ],
    );
    addTearDown(c.dispose);
  });

  group('SharedLine.parse', () {
    test('LineString and MultiLineString, lon/lat order', () {
      final one = SharedLine.parse(
        '{"type":"LineString","coordinates":[[90.41,23.78],[90.42,23.79]]}',
      )!;
      expect(one.parts, hasLength(1));
      expect(one.parts.first.first.lat, 23.78);
      expect(one.parts.first.first.lon, 90.41);
      final two = SharedLine.parse(
        '{"type":"MultiLineString","coordinates":'
        '[[[90.41,23.78],[90.42,23.79]],[[90.5,23.9],[90.51,23.91]]]}',
      )!;
      expect(two.parts, hasLength(2));
    });

    test('rejects junk, points and one-point parts', () {
      expect(SharedLine.parse(null), isNull);
      expect(SharedLine.parse('not json'), isNull);
      expect(SharedLine.parse('{"type":"Point","coordinates":[1,2]}'), isNull);
      expect(
        SharedLine.parse('{"type":"LineString","coordinates":[[1,2]]}'),
        isNull,
      );
    });
  });

  group('feed', () {
    test('pages newest first without duplicates', () async {
      server.follows[('me', 'ann')] = FollowState.accepted;
      for (var i = 0; i < 25; i++) {
        server.addCard(
          card(
            'a$i',
            ann,
            start: DateTime.utc(2026, 12, 1).add(Duration(hours: i)),
          ),
        );
      }
      final first = await c.read(feedProvider(null).future);
      expect(first.items, hasLength(20));
      expect(first.items.first.id, 'a24');
      expect(first.hasMore, isTrue);

      await c.read(feedProvider(null).notifier).loadMore();
      final all = c.read(feedProvider(null)).value!;
      expect(all.items, hasLength(25));
      expect(all.items.map((e) => e.id).toSet(), hasLength(25));
      expect(all.hasMore, isFalse);
    });

    test('a failed sketch request still shows the cards', () async {
      server
        ..follows[('me', 'ann')] = FollowState.accepted
        ..addCard(card('a1', ann, start: DateTime.utc(2026, 12, 1)))
        ..failOn.add('sharedLines');
      final feed = await c.read(feedProvider(null).future);
      expect(feed.items, hasLength(1));
      expect(feed.lines, isEmpty);
    });

    test('a failed next page keeps what is shown and reports it', () async {
      server.follows[('me', 'ann')] = FollowState.accepted;
      for (var i = 0; i < 20; i++) {
        server.addCard(
          card(
            'a$i',
            ann,
            start: DateTime.utc(2026, 12, 1).add(Duration(hours: i)),
          ),
        );
      }
      await c.read(feedProvider(null).future);
      server.failOn.add('feed');
      await c.read(feedProvider(null).notifier).loadMore();
      final s = c.read(feedProvider(null)).value!;
      expect(s.items, hasLength(20));
      expect(s.moreError, isA<NetworkFailure>());
    });
  });

  group('likes', () {
    setUp(() {
      server
        ..follows[('me', 'ann')] = FollowState.accepted
        ..addCard(card('a1', ann, start: DateTime.utc(2026, 12, 1)));
    });

    test('show at once, then agree with the server', () async {
      final feed = await c.read(feedProvider(null).future);
      final gate = server.gates['like'] = Completer<void>();
      final pending = c.read(likesProvider.notifier).toggle(feed.items.first);
      final shown = c.read(likesProvider.notifier).effective(feed.items.first);
      expect(shown.liked, isTrue);
      expect(shown.count, 1);
      gate.complete();
      expect(await pending, isNull);
      expect(server.likes, contains(('a1', 'me')));
      expect(c.read(feedProvider(null)).value!.items.first.likeCount, 1);
    });

    test('are put back when the server refuses', () async {
      final feed = await c.read(feedProvider(null).future);
      server.failOn.add('like');
      final failure = await c
          .read(likesProvider.notifier)
          .toggle(feed.items.first);
      expect(failure, isA<NetworkFailure>());
      final shown = c.read(likesProvider.notifier).effective(feed.items.first);
      expect(shown.liked, isFalse);
      expect(shown.count, 0);
    });
  });

  group('comments', () {
    setUp(() {
      server.addCard(card('a1', ann, start: DateTime.utc(2026, 12, 1)));
      // Kept alive by the activity page in the app.
      c.listen(commentsProvider('a1'), (_, _) {});
    });

    test('add trims, refreshes and rejects empty or too long text', () async {
      final notifier = c.read(commentsProvider('a1').notifier);
      await c.read(commentsProvider('a1').future);
      expect(await notifier.add('   '), isA<ValidationFailure>());
      expect(await notifier.add('x' * 1001), isA<ValidationFailure>());
      expect(await notifier.add('  Great ride!  '), isNull);
      final list = c.read(commentsProvider('a1')).value!;
      expect(list.single.body, 'Great ride!');
      expect(server.notes.first.type, NotificationType.comment);
    });

    test('delete is optimistic and comes back on failure', () async {
      final notifier = c.read(commentsProvider('a1').notifier);
      await c.read(commentsProvider('a1').future);
      await notifier.add('First');
      final comment = c.read(commentsProvider('a1')).value!.single;
      server.failOn.add('deleteComment');
      expect(await notifier.delete(comment), isA<NetworkFailure>());
      expect(c.read(commentsProvider('a1')).value, hasLength(1));
      server.failOn.clear();
      expect(await notifier.delete(comment), isNull);
      expect(c.read(commentsProvider('a1')).value, isEmpty);
    });
  });

  group('people', () {
    test('following someone who approves followers leaves a request', () async {
      server.approvesFollowers.add('ann');
      final actions = c.read(peopleActionsProvider);
      expect(await actions.follow('ann'), isNull);
      final card = await c.read(profileCardProvider('ann').future);
      expect(card!.iFollow, FollowState.pending);
      expect(await actions.unfollow('ann'), isNull);
      expect(
        (await c.read(profileCardProvider('ann').future))!.iFollow,
        FollowState.none,
      );
    });

    test('blocking removes the person from the feed and the follow', () async {
      server
        ..follows[('me', 'ann')] = FollowState.accepted
        ..addCard(card('a1', ann, start: DateTime.utc(2026, 12, 1)));
      await c.read(feedProvider(null).future);
      expect(await c.read(peopleActionsProvider).block('ann'), isNull);
      expect(c.read(feedProvider(null)).value!.items, isEmpty);
      expect(server.follows, isEmpty);
      expect(await c.read(blockedUsersProvider.future), [ann]);
    });

    test('reports carry the target, reason and trimmed details', () async {
      final f = await c
          .read(peopleActionsProvider)
          .report(
            const ReportTarget(activityId: 'a1'),
            ReportReason.fakeActivity,
            'drove a car',
          );
      expect(f, isNull);
      expect(server.reports.single.$2, ReportReason.fakeActivity);
      expect(
        await c
            .read(peopleActionsProvider)
            .report(
              const ReportTarget(userId: 'ann'),
              ReportReason.spam,
              'x' * 1001,
            ),
        isA<ValidationFailure>(),
      );
    });

    test('search needs two characters', () async {
      expect(await c.read(searchProvider('a').future), isEmpty);
      expect(server.calls, isNot(contains('search')));
      final rows = await c.read(searchProvider('an').future);
      expect(rows.single.person.id, 'ann');
    });
  });

  group('notifications', () {
    test('approve a request from the inbox; decline removes it', () async {
      server
        ..follows[('ann', 'me')] = FollowState.pending
        ..follows[('ben', 'me')] = FollowState.pending
        ..notes.addAll([
          AppNotification(
            id: 'n1',
            type: NotificationType.followRequest,
            createdAt: DateTime.utc(2026, 12, 18, 8),
            actor: ann,
            requestPending: true,
          ),
          AppNotification(
            id: 'n2',
            type: NotificationType.followRequest,
            createdAt: DateTime.utc(2026, 12, 18, 7),
            actor: ben,
            requestPending: true,
          ),
        ]);
      final inbox = await c.read(notificationsProvider.future);
      final n = c.read(notificationsProvider.notifier);
      expect(await n.answerRequest(inbox.items[0], approve: true), isNull);
      expect(await n.answerRequest(inbox.items[1], approve: false), isNull);
      expect(server.follows[('ann', 'me')], FollowState.accepted);
      expect(server.follows.containsKey(('ben', 'me')), isFalse);
      final now = c.read(notificationsProvider).value!.items;
      expect(now.map((e) => e.id), ['n1']);
      expect(now.single.requestPending, isFalse);
    });

    test('mark all read clears the badge', () async {
      server.notes.add(
        AppNotification(
          id: 'n1',
          type: NotificationType.like,
          createdAt: DateTime.utc(2026, 12, 18),
          actor: ann,
        ),
      );
      expect(await c.read(unreadCountProvider.future), 1);
      await c.read(notificationsProvider.future);
      await c.read(notificationsProvider.notifier).markAllRead();
      expect(await c.read(unreadCountProvider.future), 0);
      expect(c.read(notificationsProvider).value!.items.single.unread, isFalse);
    });
  });

  group('privacy zones', () {
    test('adding a zone rebuilds shared lines in batches until done', () async {
      for (var i = 0; i < 60; i++) {
        server.addCard(
          card('m$i', server.people['me']!, start: DateTime.utc(2026, 11, 1)),
        );
      }
      // Kept alive by the screen in the app.
      c.listen(privacyZonesProvider, (_, _) {});
      await c.read(privacyZonesProvider.future);
      final f = await c
          .read(privacyZonesProvider.notifier)
          .add(
            const PrivacyZone(latitude: 23.78, longitude: 90.41, radiusM: 300),
          );
      expect(f, isNull);
      // Let the background rebuild finish.
      for (
        var i = 0;
        i < 10 && c.read(sharedRoutesRebuilderProvider).running;
        i++
      ) {
        await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(Duration.zero);
      expect(
        server.calls.where((x) => x == 'rebuildSharedRoutes'),
        hasLength(3),
      );
      expect(c.read(sharedRoutesRebuilderProvider).remaining, 0);
      expect(c.read(privacyZonesProvider).value, hasLength(1));
    });

    test('radius outside 100 m – 2 km is refused before any request', () async {
      await c.read(privacyZonesProvider.future);
      final f = await c
          .read(privacyZonesProvider.notifier)
          .add(const PrivacyZone(latitude: 0, longitude: 0, radiusM: 50));
      expect(f, isA<ValidationFailure>());
      expect(server.calls, isNot(contains('addPrivacyZone')));
    });

    test('a failed rebuild is reported and can be retried', () async {
      server
        ..staleRoutes = 10
        ..failOn.add('rebuildSharedRoutes');
      await c.read(sharedRoutesRebuilderProvider.notifier).run();
      expect(
        c.read(sharedRoutesRebuilderProvider).error,
        isA<NetworkFailure>(),
      );
      server.failOn.clear();
      await c.read(sharedRoutesRebuilderProvider.notifier).run();
      final s = c.read(sharedRoutesRebuilderProvider);
      expect(s.error, isNull);
      expect(s.remaining, 0);
    });
  });

  test('without an account Community has no remote', () {
    final guest = ProviderContainer(
      overrides: [currentUserIdProvider.overrideWithValue(null)],
    );
    addTearDown(guest.dispose);
    expect(guest.read(communityRemoteProvider), isNull);
  });
}
