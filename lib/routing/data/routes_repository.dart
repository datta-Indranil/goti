import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../domain/route_math.dart';
import '../domain/route_models.dart';

/// A saved route ready to store: geometry plus figures.
class RouteDraft {
  const RouteDraft({
    required this.name,
    required this.points,
    required this.distanceM,
    required this.source,
    this.description,
    this.ascentM,
    this.descentM,
    this.routedBy,
  });

  /// From a planned route.
  factory RouteDraft.fromResult(String name, RoutingResult r) => RouteDraft(
    name: name,
    points: r.points,
    distanceM: r.distanceM,
    ascentM: r.ascentM,
    descentM: r.descentM,
    source: 'planned',
    routedBy: r.provider,
  );

  final String name;
  final String? description;
  final List<GeoPoint> points;
  final double distanceM;
  final double? ascentM;
  final double? descentM;

  /// planned | imported | from_activity
  final String source;
  final String? routedBy;
}

/// Local-first saved routes. Account routes are queued for the server in the
/// same transaction.
class RoutesRepository {
  RoutesRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  static const maxPoints = 50000;

  Expression<bool> _visible($SavedRoutesTable t, String? userId) =>
      t.deletedAt.isNull() &
      (userId == null
          ? t.userId.isNull()
          : (t.userId.equals(userId) | t.userId.isNull()));

