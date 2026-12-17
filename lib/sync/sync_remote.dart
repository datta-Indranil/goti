import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart'
    show FileOptions, SupabaseClient;

/// Position in an incremental pull: rows are read in `(updated_at, id)`
/// order, so rows sharing a timestamp are never skipped. [updatedAt] is kept
/// exactly as the server sent it (microseconds included).
class SyncCursor {
  const SyncCursor(this.updatedAt, this.id);

  final String updatedAt;
  final String id;

  String encode() => '$updatedAt|$id';

  static SyncCursor? decode(String? v) {
    if (v == null) return null;
    final i = v.lastIndexOf('|');
    return i <= 0 ? null : SyncCursor(v.substring(0, i), v.substring(i + 1));
  }

  @override
  bool operator ==(Object other) =>
      other is SyncCursor && other.updatedAt == updatedAt && other.id == id;

  @override
  int get hashCode => Object.hash(updatedAt, id);
}

/// Server operations used by sync. An interface so the logic can be tested
/// without a network.
abstract interface class SyncRemote {
  // --- push: activities ------------------------------------------------------

  /// Insert or update by id (idempotent). The server keeps `upload_state`.
  Future<void> upsertActivity(Map<String, Object?> row);

  /// Insert points; rows that already exist are ignored (idempotent).
  Future<void> upsertPoints(List<Map<String, Object?>> rows);

  Future<void> upsertStatistics(Map<String, Object?> row);

  /// Verifies the point count, builds the shareable route and marks the
  /// upload complete (`public.finalize_activity_upload`).
  Future<void> finalize(String activityId, int expectedPoints);

  Future<void> updateActivity(String activityId, Map<String, Object?> fields);

  /// Leaves a tombstone (`public.delete_activity`) so the owner's other
  /// devices learn about the delete. Idempotent.
  Future<void> deleteActivity(String activityId);

  // --- push: goals -----------------------------------------------------------

  Future<void> upsertGoal(Map<String, Object?> row);

  /// Soft delete (tombstone). Idempotent.
  Future<void> deleteGoal(String goalId, DateTime clientUpdatedAt);

  // --- push: routes ----------------------------------------------------------

  Future<void> upsertRoute(Map<String, Object?> row);

  /// Points are immutable once saved; existing rows are ignored.
  Future<void> upsertRoutePoints(List<Map<String, Object?>> rows);

  /// Soft delete (tombstone). Idempotent.
  Future<void> deleteRoute(String routeId, DateTime clientUpdatedAt);

  // --- photos ----------------------------------------------------------------

  /// Stores [jpeg] at [path] in the activity-photos bucket (replacing it).
  Future<void> uploadPhoto(String path, Uint8List jpeg);

  /// Adds the photo row; a row with the same id is left as it is.
  Future<void> insertPhoto(Map<String, Object?> row);

  /// Removes the row, then the stored file. Idempotent.
  Future<void> deletePhoto(String photoId, String path);

  /// Removes stored files (used before deleting their activity). Idempotent.
  Future<void> removePhotoObjects(List<String> paths);

  /// Photo rows of one of the user's activities, oldest first.
  Future<List<Map<String, dynamic>>> activityPhotos(String activityId);

  // --- pull ------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> routeChanges({
    required String userId,
    SyncCursor? after,
    int limit = 200,
  });

  /// Points of one route with `seq > afterSeq`, in order.
  Future<List<Map<String, dynamic>>> routePoints(
    String routeId, {
    int afterSeq = -1,
    int limit = 1000,
  });

  /// The user's complete or deleted activities changed after [after], oldest
  /// change first. Never includes uploads still in progress elsewhere.
  Future<List<Map<String, dynamic>>> activityChanges({
    required String userId,
    SyncCursor? after,
    int limit = 200,
  });

  Future<List<Map<String, dynamic>>> statistics(List<String> activityIds);

  /// Points of one activity with `seq > afterSeq`, in order.
  Future<List<Map<String, dynamic>>> points(
    String activityId, {
    int afterSeq = -1,
    int limit = 1000,
  });

  Future<List<Map<String, dynamic>>> goalChanges({
    required String userId,
    SyncCursor? after,
    int limit = 200,
  });
}

class SupabaseSyncRemote implements SyncRemote {
  SupabaseSyncRemote(this._client);

  final SupabaseClient _client;

  static const activityColumns =
      'id,user_id,title,description,activity_type,source,start_time,end_time,'
      'elapsed_time_s,moving_time_s,distance_m,average_speed_mps,max_speed_mps,'
      'elevation_gain_m,visibility,upload_state,point_count,client_updated_at,'
      'updated_at,deleted_at';

  static const routeColumns =
      'id,user_id,name,description,source,distance_m,elevation_gain_m,'
      'elevation_loss_m,difficulty,visibility,point_count,client_updated_at,'
      'updated_at,deleted_at';

  static const goalColumns =
      'id,user_id,goal_type,period,target_value,activity_type,starts_on,ends_on,'
      'archived_at,client_updated_at,updated_at,deleted_at';

  /// PostgREST filter for rows after [c] in (updated_at, id) order. Values
  /// are double-quoted because timestamps contain ':' and '.'.
  static String afterFilter(SyncCursor c) =>
      'updated_at.gt."${c.updatedAt}",'
      'and(updated_at.eq."${c.updatedAt}",id.gt."${c.id}")';

  @override
  Future<void> upsertActivity(Map<String, Object?> row) =>
      _client.from('activities').upsert(row, onConflict: 'id');

