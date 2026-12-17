import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../core/errors/app_failure.dart';
import '../../core/providers.dart';
import '../../features/auth/application/auth_providers.dart';
import '../data/community_remote.dart';
import '../domain/community_models.dart';

final _log = Logger('community');

/// Null when this build has no server or nobody is signed in: Community
/// needs an account.
final communityRemoteProvider = Provider<CommunityRemote?>((ref) {
  final client = ref.watch(supabaseClientProvider);
  final userId = ref.watch(currentUserIdProvider);
  if (client == null || userId == null) return null;
  return SupabaseCommunityRemote(client);
});

CommunityRemote _require(Ref ref) =>
    ref.read(communityRemoteProvider) ??
    (throw const AuthFailure('Sign in to use Community.'));

// ---------------------------------------------------------------------------
// Feed
// ---------------------------------------------------------------------------

class FeedState {
  const FeedState({
    this.items = const [],
    this.lines = const {},
    this.hasMore = true,
    this.loadingMore = false,
    this.moreError,
  });

  final List<ActivityCard> items;

  /// Privacy-trimmed thumbnails by activity id (missing: nothing to draw).
  final Map<String, SharedLine> lines;
  final bool hasMore;
  final bool loadingMore;
  final AppFailure? moreError;

  FeedState copyWith({
    List<ActivityCard>? items,
    Map<String, SharedLine>? lines,
    bool? hasMore,
    bool? loadingMore,
    AppFailure? moreError,
    bool clearError = false,
  }) => FeedState(
    items: items ?? this.items,
    lines: lines ?? this.lines,
    hasMore: hasMore ?? this.hasMore,
    loadingMore: loadingMore ?? this.loadingMore,
    moreError: clearError ? null : (moreError ?? this.moreError),
  );
}

/// The home feed (null) or one person's activities, newest first, in pages.
class FeedController extends AsyncNotifier<FeedState> {
  FeedController(this.userId);

  final String? userId;
  static const pageSize = 20;

  @override
  Future<FeedState> build() async {
    ref.watch(communityRemoteProvider);
    final remote = _require(ref);
    final items = await remote.feed(userId: userId, limit: pageSize);
    return FeedState(
      items: items,
      lines: await _lines(remote, items),
      hasMore: items.length == pageSize,
    );
  }

  /// Lines are decoration: a failure leaves the cards without a sketch.
  Future<Map<String, SharedLine>> _lines(
    CommunityRemote remote,
    List<ActivityCard> items,
  ) async {
    if (items.isEmpty) return const {};
    try {
      return await remote.sharedLines([for (final c in items) c.id]);
    } on AppFailure catch (e) {
      _log.fine('Route sketches unavailable: $e');
      return const {};
    }
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null ||
        !current.hasMore ||
        current.loadingMore ||
        current.items.isEmpty) {
      return;
    }
    state = AsyncData(current.copyWith(loadingMore: true, clearError: true));
    try {
      final remote = _require(ref);
      final next = await remote.feed(
        userId: userId,
        after: current.items.last,
        limit: pageSize,
      );
      final lines = await _lines(remote, next);
      if (!ref.mounted) return;
      final known = {for (final c in current.items) c.id};
      state = AsyncData(
        current.copyWith(
          items: [
            ...current.items,
            ...next.where((c) => !known.contains(c.id)),
          ],
          lines: {...current.lines, ...lines},
          hasMore: next.length == pageSize,
          loadingMore: false,
        ),
      );
    } on AppFailure catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(loadingMore: false, moreError: e));
    }
  }

  /// Keeps counts in step after a like or comment elsewhere.
  void patch(String id, ActivityCard Function(ActivityCard) change) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        items: [for (final c in current.items) c.id == id ? change(c) : c],
      ),
    );
  }

  void removeAuthor(String authorId) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        items: current.items.where((c) => c.author.id != authorId).toList(),
      ),
    );
  }
}

final feedProvider =
    AsyncNotifierProvider.family<FeedController, FeedState, String?>(
      FeedController.new,
    );

// ---------------------------------------------------------------------------
// One activity
// ---------------------------------------------------------------------------

final activityCardProvider = FutureProvider.autoDispose
    .family<ActivityCard?, String>((ref, id) => _require(ref).activity(id));

/// The full (still privacy-trimmed) line for the activity page.
final sharedLineProvider = FutureProvider.autoDispose
    .family<SharedLine?, String>((ref, id) async {
      final lines = await _require(ref).sharedLines([id], thumbnail: false);
      return lines[id];
    });

