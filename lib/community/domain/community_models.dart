import 'dart:convert';

import '../../routing/domain/route_models.dart' show GeoPoint;

/// Follow relationship as one side sees it.
enum FollowState {
  none,
  pending,
  accepted;

  static FollowState parse(Object? v) => switch (v) {
    'pending' => FollowState.pending,
    'accepted' => FollowState.accepted,
    _ => FollowState.none,
  };
}

DateTime? _time(Object? v) => v == null ? null : DateTime.parse(v as String);
double _num(Object? v) => (v as num?)?.toDouble() ?? 0;
int _int(Object? v) => (v as num?)?.toInt() ?? 0;

/// Who someone is, as shown in lists, cards and comments.
class Person {
  const Person({
    required this.id,
    this.username,
    this.displayName = '',
    this.avatarPath,
    this.city,
  });

  factory Person.fromJson(
    Map<String, Object?> j, {
    String id = 'id',
    String prefix = '',
  }) => Person(
    id: j[id]! as String,
    username: j['${prefix}username'] as String?,
    displayName: (j['${prefix}display_name'] as String?) ?? '',
    avatarPath: j['${prefix}avatar_path'] as String?,
    city: j['city'] as String?,
  );

  final String id;
  final String? username;
  final String displayName;
  final String? avatarPath;
  final String? city;

  /// Display name, else @username, else a neutral label.
  String get label {
    if (displayName.trim().isNotEmpty) return displayName.trim();
    if (username != null && username!.isNotEmpty) return '@$username';
    return 'Unnamed rider';
  }

  String get initials {
    final source = displayName.trim().isNotEmpty
        ? displayName.trim()
        : (username ?? '').trim();
    if (source.isEmpty) return '?';
    final words = source.split(RegExp(r'\s+'));
    final letters = words.length == 1
        ? words.first.substring(0, 1)
        : '${words.first.substring(0, 1)}${words.last.substring(0, 1)}';
    return letters.toUpperCase();
  }
}

/// A search result or list row, with the caller's follow state.
class PersonRow {
  const PersonRow(this.person, {this.iFollow = FollowState.none});

  factory PersonRow.fromJson(Map<String, Object?> j) =>
      PersonRow(Person.fromJson(j), iFollow: FollowState.parse(j['i_follow']));

  final Person person;
  final FollowState iFollow;

  PersonRow withFollow(FollowState s) => PersonRow(person, iFollow: s);
}

enum FollowListKind {
  followers('followers'),
  following('following');

  const FollowListKind(this.db);
  final String db;
}

/// A row of someone's followers/following list.
class FollowEntry {
  const FollowEntry({
    required this.person,
    required this.status,
    required this.since,
    this.iFollow = FollowState.none,
  });

  factory FollowEntry.fromJson(Map<String, Object?> j) => FollowEntry(
    person: Person.fromJson(j),
    status: FollowState.parse(j['status']),
    since: _time(j['since'])!,
    iFollow: FollowState.parse(j['i_follow']),
  );

  final Person person;
  final FollowState status;
  final DateTime since;
  final FollowState iFollow;
}

/// A profile as the signed-in user may see it.
class ProfileCard {
  const ProfileCard({
    required this.person,
    this.bio,
    this.joined,
    this.followerCount = 0,
    this.followingCount = 0,
    this.activityCount = 0,
    this.totalDistanceM = 0,
    this.iFollow = FollowState.none,
    this.followsMe = FollowState.none,
    this.pendingRequestCount = 0,
    this.isMe = false,
  });

  factory ProfileCard.fromJson(Map<String, Object?> j) => ProfileCard(
    person: Person.fromJson(j),
    bio: j['bio'] as String?,
    joined: _time(j['created_at']),
    followerCount: _int(j['follower_count']),
    followingCount: _int(j['following_count']),
    activityCount: _int(j['activity_count']),
    totalDistanceM: _num(j['total_distance_m']),
    iFollow: FollowState.parse(j['i_follow']),
    followsMe: FollowState.parse(j['follows_me']),
    pendingRequestCount: _int(j['pending_request_count']),
    isMe: j['is_me'] as bool? ?? false,
  );