  @override
  Future<void> upsertPoints(List<Map<String, Object?>> rows) => _client
      .from('activity_points')
      .upsert(rows, onConflict: 'activity_id,seq', ignoreDuplicates: true);

  @override
  Future<void> upsertStatistics(Map<String, Object?> row) => _client
      .from('activity_statistics')
      .upsert(row, onConflict: 'activity_id');

  @override
  Future<void> finalize(String activityId, int expectedPoints) => _client.rpc(
    'finalize_activity_upload',
    params: {'p_activity_id': activityId, 'p_expected_points': expectedPoints},
  );

  @override
  Future<void> updateActivity(String activityId, Map<String, Object?> fields) =>
      _client.from('activities').update(fields).eq('id', activityId);

  @override
  Future<void> deleteActivity(String activityId) =>
      _client.rpc('delete_activity', params: {'p_activity_id': activityId});

  @override
  Future<void> upsertGoal(Map<String, Object?> row) =>
      _client.from('goals').upsert(row, onConflict: 'id');

  @override
  Future<void> deleteGoal(String goalId, DateTime clientUpdatedAt) => _client
      .from('goals')
      .update({
        'deleted_at': DateTime.now().toUtc().toIso8601String(),
        'client_updated_at': clientUpdatedAt.toUtc().toIso8601String(),
      })
      .eq('id', goalId);

  @override
  Future<void> upsertRoute(Map<String, Object?> row) =>
      _client.from('routes').upsert(row, onConflict: 'id');

  @override
  Future<void> upsertRoutePoints(List<Map<String, Object?>> rows) => _client
      .from('route_points')
      .upsert(rows, onConflict: 'route_id,seq', ignoreDuplicates: true);

  static const photoBucket = 'activity-photos';

  @override
  Future<void> uploadPhoto(String path, Uint8List jpeg) async {
    await _client.storage
        .from(photoBucket)
        .uploadBinary(
          path,
          jpeg,
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            upsert: true,
          ),
        );
  }

  @override
  Future<void> insertPhoto(Map<String, Object?> row) => _client
      .from('activity_photos')
      .upsert(row, onConflict: 'id', ignoreDuplicates: true);

  @override
  Future<void> deletePhoto(String photoId, String path) async {
    await _client.from('activity_photos').delete().eq('id', photoId);
    await _client.storage.from(photoBucket).remove([path]);
  }

  @override
  Future<void> removePhotoObjects(List<String> paths) async {
    for (var i = 0; i < paths.length; i += 100) {
      await _client.storage
          .from(photoBucket)
          .remove(paths.skip(i).take(100).toList());
    }
  }

  @override
  Future<List<Map<String, dynamic>>> activityPhotos(String activityId) =>
      _client
          .from('activity_photos')
          .select('id, storage_path, width, height, created_at')
          .eq('activity_id', activityId)
          .order('created_at')
          .order('id');

  @override
  Future<void> deleteRoute(String routeId, DateTime clientUpdatedAt) => _client
      .from('routes')
      .update({
        'deleted_at': DateTime.now().toUtc().toIso8601String(),
        'client_updated_at': clientUpdatedAt.toUtc().toIso8601String(),
      })
      .eq('id', routeId);

  @override
  Future<List<Map<String, dynamic>>> routeChanges({
    required String userId,
    SyncCursor? after,
    int limit = 200,
  }) {
    var q = _client.from('routes').select(routeColumns).eq('user_id', userId);
    if (after != null) q = q.or(afterFilter(after));
    return q.order('updated_at').order('id').limit(limit);
  }

  @override
  Future<List<Map<String, dynamic>>> routePoints(
    String routeId, {
    int afterSeq = -1,
    int limit = 1000,
  }) => _client
      .from('route_points')
      .select('seq,latitude,longitude,elevation')
      .eq('route_id', routeId)
      .gt('seq', afterSeq)
      .order('seq')
      .limit(limit);

  @override
  Future<List<Map<String, dynamic>>> activityChanges({
    required String userId,
    SyncCursor? after,
    int limit = 200,
  }) {
    var q = _client
        .from('activities')
        .select(activityColumns)
        .eq('user_id', userId)
        .or('upload_state.eq.complete,deleted_at.not.is.null');
    if (after != null) q = q.or(afterFilter(after));
    return q.order('updated_at').order('id').limit(limit);
  }

  @override
  Future<List<Map<String, dynamic>>> statistics(List<String> activityIds) =>
      activityIds.isEmpty
      ? Future.value(const [])
      : _client
            .from('activity_statistics')
            .select(
              'activity_id,accepted_points,rejected_points,accuracy_p50_m,'
              'accuracy_p95_m,interruptions,longest_gap_s,best_efforts,'
              'algorithm_version',
            )
            .inFilter('activity_id', activityIds);

  @override
  Future<List<Map<String, dynamic>>> points(
    String activityId, {
    int afterSeq = -1,
    int limit = 1000,
  }) => _client
      .from('activity_points')
      .select(
        'seq,recorded_at,latitude,longitude,altitude,horizontal_accuracy,'
        'speed,processing_status,segment',
      )
      .eq('activity_id', activityId)
      .gt('seq', afterSeq)
      .order('seq')
      .limit(limit);

  @override
  Future<List<Map<String, dynamic>>> goalChanges({
    required String userId,
    SyncCursor? after,
    int limit = 200,
  }) {
    var q = _client.from('goals').select(goalColumns).eq('user_id', userId);
    if (after != null) q = q.or(afterFilter(after));
    return q.order('updated_at').order('id').limit(limit);
  }
}