final photoUrlsProvider = FutureProvider.autoDispose
    .family<Map<String, String>, String>((ref, joinedPaths) async {
      if (joinedPaths.isEmpty) return const {};
      return _require(ref).photoUrls(joinedPaths.split('\n'));
    });

final likersProvider = FutureProvider.autoDispose.family<List<Person>, String>(
  (ref, id) => _require(ref).likers(id),
);

/// Like state the user changed in this session, shown at once and kept until
/// the server agrees (or put back when it refuses).
class LikeOverride {
  const LikeOverride({required this.liked, required this.count});
  final bool liked;
  final int count;
}

class LikesController extends Notifier<Map<String, LikeOverride>> {
  @override
  Map<String, LikeOverride> build() {
    ref.watch(communityRemoteProvider);
    return const {};
  }

  LikeOverride effective(ActivityCard c) =>
      state[c.id] ?? LikeOverride(liked: c.likedByMe, count: c.likeCount);

  /// Optimistic. Returns the failure (and restores the old state) when the
  /// server refuses.
  Future<AppFailure?> toggle(ActivityCard card) async {
    final before = effective(card);
    final after = LikeOverride(
      liked: !before.liked,
      count: (before.count + (before.liked ? -1 : 1)).clamp(0, 1 << 30),
    );
    state = {...state, card.id: after};
    try {
      final remote = _require(ref);
      if (after.liked) {
        await remote.like(card.id);
      } else {
        await remote.unlike(card.id);
      }
      _patchFeeds(card, after);
      return null;
    } on AppFailure catch (e) {
      if (ref.mounted) state = {...state, card.id: before};
      return e;
    }
  }

  /// The home feed and the author's profile feed show the same card.
  void _patchFeeds(ActivityCard card, LikeOverride o) {
    for (final user in <String?>[null, card.author.id]) {
      if (ref.read(feedProvider(user).exists)) {
        ref
            .read(feedProvider(user).notifier)
            .patch(
              card.id,
              (c) => c.copyWith(likedByMe: o.liked, likeCount: o.count),
            );
      }
    }
  }
}

final likesProvider =
    NotifierProvider<LikesController, Map<String, LikeOverride>>(
      LikesController.new,
    );

// ---------------------------------------------------------------------------
// Comments
// ---------------------------------------------------------------------------

class CommentsController extends AsyncNotifier<List<Comment>> {
  CommentsController(this.activityId);

  final String activityId;
  static const maxLength = 1000;

  @override
  Future<List<Comment>> build() {
    ref.watch(communityRemoteProvider);
    return _require(ref).comments(activityId);
  }

  /// Returns null on success, else the failure (the text stays in the box).
  Future<AppFailure?> add(String body) async {
    final text = body.trim();
    if (text.isEmpty) return const ValidationFailure('Write something first.');
    if (text.length > maxLength) {
      return const ValidationFailure(
        'Comments can be up to $maxLength characters.',
      );
    }
    try {
      final remote = _require(ref);
      await remote.addComment(activityId, text);
      final fresh = await remote.comments(activityId);
      if (!ref.mounted) return null;
      state = AsyncData(fresh);
      _patchCount(fresh.length);
      return null;
    } on AppFailure catch (e) {
      return e;
    }
  }

  Future<AppFailure?> delete(Comment comment) async {
    final before = state.value ?? const <Comment>[];
    state = AsyncData(before.where((c) => c.id != comment.id).toList());
    try {
      await _require(ref).deleteComment(comment.id);
      _patchCount(before.length - 1);
      return null;
    } on AppFailure catch (e) {
      if (ref.mounted) state = AsyncData(before);
      return e;
    }
  }

  void _patchCount(int n) {
    if (ref.read(feedProvider(null).exists)) {
      ref
          .read(feedProvider(null).notifier)
          .patch(activityId, (c) => c.copyWith(commentCount: n));
    }
  }
}

final commentsProvider = AsyncNotifierProvider.autoDispose
    .family<CommentsController, List<Comment>, String>(CommentsController.new);

// ---------------------------------------------------------------------------
// People
// ---------------------------------------------------------------------------

final profileCardProvider = FutureProvider.autoDispose
    .family<ProfileCard?, String>((ref, id) => _require(ref).profile(id));

/// The signed-in user's own card (counts, pending requests).
final myProfileCardProvider = FutureProvider.autoDispose<ProfileCard?>((
  ref,
) async {
  final me = ref.watch(currentUserIdProvider);
  if (me == null || ref.watch(communityRemoteProvider) == null) return null;
  return ref.watch(profileCardProvider(me).future);
});

