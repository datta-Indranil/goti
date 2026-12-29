import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/features/auth/application/auth_providers.dart';
import 'package:goti/routing/application/route_planner.dart';
import 'package:goti/routing/domain/route_math.dart';
import 'package:goti/routing/domain/route_models.dart';
import 'package:goti/sync/sync_providers.dart';

import '../helpers/test_database.dart';

/// Answers each request when the test says so.
class ScriptedEngine implements RoutingProvider {
  final requests = <(List<GeoPoint>, RouteOptions, Completer<RoutingResult>)>[];

  @override
  String get name => 'test engine';

  @override
  Future<RoutingResult> route(List<GeoPoint> w, RouteOptions o) {
    final c = Completer<RoutingResult>();
    requests.add((w, o, c));
    return c.future;
  }

  /// A three-point "road" line with 10 m of climb.
  void answer(int i) {
    final (w, _, c) = requests[i];
    final mid = GeoPoint(
      (w[0].lat + w[1].lat) / 2 + 0.001,
      (w[0].lon + w[1].lon) / 2,
      20,
    );
    c.complete(
      RoutingResult(
        points: [
          GeoPoint(w[0].lat, w[0].lon, 10),
          mid,
          GeoPoint(w[1].lat, w[1].lon, 15),
        ],
        distanceM: lineLengthM([w[0], mid, w[1]]),
        ascentM: 10,
        descentM: 5,
        provider: 'test engine',
      ),
    );
  }

  void fail(int i, RoutingFailure f) =>
      requests[i].$3.completeError(RoutingException(f));
}

