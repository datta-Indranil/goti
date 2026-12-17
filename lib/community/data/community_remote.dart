import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_failure.dart';
import '../domain/community_models.dart';

/// Community actions aren't queued for later like rides are, so the offline
/// message must not promise that the change is kept.
const communityOffline = NetworkFailure(
  "You're offline or the server can't be reached. Try again when you're "
  'connected.',
);

/// Everything the community features ask of the server. Visibility, blocking
/// and privacy trimming are enforced there (supabase/migrations/*community*,
/// *rls*); the app only displays what comes back.
abstract interface class CommunityRemote {
  /// Without [userId]: your rides and those of people you follow. With it:
  /// that person's rides you may see. [after] is the last card of the
  /// previous page.
  Future<List<ActivityCard>> feed({
    String? userId,
    ActivityCard? after,
    int limit,
  });

  /// One finished activity, or null when it doesn't exist or isn't visible.
  Future<ActivityCard?> activity(String id);

  /// Privacy-trimmed lines for drawing, by activity id. Missing ids have no
  /// shareable line (too short, all inside privacy zones, or not visible).
  Future<Map<String, SharedLine>> sharedLines(
    List<String> ids, {
    bool thumbnail,
  });

  Future<void> like(String activityId);
  Future<void> unlike(String activityId);
  Future<List<Person>> likers(String activityId);

  Future<List<Comment>> comments(String activityId);
  Future<void> addComment(String activityId, String body);
  Future<void> deleteComment(String commentId);

  /// Null when the profile doesn't exist or one of you blocked the other.
  Future<ProfileCard?> profile(String userId);
  Future<List<PersonRow>> search(String query);
  Future<List<FollowEntry>> followList(
    String userId,
    FollowListKind kind, {
    int offset,
  });

  /// Returns the resulting state: accepted, or pending when they approve
  /// followers.
  Future<FollowState> follow(String userId);

  /// Unfollows, or withdraws a pending request.
  Future<void> unfollow(String userId);
  Future<void> approveFollower(String followerId);

  /// Declines a request or removes an existing follower.
  Future<void> removeFollower(String followerId);

  Future<void> block(String userId);
  Future<void> unblock(String userId);
  Future<List<Person>> blockedUsers();
  Future<void> report(ReportTarget target, ReportReason reason, String details);

  Future<List<AppNotification>> notifications({AppNotification? after});
  Future<int> unreadCount();

  /// Marks notifications created up to [upTo] (default: all) as read.
  Future<void> markAllRead({DateTime? upTo});

  Future<List<PrivacyZone>> privacyZones();
  Future<void> addPrivacyZone(PrivacyZone zone);
  Future<void> deletePrivacyZone(String id);

  /// Redraws up to [batch] hidden shared lines; returns how many still wait.
  Future<int> rebuildSharedRoutes({int batch});

  String? avatarUrl(String? path);

  /// Short-lived signed URLs for activity photos the caller may see.
  Future<Map<String, String>> photoUrls(List<String> paths);
}

class SupabaseCommunityRemote implements CommunityRemote {
  SupabaseCommunityRemote(this._c);

  final SupabaseClient _c;

  static const photoBucket = 'activity-photos';
  static const avatarBucket = 'avatars';
  static const photoUrlTtl = Duration(hours: 1);