final followListProvider = FutureProvider.autoDispose
    .family<List<FollowEntry>, (String, FollowListKind)>(
      (ref, args) => _require(ref).followList(args.$1, args.$2),
    );

final searchProvider = FutureProvider.autoDispose
    .family<List<PersonRow>, String>((ref, query) async {
      final q = query.trim();
      if (q.length < 2) return const [];
      return _require(ref).search(q);
    });

final blockedUsersProvider = FutureProvider.autoDispose<List<Person>>(
  (ref) => _require(ref).blockedUsers(),
);

/// Follow, approve, block, report. Each returns null on success or the
/// failure, and refreshes whatever shows the relationship.
class PeopleActions {
  PeopleActions(this._ref);

  final Ref _ref;

  Future<AppFailure?> _run(
    Future<void> Function(CommunityRemote r) action, {
    String? person,
    bool feed = false,
  }) async {
    try {
      await action(_require(_ref));
    } on AppFailure catch (e) {
      return e;
    }
    final me = _ref.read(currentUserIdProvider);
    if (person != null) _ref.invalidate(profileCardProvider(person));
    if (me != null) _ref.invalidate(profileCardProvider(me));
    _ref.invalidate(followListProvider);
    _ref.invalidate(searchProvider);
    if (feed) _ref.invalidate(feedProvider(null));
    return null;
  }

  Future<AppFailure?> follow(String userId) =>
      _run((r) => r.follow(userId), person: userId, feed: true);

  Future<AppFailure?> unfollow(String userId) =>
      _run((r) => r.unfollow(userId), person: userId, feed: true);

  Future<AppFailure?> approve(String followerId) =>
      _run((r) => r.approveFollower(followerId), person: followerId);

  Future<AppFailure?> removeFollower(String followerId) =>
      _run((r) => r.removeFollower(followerId), person: followerId);

  Future<AppFailure?> block(String userId) async {
    final failure = await _run((r) => r.block(userId), person: userId);
    if (failure == null) {
      _ref.invalidate(blockedUsersProvider);
      if (_ref.read(feedProvider(null).exists)) {
        _ref.read(feedProvider(null).notifier).removeAuthor(userId);
      }
      _ref.invalidate(notificationsProvider);
    }
    return failure;
  }

  Future<AppFailure?> unblock(String userId) async {
    final failure = await _run((r) => r.unblock(userId), person: userId);
    if (failure == null) _ref.invalidate(blockedUsersProvider);
    return failure;
  }

  Future<AppFailure?> report(
    ReportTarget target,
    ReportReason reason,
    String details,
  ) async {
    if (details.trim().length > 1000) {
      return const ValidationFailure('Keep the details under 1000 characters.');
    }
    try {
      await _require(_ref).report(target, reason, details);
      return null;
    } on AppFailure catch (e) {
      return e;
    }
  }
}

final peopleActionsProvider = Provider<PeopleActions>(PeopleActions.new);

// ---------------------------------------------------------------------------
// Notifications (in-app; refreshed when Community is opened or pulled)
// ---------------------------------------------------------------------------

class NotificationsState {
  const NotificationsState(this.items, {this.hasMore = true});
  final List<AppNotification> items;
  final bool hasMore;
}

class NotificationsController extends AsyncNotifier<NotificationsState> {
  static const pageSize = 30;

