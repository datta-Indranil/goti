import 'dart:async';

import 'package:goti/community/data/community_remote.dart';
import 'package:goti/community/domain/community_models.dart';
import 'package:goti/core/errors/app_failure.dart';

/// In-memory stand-in for the community server. It mirrors the visibility
/// rules only roughly (the real ones are tested in supabase/tests); it exists
/// so controllers and screens can be exercised without a network.
class FakeCommunity implements CommunityRemote {
  FakeCommunity({this.me = 'me'}) {
    addPerson(Person(id: me, displayName: 'Me Myself', username: 'me'));
  }

  final String me;
  final people = <String, Person>{};
  final bios = <String, String>{};
  final _cards = <ActivityCard>[];
  final follows = <(String, String), FollowState>{};
  final approvesFollowers = <String>{};
  final blocked = <(String, String)>{};
  final likes = <(String, String)>{};
  final commentsBy = <String, List<Comment>>{};
  final notes = <AppNotification>[];
  final zones = <PrivacyZone>[];
  final lines = <String, SharedLine>{};
  final reports = <(ReportTarget, ReportReason, String)>[];
  final calls = <String>[];

  /// How many hidden shared lines wait; each rebuild call clears [batchSize].
  int staleRoutes = 0;
  int batchSize = 25;

  /// Method names that fail with [failure] until removed.
  final failOn = <String>{};
  AppFailure failure = const NetworkFailure();

  /// When set, calls named here wait for it to complete (to observe
  /// optimistic UI).
  final gates = <String, Completer<void>>{};

  var _ids = 0;
  String _id(String prefix) => '$prefix-${++_ids}';

  Future<void> _enter(String name) async {
    calls.add(name);
    final gate = gates[name];
    if (gate != null) await gate.future;
    if (failOn.contains(name)) throw failure;
  }

  void addPerson(Person p, {String? bio}) {
    people[p.id] = p;
    if (bio != null) bios[p.id] = bio;
  }

  void addCard(ActivityCard c, {SharedLine? line}) {
    _cards.add(c);
    if (line != null) lines[c.id] = line;
  }

  bool _isBlocked(String a, String b) =>
      blocked.contains((a, b)) || blocked.contains((b, a));

  bool _canSee(ActivityCard c) {
    if (c.author.id == me) return true;
    if (_isBlocked(c.author.id, me)) return false;
    return switch (c.visibility) {
      'public' => true,
      'followers' => follows[(me, c.author.id)] == FollowState.accepted,
      _ => false,
    };
  }

  ActivityCard _live(ActivityCard c) => c.copyWith(
    likeCount: likes.where((l) => l.$1 == c.id).length,
    likedByMe: likes.contains((c.id, me)),
    commentCount: (commentsBy[c.id] ?? const []).length,
  );

  int _compare(ActivityCard a, ActivityCard b) {
    final t = b.startTime.compareTo(a.startTime);
    return t != 0 ? t : b.id.compareTo(a.id);
  }

  @override
  Future<List<ActivityCard>> feed({
    String? userId,
    ActivityCard? after,
    int limit = 20,
  }) async {
    await _enter('feed');
    final list = _cards.where(_canSee).where((c) {
      if (userId != null) return c.author.id == userId;
      return c.author.id == me ||
          follows[(me, c.author.id)] == FollowState.accepted;
    }).toList()..sort(_compare);
    final start = after == null
        ? 0
        : list.indexWhere((c) => _compare(after, c) < 0);
    if (start < 0) return const [];
    return list.skip(start).take(limit).map(_live).toList();
  }

  @override
  Future<ActivityCard?> activity(String id) async {
    await _enter('activity');
    final c = _cards.where((c) => c.id == id && _canSee(c)).firstOrNull;
    return c == null ? null : _live(c);
  }

  @override
  Future<Map<String, SharedLine>> sharedLines(
    List<String> ids, {
    bool thumbnail = true,
  }) async {
    await _enter('sharedLines');
    return {
      for (final id in ids)
        if (lines[id] != null && _cards.any((c) => c.id == id && _canSee(c)))
          id: lines[id]!,
    };
  }

  @override
  Future<void> like(String activityId) async {
    await _enter('like');
    likes.add((activityId, me));
  }