  final Person person;
  final String? bio;
  final DateTime? joined;
  final int followerCount;
  final int followingCount;
  final int activityCount;
  final double totalDistanceM;
  final FollowState iFollow;
  final FollowState followsMe;
  final int pendingRequestCount;
  final bool isMe;
}

/// A finished activity as others see it: summary figures, never raw GPS.
class ActivityCard {
  const ActivityCard({
    required this.id,
    required this.author,
    required this.title,
    required this.startTime,
    this.description,
    this.activityType = 'ride',
    this.elapsedS = 0,
    this.movingS = 0,
    this.distanceM = 0,
    this.averageSpeedMps = 0,
    this.maxSpeedMps = 0,
    this.elevationGainM = 0,
    this.visibility = 'followers',
    this.likeCount = 0,
    this.commentCount = 0,
    this.likedByMe = false,
    this.photoPaths = const [],
  });

  factory ActivityCard.fromJson(Map<String, Object?> j) => ActivityCard(
    id: j['id']! as String,
    author: Person.fromJson(j, id: 'user_id'),
    title: j['title']! as String,
    description: j['description'] as String?,
    activityType: (j['activity_type'] as String?) ?? 'ride',
    startTime: _time(j['start_time'])!,
    elapsedS: _int(j['elapsed_time_s']),
    movingS: _int(j['moving_time_s']),
    distanceM: _num(j['distance_m']),
    averageSpeedMps: _num(j['average_speed_mps']),
    maxSpeedMps: _num(j['max_speed_mps']),
    elevationGainM: _num(j['elevation_gain_m']),
    visibility: (j['visibility'] as String?) ?? 'followers',
    likeCount: _int(j['like_count']),
    commentCount: _int(j['comment_count']),
    likedByMe: j['liked_by_me'] as bool? ?? false,
    photoPaths: [
      for (final p in (j['photo_paths'] as List<Object?>? ?? const []))
        p! as String,
    ],
  );

  final String id;
  final Person author;
  final String title;
  final String? description;
  final String activityType;
  final DateTime startTime;
  final int elapsedS;
  final int movingS;
  final double distanceM;
  final double averageSpeedMps;
  final double maxSpeedMps;
  final double elevationGainM;
  final String visibility;
  final int likeCount;
  final int commentCount;
  final bool likedByMe;
  final List<String> photoPaths;

  ActivityCard copyWith({int? likeCount, bool? likedByMe, int? commentCount}) =>
      ActivityCard(
        id: id,
        author: author,
        title: title,
        description: description,
        activityType: activityType,
        startTime: startTime,
        elapsedS: elapsedS,
        movingS: movingS,
        distanceM: distanceM,
        averageSpeedMps: averageSpeedMps,
        maxSpeedMps: maxSpeedMps,
        elevationGainM: elevationGainM,
        visibility: visibility,
        likeCount: likeCount ?? this.likeCount,
        commentCount: commentCount ?? this.commentCount,
        likedByMe: likedByMe ?? this.likedByMe,
        photoPaths: photoPaths,
      );
}

/// The privacy-trimmed line of an activity, in one or more parts (privacy
/// zones cut it). Parsed from the server's GeoJSON.
class SharedLine {
  const SharedLine(this.parts);

  /// Accepts GeoJSON LineString or MultiLineString ([lon, lat] pairs).
  /// Returns null for anything else.
  static SharedLine? parse(String? geojson) {
    if (geojson == null || geojson.isEmpty) return null;
    final Object? data;
    try {
      data = jsonDecode(geojson);
    } on FormatException {
      return null;
    }
    if (data is! Map) return null;
    final coords = data['coordinates'];
    List<GeoPoint> line(Object? raw) => [
      for (final c in (raw as List<Object?>? ?? const []))
        if (c is List && c.length >= 2 && c[0] is num && c[1] is num)
          GeoPoint((c[1]! as num).toDouble(), (c[0]! as num).toDouble()),
    ];
    final parts = switch (data['type']) {
      'LineString' => [line(coords)],
      'MultiLineString' => [
        for (final part in (coords as List<Object?>? ?? const [])) line(part),
      ],
      _ => const <List<GeoPoint>>[],
    }.where((p) => p.length >= 2).toList();
    return parts.isEmpty ? null : SharedLine(parts);
  }

  final List<List<GeoPoint>> parts;

  Iterable<GeoPoint> get points => parts.expand((p) => p);
}