  @override
  Future<NotificationsState> build() async {
    ref.watch(communityRemoteProvider);
    final items = await _require(ref).notifications();
    return NotificationsState(items, hasMore: items.length == pageSize);
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.items.isEmpty) return;
    try {
      final next = await _require(ref).notifications(after: current.items.last);
      if (!ref.mounted) return;
      state = AsyncData(
        NotificationsState([
          ...current.items,
          ...next,
        ], hasMore: next.length == pageSize),
      );
    } on AppFailure catch (e) {
      _log.fine('More notifications failed: $e');
    }
  }

  Future<void> markAllRead() async {
    final current = state.value;
    try {
      await _require(ref).markAllRead();
    } on AppFailure catch (e) {
      _log.fine('Mark read failed: $e');
      return;
    }
    ref.invalidate(unreadCountProvider);
    if (current == null || !ref.mounted) return;
    final now = DateTime.now().toUtc();
    state = AsyncData(
      NotificationsState([
        for (final n in current.items) n.unread ? n.copyWith(readAt: now) : n,
      ], hasMore: current.hasMore),
    );
  }

  /// Opening the inbox counts as reading what was loaded: the badge clears,
  /// but rows stay highlighted until the next visit.
  Future<void> markSeen() async {
    final items = state.value?.items;
    if (items == null || !items.any((n) => n.unread)) return;
    try {
      await _require(ref).markAllRead(upTo: items.first.createdAt);
    } on AppFailure catch (e) {
      _log.fine('Mark seen failed: $e');
      return;
    }
    ref.invalidate(unreadCountProvider);
  }

  /// Approve or decline a follow request from the inbox.
  Future<AppFailure?> answerRequest(
    AppNotification n, {
    required bool approve,
  }) async {
    final actor = n.actor;
    if (actor == null) return null;
    final actions = ref.read(peopleActionsProvider);
    final failure = approve
        ? await actions.approve(actor.id)
        : await actions.removeFollower(actor.id);
    if (failure != null || !ref.mounted) return failure;
    final current = state.value;
    if (current != null) {
      state = AsyncData(
        NotificationsState([
          for (final m in current.items)
            if (m.id == n.id) ...[
              if (approve) m.copyWith(requestPending: false),
            ] else
              m,
        ], hasMore: current.hasMore),
      );
    }
    return null;
  }
}

final notificationsProvider =
    AsyncNotifierProvider<NotificationsController, NotificationsState>(
      NotificationsController.new,
    );

final unreadCountProvider = FutureProvider<int>((ref) async {
  final remote = ref.watch(communityRemoteProvider);
  if (remote == null) return 0;
  try {
    return await remote.unreadCount();
  } on AppFailure {
    return 0;
  }
});

// ---------------------------------------------------------------------------
// Privacy zones and the shared-route rebuild
// ---------------------------------------------------------------------------

class RebuildState {
  const RebuildState({this.running = false, this.remaining, this.error});
  final bool running;

  /// Rides whose shared line is hidden until rebuilt; null before the first
  /// answer from the server.
  final int? remaining;
  final AppFailure? error;
}

/// After a privacy change the server hides every shared line of the user at
/// once; this redraws them in batches until none are left. Safe to call any
/// time (answers 0 at once when nothing is waiting).
class SharedRoutesRebuilder extends Notifier<RebuildState> {
  static const maxBatches = 2000;

  @override
  RebuildState build() {
    ref.watch(communityRemoteProvider);
    return const RebuildState();
  }

  Future<void> run() async {
    if (state.running) return;
    final remote = ref.read(communityRemoteProvider);
    if (remote == null) return;
    state = RebuildState(running: true, remaining: state.remaining);
    try {
      for (var i = 0; i < maxBatches; i++) {
        final left = await remote.rebuildSharedRoutes();
        if (!ref.mounted) return;
        state = RebuildState(running: left > 0, remaining: left);
        if (left == 0) return;
      }
      state = RebuildState(remaining: state.remaining);
    } on AppFailure catch (e) {
      if (!ref.mounted) return;
      state = RebuildState(remaining: state.remaining, error: e);
    }
  }
}

final sharedRoutesRebuilderProvider =
    NotifierProvider<SharedRoutesRebuilder, RebuildState>(
      SharedRoutesRebuilder.new,
    );

class PrivacyZonesController extends AsyncNotifier<List<PrivacyZone>> {
  @override
  Future<List<PrivacyZone>> build() {
    ref.watch(communityRemoteProvider);
    return _require(ref).privacyZones();
  }

  Future<AppFailure?> _change(Future<void> Function(CommunityRemote) f) async {
    try {
      final remote = _require(ref);
      await f(remote);
      final zones = await remote.privacyZones();
      if (!ref.mounted) return null;
      state = AsyncData(zones);
    } on AppFailure catch (e) {
      return e;
    }
    unawaited(ref.read(sharedRoutesRebuilderProvider.notifier).run());
    return null;
  }

  Future<AppFailure?> add(PrivacyZone zone) {
    if (zone.radiusM < PrivacyZone.minRadiusM ||
        zone.radiusM > PrivacyZone.maxRadiusM) {
      return Future.value(
        const ValidationFailure('Choose a radius between 100 m and 2 km.'),
      );
    }
    return _change((r) => r.addPrivacyZone(zone));
  }

  Future<AppFailure?> delete(PrivacyZone zone) =>
      _change((r) => r.deletePrivacyZone(zone.id!));
}

final privacyZonesProvider =
    AsyncNotifierProvider.autoDispose<
      PrivacyZonesController,
      List<PrivacyZone>
    >(PrivacyZonesController.new);
