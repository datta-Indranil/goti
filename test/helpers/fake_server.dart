import 'dart:typed_data';

import 'package:goti/sync/sync_remote.dart';

/// In-memory stand-in for the Supabase tables sync uses, with the same rules
/// the SQL enforces and tests (supabase/tests): uploads stay incomplete until
/// finalize sees every point, last writer wins by client_updated_at, deletes
/// leave tombstones and remove points, and tombstones stay deleted.
class FakeServer implements SyncRemote {
  final activities = <String, Map<String, dynamic>>{};
  final pointsById = <String, Map<int, Map<String, dynamic>>>{};
  final stats = <String, Map<String, dynamic>>{};
  final goals = <String, Map<String, dynamic>>{};
  final routes = <String, Map<String, dynamic>>{};
  final routePointsById = <String, Map<int, Map<String, dynamic>>>{};

  /// activity_photos rows by id, and stored files by path.
  final photoRows = <String, Map<String, dynamic>>{};
  final photoObjects = <String, Uint8List>{};
  var _tick = 0;

  /// When set, every call throws it (simulates being offline).
  Object? offline;

  /// Each write gets a later timestamp. [sameTimestamp] reuses the last one,
  /// to test cursors over rows that share `updated_at`.
  bool sameTimestamp = false;
  String _stamp() {
    if (!sameTimestamp || _tick == 0) _tick++;
    return DateTime.utc(
      2026,
      12,
      13,
    ).add(Duration(microseconds: _tick)).toIso8601String();
  }

  void _check() {
    if (offline != null) throw offline!;
  }

  static DateTime _t(Object? v) => DateTime.parse(v! as String);

  @override
  Future<void> upsertActivity(Map<String, Object?> row) async {
    _check();
    final id = row['id']! as String;
    final old = activities[id];
    if (old == null) {
      activities[id] = {
        ...row,
        'upload_state': 'incomplete',
        'deleted_at': null,
        'updated_at': _stamp(),
      };
      return;
    }
    if (_t(row['client_updated_at']).isBefore(_t(old['client_updated_at']))) {
      return;
    }
    activities[id] = {
      ...old,
      ...row,
      'upload_state': old['upload_state'],
      'deleted_at': old['deleted_at'],
      'updated_at': _stamp(),
    };
  }

  @override
  Future<void> upsertPoints(List<Map<String, Object?>> rows) async {
    _check();
    for (final r in rows) {
      final byseq = pointsById.putIfAbsent(
        r['activity_id']! as String,
        () => {},
      );
      byseq.putIfAbsent(r['seq']! as int, () => Map<String, dynamic>.of(r));
    }
  }

  @override
  Future<void> upsertStatistics(Map<String, Object?> row) async {
    _check();
    stats[row['activity_id']! as String] = Map<String, dynamic>.of(row);
  }

  @override
  Future<void> finalize(String activityId, int expectedPoints) async {
    _check();
    final n = pointsById[activityId]?.length ?? 0;
    if (n != expectedPoints) throw StateError('P0409 incomplete');
    activities[activityId]!
      ..['upload_state'] = 'complete'
      ..['point_count'] = n
      ..['updated_at'] = _stamp();
  }

  @override
  Future<void> updateActivity(
    String activityId,
    Map<String, Object?> fields,
  ) async {
    _check();
    final old = activities[activityId];
    if (old == null) return;
    if (_t(fields['client_updated_at'])
        .isBefore(_t(old['client_updated_at']))) {
      return;
    }
    activities[activityId] = {
      ...old,
      ...fields,
      'deleted_at': old['deleted_at'],
      'updated_at': _stamp(),
    };
  }

  @override
  Future<void> deleteActivity(String activityId) async {
    _check();
    final a = activities[activityId];
    if (a == null) return;
    a['deleted_at'] ??= _stamp();
    a['updated_at'] = _stamp();
    pointsById.remove(activityId);
    stats.remove(activityId);
    // Like public.delete_activity: rows go, stored files stay (the client
    // removes those).
    photoRows.removeWhere((_, r) => r['activity_id'] == activityId);
  }

  @override
  Future<void> upsertGoal(Map<String, Object?> row) async {
    _check();
    final id = row['id']! as String;
    final old = goals[id];
    if (old != null &&
        _t(row['client_updated_at']).isBefore(_t(old['client_updated_at']))) {
      return;
    }
    goals[id] = {
      ...?old,
      ...row,
      'deleted_at': old?['deleted_at'],
      'updated_at': _stamp(),
    };
  }

  @override
  Future<void> deleteGoal(String goalId, DateTime clientUpdatedAt) async {
    _check();
    final g = goals[goalId];
    if (g == null) return;
    g['deleted_at'] ??= _stamp();
    g['client_updated_at'] = clientUpdatedAt.toIso8601String();
    g['updated_at'] = _stamp();
  }