  @override
  Future<void> unlike(String activityId) async {
    await _enter('unlike');
    likes.remove((activityId, me));
  }

  @override
  Future<List<Person>> likers(String activityId) async {
    await _enter('likers');
    return [
      for (final l in likes)
        if (l.$1 == activityId && people[l.$2] != null) people[l.$2]!,
    ];
  }

  @override
  Future<List<Comment>> comments(String activityId) async {
    await _enter('comments');
    return [
      for (final c in commentsBy[activityId] ?? const <Comment>[])
        if (!_isBlocked(c.author.id, me)) c,
    ];
  }

  @override
  Future<void> addComment(String activityId, String body) async {
    await _enter('addComment');
    final owner = _cards.firstWhere((c) => c.id == activityId).author.id;
    (commentsBy[activityId] ??= []).add(
      Comment(
        id: _id('comment'),
        activityId: activityId,
        author: people[me]!,
        body: body,
        createdAt: DateTime.utc(2026, 12, 18, 9, _ids),
        canDelete: true,
      ),
    );
    if (owner != me) {
      notes.insert(
        0,
        AppNotification(
          id: _id('note'),
          type: NotificationType.comment,
          createdAt: DateTime.utc(2026, 12, 18, 9),
          actor: people[me],
          activityId: activityId,
          commentExcerpt: body,
        ),
      );
    }
  }

  @override
  Future<void> deleteComment(String commentId) async {
    await _enter('deleteComment');
    for (final list in commentsBy.values) {
      list.removeWhere((c) => c.id == commentId);
    }
  }

  int _count(bool Function((String, String) k, FollowState s) test) =>
      follows.entries.where((e) => test(e.key, e.value)).length;

  @override
  Future<ProfileCard?> profile(String userId) async {
    await _enter('profile');
    final p = people[userId];
    if (p == null || (userId != me && _isBlocked(userId, me))) return null;
    final visible = _cards.where((c) => c.author.id == userId && _canSee(c));
    return ProfileCard(
      person: p,
      bio: bios[userId],
      joined: DateTime.utc(2026, 1, 5),
      followerCount: _count(
        (k, s) => k.$2 == userId && s == FollowState.accepted,
      ),
      followingCount: _count(
        (k, s) => k.$1 == userId && s == FollowState.accepted,
      ),
      activityCount: visible.length,
      totalDistanceM: visible.fold(0, (a, c) => a + c.distanceM),
      iFollow: follows[(me, userId)] ?? FollowState.none,
      followsMe: follows[(userId, me)] ?? FollowState.none,
      pendingRequestCount: userId == me
          ? _count((k, s) => k.$2 == me && s == FollowState.pending)
          : 0,
      isMe: userId == me,
    );
  }

  @override
  Future<List<PersonRow>> search(String query) async {
    await _enter('search');
    final q = query.toLowerCase();
    return [
      for (final p in people.values)
        if (p.id != me &&
            !_isBlocked(p.id, me) &&
            ((p.username ?? '').startsWith(q) ||
                p.displayName.toLowerCase().contains(q)))
          PersonRow(p, iFollow: follows[(me, p.id)] ?? FollowState.none),
    ];
  }

  @override
  Future<List<FollowEntry>> followList(
    String userId,
    FollowListKind kind, {
    int offset = 0,
  }) async {
    await _enter('followList');
    final rows = <FollowEntry>[];
    for (final e in follows.entries) {
      final (follower, followee) = e.key;
      final other = kind == FollowListKind.followers ? follower : followee;
      final owner = kind == FollowListKind.followers ? followee : follower;
      if (owner != userId) continue;
      if (userId != me && e.value != FollowState.accepted) continue;
      rows.add(
        FollowEntry(
          person: people[other]!,
          status: e.value,
          since: DateTime.utc(2026, 12, 1),
          iFollow: follows[(me, other)] ?? FollowState.none,
        ),
      );
    }
    rows.sort(
      (a, b) => (b.status == FollowState.pending ? 1 : 0).compareTo(
        a.status == FollowState.pending ? 1 : 0,
      ),
    );
    return rows;
  }