  /// Routes visible to [userId], newest first.
  Stream<List<LocalRoute>> watchAll(String? userId) =>
      (_db.select(_db.savedRoutes)
            ..where((t) => _visible(t, userId))
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .watch();

  Stream<LocalRoute?> watch(String id) => (_db.select(
    _db.savedRoutes,
  )..where((t) => t.id.equals(id))).watchSingleOrNull();

  Future<List<GeoPoint>> points(String routeId) async {
    final rows =
        await (_db.select(_db.routePoints)
              ..where((t) => t.routeId.equals(routeId))
              ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
            .get();
    return [
      for (final r in rows) GeoPoint(r.latitude, r.longitude, r.elevation),
    ];
  }

  Future<String> save(RouteDraft d, {required String? userId}) {
    if (d.points.length < 2) {
      throw ArgumentError('A route needs at least two points');
    }
    if (d.points.length > maxPoints) {
      throw ArgumentError('A route can have at most $maxPoints points');
    }
    final id = const Uuid().v4();
    final now = _clock().toUtc();
    final name = d.name.trim().isEmpty ? 'Route' : d.name.trim();
    return _db.transaction(() async {
      await _db
          .into(_db.savedRoutes)
          .insert(
            SavedRoutesCompanion.insert(
              id: id,
              userId: Value(userId),
              name: name.length > 120 ? name.substring(0, 120) : name,
              description: Value(d.description),
              source: Value(d.source),
              distanceM: d.distanceM,
              elevationGainM: Value(d.ascentM),
              elevationLossM: Value(d.descentM),
              difficulty: Value(
                d.ascentM == null
                    ? null
                    : difficultyOf(d.distanceM, d.ascentM!).dbName,
              ),
              routedBy: Value(d.routedBy),
              clientUpdatedAt: now,
              createdAt: Value(now),
              syncState: Value(userId == null ? 'local_only' : 'pending'),
            ),
          );
      await _db.batch((b) {
        b.insertAll(_db.routePoints, [
          for (var i = 0; i < d.points.length; i++)
            RoutePointsCompanion.insert(
              routeId: id,
              seq: i,
              latitude: d.points[i].lat,
              longitude: d.points[i].lon,
              elevation: Value(d.points[i].ele),
            ),
        ]);
      });
      if (userId != null) await _enqueue(id, 'upsert');
      return id;
    });
  }

  Future<void> updateDetails(
    String id, {
    required String name,
    String? description,
    String? visibility,
  }) => _db.transaction(() async {
    final r = await (_db.select(
      _db.savedRoutes,
    )..where((t) => t.id.equals(id))).getSingle();
    final trimmed = name.trim().isEmpty ? r.name : name.trim();
    await (_db.update(_db.savedRoutes)..where((t) => t.id.equals(id))).write(
      SavedRoutesCompanion(
        name: Value(trimmed.length > 120 ? trimmed.substring(0, 120) : trimmed),
        description: Value(description),
        visibility: visibility == null
            ? const Value.absent()
            : Value(visibility),
        clientUpdatedAt: Value(_clock().toUtc()),
        syncState: Value(r.userId == null ? 'local_only' : 'pending'),
      ),
    );
    if (r.userId != null) await _enqueue(id, 'upsert');
  });

  /// A recorded ride's track as a route: accepted positions at least 10 m
  /// apart (at most [maxPoints]), with the ride's own distance and climb.
  Future<String> saveFromActivity(
    String activityId, {
    required String? userId,
  }) async {
    final a = await (_db.select(
      _db.activities,
    )..where((t) => t.id.equals(activityId))).getSingle();
    final rows =
        await (_db.select(_db.processedPoints)
              ..where(
                (t) =>
                    t.activityId.equals(activityId) &
                    t.status.equals('accepted'),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
            .get();
    final points = <GeoPoint>[];
    var lastD = double.negativeInfinity;
    for (final r in rows) {
      if (r.distanceM - lastD < 10 && r != rows.last) continue;
      points.add(
        GeoPoint(
          r.smoothedLatitude ?? r.latitude,
          r.smoothedLongitude ?? r.longitude,
          r.altitude,
        ),
      );
      lastD = r.distanceM;
    }
    final thinned = points.length <= maxPoints
        ? points
        : [
            for (var i = 0; i < maxPoints; i++)
              points[(i * (points.length - 1) / (maxPoints - 1)).round()],
          ];
    return save(
      RouteDraft(
        name: a.title,
        points: thinned,
        distanceM: a.distanceM,
        ascentM: a.elevationGainM,
        descentM: a.elevationLossM,
        source: 'from_activity',
        routedBy: 'recorded ride',
      ),
      userId: userId,
    );
  }

  Future<void> setOfflineRegion(String id, int? regionId) =>
      (_db.update(_db.savedRoutes)..where((t) => t.id.equals(id))).write(
        SavedRoutesCompanion(offlineRegionId: Value(regionId)),
      );

  /// Device-only routes go now. Account routes become a tombstone that is
  /// removed once the server confirms the delete.
  Future<void> delete(String id) => _db.transaction(() async {
    final r = await (_db.select(
      _db.savedRoutes,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (r == null) return;
    await (_db.delete(_db.syncQueue)..where(
          (t) =>
              t.entityType.equals('route') &
              t.entityId.equals(id) &
              t.operation.equals('upsert'),
        ))
        .go();
    if (r.userId == null || r.syncState == 'local_only') {
      await (_db.delete(_db.savedRoutes)..where((t) => t.id.equals(id))).go();
      return;
    }
    await (_db.update(_db.savedRoutes)..where((t) => t.id.equals(id))).write(
      SavedRoutesCompanion(
        deletedAt: Value(_clock().toUtc()),
        clientUpdatedAt: Value(_clock().toUtc()),
      ),
    );
    await _enqueue(id, 'delete');
  });

  Future<void> _enqueue(String id, String op) => _db
      .into(_db.syncQueue)
      .insert(
        SyncQueueCompanion.insert(
          entityType: 'route',
          entityId: id,
          operation: op,
          nextAttemptAt: _clock().toUtc(),
        ),
        onConflict: DoUpdate(
          (_) => SyncQueueCompanion(
            attempts: const Value(0),
            state: const Value('pending'),
            nextAttemptAt: Value(_clock().toUtc()),
          ),
          target: [
            _db.syncQueue.entityType,
            _db.syncQueue.entityId,
            _db.syncQueue.operation,
          ],
        ),
      );
}
