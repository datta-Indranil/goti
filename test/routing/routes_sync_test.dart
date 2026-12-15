import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/routing/data/routes_repository.dart';
import 'package:goti/routing/domain/route_models.dart';
import 'package:goti/sync/activity_sync_service.dart';
import 'package:goti/sync/pull_service.dart';

import '../helpers/fake_server.dart';
import '../helpers/test_database.dart';

RouteDraft draft({int points = 5, double? ascent = 40}) => RouteDraft(
  name: 'River loop',
  points: [
    for (var i = 0; i < points; i++)
      GeoPoint(23.78 + i * 0.001, 90.41, 10.0 + i),
  ],
  distanceM: 12000,
  ascentM: ascent,
  descentM: ascent == null ? null : 5,
  source: 'planned',
  routedBy: 'openrouteservice',
);

void main() {
  late FakeServer server;
  late AppDatabase a, b;
  final now = DateTime.utc(2026, 12, 16, 8);
  setUp(() {
    server = FakeServer();
    a = openTestDatabase();
    b = openTestDatabase();
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  ActivitySyncService push(AppDatabase db, {DateTime? at}) =>
      ActivitySyncService(
        db: db,
        remote: server,
        currentUserId: () => 'u1',
        clock: () => at ?? now,
        random: math.Random(1),
      );
  PullService pull(AppDatabase db) =>
      PullService(db: db, remote: server, currentUserId: () => 'u1');

  test('saving stores the line and figures; guests stay local', () async {
    final repo = RoutesRepository(a, clock: () => now);
    final id = await repo.save(draft(), userId: null);
    final r = await (a.select(
      a.savedRoutes,
    )..where((t) => t.id.equals(id))).getSingle();
    expect(r.difficulty, 'easy');
    expect(r.syncState, 'local_only');
    expect(await repo.points(id), hasLength(5));
    expect(await a.select(a.syncQueue).get(), isEmpty);

    final unknown = await repo.save(draft(ascent: null), userId: null);
    final u = await (a.select(
      a.savedRoutes,
    )..where((t) => t.id.equals(unknown))).getSingle();
    expect(u.elevationGainM, isNull);
    expect(u.difficulty, isNull, reason: 'no rating without climbing data');
    expect(
      () => repo.save(draft(points: 1), userId: null),
      throwsArgumentError,
    );
  });

  test('a route saved on one device appears on the other', () async {
    final id = await RoutesRepository(
      a,
      clock: () => now,
    ).save(draft(points: 2500), userId: 'u1');
    final report = await push(a).syncPending();
    expect(report.updated, 1);
    expect(server.routes[id]!['point_count'], 2500);
    expect(server.routePointsById[id], hasLength(2500));

    expect((await pull(b).pull()).routes, 1);
    final onB = await (b.select(
      b.savedRoutes,
    )..where((t) => t.id.equals(id))).getSingle();
    expect(onB.name, 'River loop');
    expect(onB.elevationGainM, 40);
    expect(
      await RoutesRepository(b).points(id),
      hasLength(2500),
      reason: 'paged in 1000s',
    );
  });

  test('a pull in the middle of an upload waits for the whole route', () async {
    final id = await RoutesRepository(
      a,
      clock: () => now,
    ).save(draft(), userId: 'u1');
    final row = (await (a.select(
      a.savedRoutes,
    )..where((t) => t.id.equals(id))).getSingle());
    // Simulate the first two steps of an upload only.
    await server.upsertRoute(ActivitySyncService.routeRow(row));
    await server.upsertRoutePoints([
      {
        'route_id': id,
        'user_id': 'u1',
        'seq': 0,
        'latitude': 23.78,
        'longitude': 90.41,
      },
      {
        'route_id': id,
        'user_id': 'u1',
        'seq': 1,
        'latitude': 23.781,
        'longitude': 90.41,
      },
    ]);
    expect((await pull(b).pull()).routes, 0, reason: 'incomplete: not taken');

    await push(a).syncPending(); // finishes the upload
    expect(
      (await pull(b).pull()).routes,
      1,
      reason: 'seen again after the last write',
    );
    expect(await RoutesRepository(b).points(id), hasLength(5));
  });

  test(
    'renames travel, deletes travel, tombstones go after confirmation',
    () async {
      final repoA = RoutesRepository(a, clock: () => now);
      final id = await repoA.save(draft(), userId: 'u1');
      await push(a).syncPending();
      await pull(b).pull();

      final later = now.add(const Duration(minutes: 5));
      await RoutesRepository(
        b,
        clock: () => later,
      ).updateDetails(id, name: 'Lake loop');
      await push(b, at: later).syncPending();
      await pull(a).pull();
      expect((await a.select(a.savedRoutes).getSingle()).name, 'Lake loop');

      await repoA.delete(id);
      expect(
        (await a.select(a.savedRoutes).getSingle()).deletedAt,
        isNotNull,
        reason: 'kept as a tombstone until the server confirms',
      );
      expect(
        await repoA.watchAll('u1').first,
        isEmpty,
        reason: 'hidden meanwhile',
      );
      await push(a).syncPending();
      expect(await a.select(a.savedRoutes).get(), isEmpty);
      expect(server.routes[id]!['deleted_at'], isNotNull);

      await pull(b).pull();
      expect(await b.select(b.savedRoutes).get(), isEmpty);
    },
  );

  test('device-only routes are deleted immediately', () async {
    final repo = RoutesRepository(a, clock: () => now);
    final id = await repo.save(draft(), userId: null);
    await repo.delete(id);
    expect(await a.select(a.savedRoutes).get(), isEmpty);
    expect(
      await a.select(a.routePoints).get(),
      isEmpty,
      reason: 'points cascade',
    );
  });
}