  String get _me =>
      _c.auth.currentUser?.id ??
      (throw const AuthFailure('Sign in to use Community.'));

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on NetworkFailure {
      throw communityOffline;
    } on AppFailure {
      rethrow;
    } catch (e) {
      final failure = mapDataError(e);
      throw failure is NetworkFailure ? communityOffline : failure;
    }
  }

  List<Map<String, Object?>> _rows(Object? data) => [
    for (final r in (data as List<Object?>? ?? const []))
      Map<String, Object?>.from(r! as Map),
  ];

  static bool _duplicate(Object e) =>
      e is PostgrestException && e.code == '23505';

  @override
  Future<List<ActivityCard>> feed({
    String? userId,
    ActivityCard? after,
    int limit = 20,
  }) => _guard(() async {
    final data = await _c.rpc<Object?>(
      'activity_feed',
      params: {
        'p_user': userId,
        'p_before_start': after?.startTime.toUtc().toIso8601String(),
        'p_before_id': after?.id,
        'p_limit': limit,
      },
    );
    return _rows(data).map(ActivityCard.fromJson).toList();
  });

  @override
  Future<ActivityCard?> activity(String id) => _guard(() async {
    final data = await _c.rpc<Object?>(
      'activity_cards',
      params: {
        'p_ids': [id],
      },
    );
    final rows = _rows(data);
    return rows.isEmpty ? null : ActivityCard.fromJson(rows.first);
  });

  @override
  Future<Map<String, SharedLine>> sharedLines(
    List<String> ids, {
    bool thumbnail = true,
  }) => _guard(() async {
    if (ids.isEmpty) return const {};
    final data = await _c.rpc<Object?>(
      'shared_routes',
      params: {'p_ids': ids, 'p_thumbnail': thumbnail},
    );
    return {
      for (final r in _rows(data))
        r['id']! as String: ?SharedLine.parse(r['geojson'] as String?),
    };
  });

  @override
  Future<void> like(String activityId) => _guard(() async {
    try {
      await _c.from('activity_likes').insert({
        'activity_id': activityId,
        'user_id': _me,
      });
    } catch (e) {
      if (!_duplicate(e)) rethrow;
    }
  });

  @override
  Future<void> unlike(String activityId) => _guard(() async {
    await _c
        .from('activity_likes')
        .delete()
        .eq('activity_id', activityId)
        .eq('user_id', _me);
  });

  @override
  Future<List<Person>> likers(String activityId) => _guard(() async {
    final data = await _c.rpc<Object?>(
      'activity_likers',
      params: {'p_activity': activityId},
    );
    return _rows(data).map(Person.fromJson).toList();
  });

  @override
  Future<List<Comment>> comments(String activityId) => _guard(() async {
    final data = await _c.rpc<Object?>(
      'activity_comment_list',
      params: {'p_activity': activityId},
    );
    return _rows(data).map(Comment.fromJson).toList();
  });

  @override
  Future<void> addComment(String activityId, String body) => _guard(() async {
    await _c.from('activity_comments').insert({
      'activity_id': activityId,
      'user_id': _me,
      'body': body.trim(),
    });
  });

  @override
  Future<void> deleteComment(String commentId) => _guard(() async {
    await _c.from('activity_comments').delete().eq('id', commentId);
  });

  @override
  Future<ProfileCard?> profile(String userId) => _guard(() async {
    final data = await _c.rpc<Object?>(
      'profile_card',
      params: {'p_user': userId},
    );
    final rows = _rows(data);
    return rows.isEmpty ? null : ProfileCard.fromJson(rows.first);
  });

  @override
  Future<List<PersonRow>> search(String query) => _guard(() async {
    final data = await _c.rpc<Object?>(
      'search_profiles',
      params: {'p_query': query},
    );
    return _rows(data).map(PersonRow.fromJson).toList();
  });

  @override
  Future<List<FollowEntry>> followList(
    String userId,
    FollowListKind kind, {
    int offset = 0,
  }) => _guard(() async {
    final data = await _c.rpc<Object?>(
      'follow_list',
      params: {'p_user': userId, 'p_kind': kind.db, 'p_offset': offset},
    );
    return _rows(data).map(FollowEntry.fromJson).toList();
  });

  @override
  Future<FollowState> follow(String userId) => _guard(() async {
    final me = _me;
    try {
      final row = await _c
          .from('followers')
          .insert({'follower_id': me, 'followee_id': userId})
          .select('status')
          .single();
      return FollowState.parse(row['status']);
    } catch (e) {
      if (!_duplicate(e)) rethrow;
      final row = await _c
          .from('followers')
          .select('status')
          .eq('follower_id', me)
          .eq('followee_id', userId)
          .maybeSingle();
      return FollowState.parse(row?['status']);
    }
  });

  @override
  Future<void> unfollow(String userId) => _guard(() async {
    await _c
        .from('followers')
        .delete()
        .eq('follower_id', _me)
        .eq('followee_id', userId);
  });

  @override
  Future<void> approveFollower(String followerId) => _guard(() async {
    await _c
        .from('followers')
        .update({'status': 'accepted'})
        .eq('follower_id', followerId)
        .eq('followee_id', _me)
        .eq('status', 'pending');
  });

  @override
  Future<void> removeFollower(String followerId) => _guard(() async {
    await _c
        .from('followers')
        .delete()
        .eq('follower_id', followerId)
        .eq('followee_id', _me);
  });

  @override
  Future<void> block(String userId) => _guard(() async {
    try {
      await _c.from('blocked_users').insert({
        'blocker_id': _me,
        'blocked_id': userId,
      });
    } catch (e) {
      if (!_duplicate(e)) rethrow;
    }
  });

  @override
  Future<void> unblock(String userId) => _guard(() async {
    await _c
        .from('blocked_users')
        .delete()
        .eq('blocker_id', _me)
        .eq('blocked_id', userId);
  });

  @override
  Future<List<Person>> blockedUsers() => _guard(() async {
    final data = await _c.rpc<Object?>('my_blocked_users');
    return _rows(data).map(Person.fromJson).toList();
  });

  @override
  Future<void> report(
    ReportTarget target,
    ReportReason reason,
    String details,
  ) => _guard(() async {
    await _c.from('content_reports').insert({
      'reporter_id': _me,
      'target_user_id': target.userId,
      'activity_id': target.activityId,
      'comment_id': target.commentId,
      'reason': reason.db,
      'details': details.trim().isEmpty ? null : details.trim(),
    });
  });

  @override
  Future<List<AppNotification>> notifications({AppNotification? after}) =>
      _guard(() async {
        final data = await _c.rpc<Object?>(
          'my_notifications',
          params: {
            'p_before': after?.createdAt.toUtc().toIso8601String(),
            'p_before_id': after?.id,
            'p_limit': 30,
          },
        );
        return _rows(data).map(AppNotification.fromJson).toList();
      });

  @override
  Future<int> unreadCount() => _guard(() async {
    final n = await _c.rpc<Object?>('unread_notification_count');
    return (n as num?)?.toInt() ?? 0;
  });

  @override
  Future<void> markAllRead({DateTime? upTo}) => _guard(() async {
    await _c.rpc<Object?>(
      'mark_notifications_read',
      params: {'p_up_to': upTo?.toUtc().toIso8601String()},
    );
  });

  @override
  Future<List<PrivacyZone>> privacyZones() => _guard(() async {
    final data = await _c
        .from('privacy_zones')
        .select('id, label, latitude, longitude, radius_m')
        .order('created_at');
    return _rows(data).map(PrivacyZone.fromJson).toList();
  });

  @override
  Future<void> addPrivacyZone(PrivacyZone zone) => _guard(() async {
    await _c.from('privacy_zones').insert(zone.toInsert(_me));
  });

  @override
  Future<void> deletePrivacyZone(String id) => _guard(() async {
    await _c.from('privacy_zones').delete().eq('id', id);
  });

  @override
  Future<int> rebuildSharedRoutes({int batch = 25}) => _guard(() async {
    final n = await _c.rpc<Object?>(
      'rebuild_my_shared_routes',
      params: {'p_limit': batch},
    );
    return (n as num?)?.toInt() ?? 0;
  });

  @override
  String? avatarUrl(String? path) => path == null || path.isEmpty
      ? null
      : _c.storage.from(avatarBucket).getPublicUrl(path);

  @override
  Future<Map<String, String>> photoUrls(List<String> paths) => _guard(() async {
    if (paths.isEmpty) return const {};
    final signed = await _c.storage
        .from(photoBucket)
        .createSignedUrlsResult(paths, photoUrlTtl.inSeconds);
    return {
      for (final s in signed)
        if (s case SignedUrlSuccess(:final path, :final signedUrl))
          path: signedUrl,
    };
  });
}