class Comment {
  const Comment({
    required this.id,
    required this.activityId,
    required this.author,
    required this.body,
    required this.createdAt,
    this.canDelete = false,
  });

  factory Comment.fromJson(Map<String, Object?> j) => Comment(
    id: j['id']! as String,
    activityId: j['activity_id']! as String,
    author: Person.fromJson(j, id: 'user_id'),
    body: j['body']! as String,
    createdAt: _time(j['created_at'])!,
    canDelete: j['can_delete'] as bool? ?? false,
  );

  final String id;
  final String activityId;
  final Person author;
  final String body;
  final DateTime createdAt;
  final bool canDelete;
}

enum NotificationType {
  follow,
  followRequest,
  followAccepted,
  like,
  comment,
  achievement,
  unknown;

  static NotificationType parse(Object? v) => switch (v) {
    'follow' => follow,
    'follow_request' => followRequest,
    'follow_accepted' => followAccepted,
    'like' => like,
    'comment' => comment,
    'achievement' => achievement,
    _ => unknown,
  };
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.createdAt,
    this.readAt,
    this.actor,
    this.activityId,
    this.activityTitle,
    this.commentId,
    this.commentExcerpt,
    this.requestPending = false,
  });

  factory AppNotification.fromJson(Map<String, Object?> j) => AppNotification(
    id: j['id']! as String,
    type: NotificationType.parse(j['type']),
    createdAt: _time(j['created_at'])!,
    readAt: _time(j['read_at']),
    actor: j['actor_id'] == null
        ? null
        : Person.fromJson(j, id: 'actor_id', prefix: 'actor_'),
    activityId: j['activity_id'] as String?,
    activityTitle: j['activity_title'] as String?,
    commentId: j['comment_id'] as String?,
    commentExcerpt: j['comment_excerpt'] as String?,
    requestPending: j['request_pending'] as bool? ?? false,
  );

  final String id;
  final NotificationType type;
  final DateTime createdAt;
  final DateTime? readAt;
  final Person? actor;
  final String? activityId;
  final String? activityTitle;
  final String? commentId;
  final String? commentExcerpt;
  final bool requestPending;

  bool get unread => readAt == null;

  AppNotification copyWith({bool? requestPending, DateTime? readAt}) =>
      AppNotification(
        id: id,
        type: type,
        createdAt: createdAt,
        readAt: readAt ?? this.readAt,
        actor: actor,
        activityId: activityId,
        activityTitle: activityTitle,
        commentId: commentId,
        commentExcerpt: commentExcerpt,
        requestPending: requestPending ?? this.requestPending,
      );
}

/// A circle around which shared routes are cut out.
class PrivacyZone {
  const PrivacyZone({
    required this.latitude,
    required this.longitude,
    required this.radiusM,
    this.id,
    this.label = '',
  });

  factory PrivacyZone.fromJson(Map<String, Object?> j) => PrivacyZone(
    id: j['id'] as String?,
    label: (j['label'] as String?) ?? '',
    latitude: _num(j['latitude']),
    longitude: _num(j['longitude']),
    radiusM: _int(j['radius_m']),
  );

  /// The server accepts 100–2000 m.
  static const minRadiusM = 100;
  static const maxRadiusM = 2000;
  static const defaultRadiusM = 300;

  final String? id;
  final String label;
  final double latitude;
  final double longitude;
  final int radiusM;

  Map<String, Object?> toInsert(String userId) => {
    'user_id': userId,
    'label': label.trim(),
    'latitude': latitude,
    'longitude': longitude,
    'radius_m': radiusM.clamp(minRadiusM, maxRadiusM),
  };
}

enum ReportReason {
  spam('spam', 'Spam'),
  harassment('harassment', 'Harassment or bullying'),
  inappropriate('inappropriate', 'Inappropriate content'),
  fakeActivity('fake_activity', 'Fake or misleading activity'),
  other('other', 'Something else');

  const ReportReason(this.db, this.label);
  final String db;
  final String label;
}

/// What a report is about. At least one id must be set.
class ReportTarget {
  const ReportTarget({this.userId, this.activityId, this.commentId})
    : assert(userId != null || activityId != null || commentId != null);

  final String? userId;
  final String? activityId;
  final String? commentId;
}