  @override
  Future<FollowState> follow(String userId) async {
    await _enter('follow');
    if (_isBlocked(userId, me)) {
      throw const ValidationFailure("You don't have permission to do that.");
    }
    return follows[(me, userId)] ??= approvesFollowers.contains(userId)
        ? FollowState.pending
        : FollowState.accepted;
  }

  @override
  Future<void> unfollow(String userId) async {
    await _enter('unfollow');
    follows.remove((me, userId));
  }

  @override
  Future<void> approveFollower(String followerId) async {
    await _enter('approveFollower');
    if (follows[(followerId, me)] == FollowState.pending) {
      follows[(followerId, me)] = FollowState.accepted;
    }
  }

  @override
  Future<void> removeFollower(String followerId) async {
    await _enter('removeFollower');
    follows.remove((followerId, me));
  }

  @override
  Future<void> block(String userId) async {
    await _enter('block');
    blocked.add((me, userId));
    follows
      ..remove((me, userId))
      ..remove((userId, me));
    notes.removeWhere((n) => n.actor?.id == userId);
  }

  @override
  Future<void> unblock(String userId) async {
    await _enter('unblock');
    blocked.remove((me, userId));
  }

  @override
  Future<List<Person>> blockedUsers() async {
    await _enter('blockedUsers');
    return [
      for (final b in blocked)
        if (b.$1 == me) people[b.$2]!,
    ];
  }

  @override
  Future<void> report(
    ReportTarget target,
    ReportReason reason,
    String details,
  ) async {
    await _enter('report');
    reports.add((target, reason, details));
  }

  @override
  Future<List<AppNotification>> notifications({AppNotification? after}) async {
    await _enter('notifications');
    final start = after == null ? 0 : notes.indexOf(after) + 1;
    return notes.skip(start).take(30).toList();
  }

  @override
  Future<int> unreadCount() async {
    await _enter('unreadCount');
    return notes.where((n) => n.unread).length;
  }

  @override
  Future<void> markAllRead({DateTime? upTo}) async {
    await _enter('markAllRead');
    for (var i = 0; i < notes.length; i++) {
      if (notes[i].unread &&
          (upTo == null || !notes[i].createdAt.isAfter(upTo))) {
        notes[i] = notes[i].copyWith(readAt: DateTime.utc(2026, 12, 18));
      }
    }
  }

  @override
  Future<List<PrivacyZone>> privacyZones() async {
    await _enter('privacyZones');
    return List.of(zones);
  }

  @override
  Future<void> addPrivacyZone(PrivacyZone zone) async {
    await _enter('addPrivacyZone');
    zones.add(
      PrivacyZone(
        id: _id('zone'),
        label: zone.label,
        latitude: zone.latitude,
        longitude: zone.longitude,
        radiusM: zone.radiusM,
      ),
    );
    staleRoutes = _cards.where((c) => c.author.id == me).length;
  }

  @override
  Future<void> deletePrivacyZone(String id) async {
    await _enter('deletePrivacyZone');
    zones.removeWhere((z) => z.id == id);
    staleRoutes = _cards.where((c) => c.author.id == me).length;
  }

  @override
  Future<int> rebuildSharedRoutes({int batch = 25}) async {
    await _enter('rebuildSharedRoutes');
    staleRoutes = (staleRoutes - batchSize).clamp(0, 1 << 30);
    return staleRoutes;
  }

  @override
  String? avatarUrl(String? path) => null;

  @override
  Future<Map<String, String>> photoUrls(List<String> paths) async {
    await _enter('photoUrls');
    return {for (final p in paths) p: 'https://photos.invalid/$p'};
  }
}

/// A finished ride card for tests.
ActivityCard card(
  String id,
  Person author, {
  required DateTime start,
  String visibility = 'public',
  double distanceM = 21500,
  String? title,
  List<String> photos = const [],
}) => ActivityCard(
  id: id,
  author: author,
  title: title ?? 'Ride $id',
  startTime: start,
  elapsedS: 3900,
  movingS: 3600,
  distanceM: distanceM,
  averageSpeedMps: distanceM / 3600,
  maxSpeedMps: 11.2,
  elevationGainM: 140,
  visibility: visibility,
  photoPaths: photos,
);