  @override
  Future<void> upsertRoute(Map<String, Object?> row) async {
    _check();
    final id = row['id']! as String;
    final old = routes[id];
    if (old != null &&
        _t(row['client_updated_at']).isBefore(_t(old['client_updated_at']))) {
      return;
    }
    routes[id] = {
      ...?old,
      ...row,
      'deleted_at': old?['deleted_at'],
      'updated_at': _stamp(),
    };
  }

  @override
  Future<void> upsertRoutePoints(List<Map<String, Object?>> rows) async {
    _check();
    for (final r in rows) {
      final byseq = routePointsById.putIfAbsent(
        r['route_id']! as String,
        () => {},
      );
      byseq.putIfAbsent(r['seq']! as int, () => Map<String, dynamic>.of(r));
    }
  }

  @override
  Future<void> uploadPhoto(String path, Uint8List jpeg) async {
    _check();
    photoObjects[path] = jpeg;
  }

  @override
  Future<void> insertPhoto(Map<String, Object?> row) async {
    _check();
    final activity = activities[row['activity_id']];
    if (activity == null) {
      throw StateError('activity_photos FK: no activity ${row['activity_id']}');
    }
    photoRows.putIfAbsent(
      row['id']! as String,
      () => {...row, 'created_at': _stamp()},
    );
  }

  @override
  Future<void> deletePhoto(String photoId, String path) async {
    _check();
    photoRows.remove(photoId);
    photoObjects.remove(path);
  }

  @override
  Future<void> removePhotoObjects(List<String> paths) async {
    _check();
    paths.forEach(photoObjects.remove);
  }

  @override
  Future<List<Map<String, dynamic>>> activityPhotos(String activityId) async {
    _check();
    return [
      for (final r in photoRows.values)
        if (r['activity_id'] == activityId) Map<String, dynamic>.of(r),
    ];
  }

  @override
  Future<void> deleteRoute(String routeId, DateTime clientUpdatedAt) async {
    _check();
    final r = routes[routeId];
    if (r == null) return;
    r['deleted_at'] ??= _stamp();
    r['client_updated_at'] = clientUpdatedAt.toIso8601String();
    r['updated_at'] = _stamp();
  }

  @override
  Future<List<Map<String, dynamic>>> routeChanges({
    required String userId,
    SyncCursor? after,
    int limit = 200,
  }) async {
    _check();
    return _changes(
      routes.values.where((r) => r['user_id'] == userId),
      after,
      limit,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> routePoints(
    String routeId, {
    int afterSeq = -1,
    int limit = 1000,
  }) async {
    _check();
    final all = (routePointsById[routeId]?.values.toList() ?? [])
      ..sort((a, b) => (a['seq'] as int).compareTo(b['seq'] as int));
    return all.where((p) => (p['seq'] as int) > afterSeq).take(limit).toList();
  }

  List<Map<String, dynamic>> _changes(
    Iterable<Map<String, dynamic>> rows,
    SyncCursor? after,
    int limit,
  ) {
    final sorted = rows.toList()
      ..sort((a, b) {
        final c = (a['updated_at'] as String).compareTo(
          b['updated_at'] as String,
        );
        return c != 0 ? c : (a['id'] as String).compareTo(b['id'] as String);
      });
    return sorted
        .where(
          (r) =>
              after == null ||
              (r['updated_at'] as String).compareTo(after.updatedAt) > 0 ||
              (r['updated_at'] == after.updatedAt &&
                  (r['id'] as String).compareTo(after.id) > 0),
        )
        .take(limit)
        .map((r) => Map<String, dynamic>.of(r))
        .toList();
  }

  @override
  Future<List<Map<String, dynamic>>> activityChanges({
    required String userId,
    SyncCursor? after,
    int limit = 200,
  }) async {
    _check();
    return _changes(
      activities.values.where(
        (a) =>
            a['user_id'] == userId &&
            (a['upload_state'] == 'complete' || a['deleted_at'] != null),
      ),
      after,
      limit,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> statistics(List<String> ids) async {
    _check();
    return [for (final id in ids) ?stats[id]];
  }

  @override
  Future<List<Map<String, dynamic>>> points(
    String activityId, {
    int afterSeq = -1,
    int limit = 1000,
  }) async {
    _check();
    final all = (pointsById[activityId]?.values.toList() ?? [])
      ..sort((a, b) => (a['seq'] as int).compareTo(b['seq'] as int));
    return all.where((p) => (p['seq'] as int) > afterSeq).take(limit).toList();
  }

  @override
  Future<List<Map<String, dynamic>>> goalChanges({
    required String userId,
    SyncCursor? after,
    int limit = 200,
  }) async {
    _check();
    return _changes(
      goals.values.where((g) => g['user_id'] == userId),
      after,
      limit,
    );
  }
}