void main() {
  late ScriptedEngine engine;
  late ProviderContainer c;
  late AppDatabase db;
  const p1 = GeoPoint(23.78, 90.41),
      p2 = GeoPoint(23.79, 90.41),
      p3 = GeoPoint(23.79, 90.42);

  setUp(() {
    engine = ScriptedEngine();
    db = openTestDatabase();
    c = ProviderContainer(
      overrides: [
        routingProviderProvider.overrideWithValue(engine),
        databaseProvider.overrideWithValue(db),
        currentUserIdProvider.overrideWithValue(null),
        syncRemoteProvider.overrideWithValue(null),
      ],
    );
    c.listen(routePlannerProvider, (_, _) {});
  });
  tearDown(() async {
    c.dispose();
    await db.close();
  });

  RoutePlanner planner() => c.read(routePlannerProvider.notifier);
  PlannerState state() => c.read(routePlannerProvider);

  test('each new waypoint routes one gap', () async {
    planner().addWaypoint(p1);
    expect(engine.requests, isEmpty);
    planner().addWaypoint(p2);
    planner().addWaypoint(p3);
    expect(engine.requests.map((r) => r.$1), [
      [p1, p2],
      [p2, p3],
    ]);
    expect(state().busy, isTrue);
    expect(state().route, isNull);

    engine.answer(1);
    await pumpEventQueue();
    expect(state().lines, hasLength(1), reason: 'finished gaps draw at once');
    engine.answer(0);
    await pumpEventQueue();
    final r = state().route!;
    expect(r.points, hasLength(5));
    expect(r.ascentM, 20);
    expect(state().canSave, isTrue);
  });

  test('a late answer for a removed gap is ignored', () async {
    planner()
      ..addWaypoint(p1)
      ..addWaypoint(p2)
      ..undo();
    engine.answer(0);
    await pumpEventQueue();
    expect(state().waypoints, [p1]);
    expect(state().legs, isEmpty);
  });

  test('undo and redo reuse cached routes', () async {
    planner()
      ..addWaypoint(p1)
      ..addWaypoint(p2);
    engine.answer(0);
    await pumpEventQueue();
    planner()
      ..undo()
      ..addWaypoint(p2);
    await pumpEventQueue();
    expect(engine.requests, hasLength(1));
    expect(state().route, isNotNull);
  });

  test('failures are shown and can be retried or drawn straight', () async {
    planner()
      ..addWaypoint(p1)
      ..addWaypoint(p2);
    engine.fail(0, RoutingFailure.offline);
    await pumpEventQueue();
    expect(state().error?.failure, RoutingFailure.offline);
    expect(state().route, isNull, reason: 'never a silent straight line');

    planner().retry();
    engine.answer(1);
    await pumpEventQueue();
    expect(state().error, isNull);
    expect(state().route!.provider, 'test engine');

    planner().addWaypoint(p3);
    engine.fail(2, RoutingFailure.noRoute);
    await pumpEventQueue();
    planner().useStraightForFailed();
    await pumpEventQueue();
    final r = state().route!;
    expect(state().hasStraight, isTrue);
    expect(r.provider, 'test engine + straight line');
    expect(r.ascentM, isNull, reason: 'climb unknown on straight parts');
  });

  test(
    'changing the bike type re-routes; straight gaps stay straight',
    () async {
      planner()
        ..setStraightLines(true)
        ..addWaypoint(p1)
        ..addWaypoint(p2)
        ..setStraightLines(false)
        ..addWaypoint(p3);
      engine.answer(0);
      await pumpEventQueue();
      planner().setOptions(const RouteOptions(profile: RouteProfile.road));
      expect(engine.requests, hasLength(2), reason: 'only the routed gap');
      expect(engine.requests[1].$2.profile, RouteProfile.road);
      engine.answer(1);
      await pumpEventQueue();
      expect(state().legs.first.straight, isTrue);
      expect(state().route, isNotNull);
    },
  );

  test('reverse routes the other way; close loop returns to start', () async {
    planner()
      ..addWaypoint(p1)
      ..addWaypoint(p2)
      ..reverse();
    expect(state().waypoints, [p2, p1]);
    expect(engine.requests.last.$1, [p2, p1]);
    planner().closeLoop();
    expect(state().waypoints, [p2, p1, p2]);
  });

  test('saving stores the route and starts a new plan', () async {
    planner()
      ..addWaypoint(p1)
      ..addWaypoint(p2);
    engine.answer(0);
    await pumpEventQueue();
    final id = await planner().save('Morning loop');
    final saved = await (db.select(
      db.savedRoutes,
    )..where((t) => t.id.equals(id))).getSingle();
    expect(saved.name, 'Morning loop');
    expect(saved.routedBy, 'test engine');
    expect(saved.elevationGainM, 10);
    expect(state().isEmpty, isTrue);
  });

  test('no more than 25 waypoints', () {
    for (var i = 0; i < 25; i++) {
      expect(planner().addWaypoint(GeoPoint(23.7 + i * 0.001, 90.4)), isTrue);
    }
    expect(planner().addWaypoint(p1), isFalse);
  });

  test(
    'without an engine the planner draws straight lines from the start',
    () async {
      final none = ProviderContainer(
        overrides: [
          routingProviderProvider.overrideWithValue(null),
          databaseProvider.overrideWithValue(db),
          currentUserIdProvider.overrideWithValue(null),
        ],
      );
      addTearDown(none.dispose);
      none.listen(routePlannerProvider, (_, _) {});
      final p = none.read(routePlannerProvider.notifier);
      expect(none.read(routePlannerProvider).straightLines, isTrue);
      p
        ..setStraightLines(false) // ignored: nothing to route with
        ..addWaypoint(p1)
        ..addWaypoint(p2);
      await pumpEventQueue();
      expect(
        none.read(routePlannerProvider).route!.provider,
        straightLineProvider,
      );
    },
  );

  group('editing points', () {
    const p4 = GeoPoint(23.80, 90.42);
    RoutePlanner planner() => c.read(routePlannerProvider.notifier);
    PlannerState state() => c.read(routePlannerProvider);

    Future<void> answerAll() async {
      for (var i = 0; i < engine.requests.length; i++) {
        if (!engine.requests[i].$3.isCompleted) engine.answer(i);
      }
      await pumpEventQueue();
    }

    test('names follow their points through undo, reverse and loops', () async {
      planner()
        ..addWaypoint(p1, name: 'Home')
        ..addWaypoint(p2)
        ..addWaypoint(p3, name: 'Lake');
      await answerAll();
      expect(state().names, ['Home', null, 'Lake']);
      planner().reverse();
      expect(state().names, ['Lake', null, 'Home']);
      planner().closeLoop();
      expect(state().names, ['Lake', null, 'Home', 'Lake']);
      planner().undo();
      expect(state().names, ['Lake', null, 'Home']);
      planner().clear();
      expect(state().names, isEmpty);
    });

    test(
      'removing a middle point joins its neighbours with one new leg',
      () async {
        planner()
          ..addWaypoint(p1)
          ..addWaypoint(p2)
          ..addWaypoint(p3)
          ..addWaypoint(p4);
        await answerAll();
        expect(state().legs, hasLength(3));
        final before = engine.requests.length;

        planner().removeWaypoint(1);
        expect(state().waypoints, [p1, p3, p4]);
        expect(state().legs, hasLength(2));
        expect(state().legs.first.loading, isTrue);
        expect(engine.requests.length, before + 1);
        expect(engine.requests.last.$1, [p1, p3], reason: 'only the new gap');
        await answerAll();
        expect(state().route, isNotNull);
      },
    );

    test('removing an end point just drops its leg', () async {
      planner()
        ..addWaypoint(p1)
        ..addWaypoint(p2)
        ..addWaypoint(p3);
      await answerAll();
      final before = engine.requests.length;
      planner().removeWaypoint(0);
      expect(state().waypoints, [p2, p3]);
      expect(state().legs, hasLength(1));
      expect(state().route, isNotNull, reason: 'the remaining leg is kept');
      planner().removeWaypoint(1);
      expect(state().waypoints, [p2]);
      expect(state().legs, isEmpty);
      expect(engine.requests.length, before, reason: 'nothing to route');
    });

    test('a removed gap of two straight legs stays straight', () async {
      planner()
        ..setStraightLines(true)
        ..addWaypoint(p1)
        ..addWaypoint(p2)
        ..addWaypoint(p3);
      await pumpEventQueue();
      planner().removeWaypoint(1);
      await pumpEventQueue();
      expect(state().legs.single.straight, isTrue);
      expect(engine.requests, isEmpty);
    });

    test('moving a point re-plans the legs on both sides, and drops its '
        'search name', () async {
      planner()
        ..addWaypoint(p1)
        ..addWaypoint(p2, name: 'Bridge')
        ..addWaypoint(p3);
      await answerAll();
      final before = engine.requests.length;
      planner().moveWaypoint(1, p4);
      expect(state().waypoints, [p1, p4, p3]);
      expect(state().names, [null, null, null]);
      expect(engine.requests.length, before + 2);
      expect(engine.requests[before].$1, [p1, p4]);
      expect(engine.requests[before + 1].$1, [p4, p3]);
      await answerAll();
      expect(state().route, isNotNull);

      planner().moveWaypoint(0, p2, name: 'Start square');
      expect(state().names.first, 'Start square');
      expect(engine.requests.length, before + 3, reason: 'one leg at an end');
    });

    test('an answer for a gap that changed meanwhile is ignored', () async {
      planner()
        ..addWaypoint(p1)
        ..addWaypoint(p2);
      planner().moveWaypoint(1, p3);
      engine.answer(0); // for p1→p2, no longer a gap
      await pumpEventQueue();
      expect(state().legs.single.result, isNull);
      engine.answer(1);
      await pumpEventQueue();
      expect(state().legs.single.result!.points.last.lat, p3.lat);
    });
  });
}
