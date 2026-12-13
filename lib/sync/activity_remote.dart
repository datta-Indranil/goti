import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Server operations used by [ActivitySyncService]. An interface so the sync
/// logic can be tested without a network.
abstract interface class ActivityRemote {
  /// Insert or update by id (idempotent). The server keeps `upload_state`.
  Future<void> upsertActivity(Map<String, Object?> row);

  /// Insert points; rows that already exist are ignored (idempotent).
  Future<void> upsertPoints(List<Map<String, Object?>> rows);

  Future<void> upsertStatistics(Map<String, Object?> row);

  /// Verifies the point count, builds the shareable route and marks the
  /// upload complete (`public.finalize_activity_upload`).
  Future<void> finalize(String activityId, int expectedPoints);

  Future<void> updateActivity(String activityId, Map<String, Object?> fields);

  Future<void> deleteActivity(String activityId);
}

class SupabaseActivityRemote implements ActivityRemote {
  SupabaseActivityRemote(this._client);

  final SupabaseClient _client;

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
      _client.from('activities').delete().eq('id', activityId);
}
