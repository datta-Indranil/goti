import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../../core/providers.dart';
import '../../features/auth/application/auth_providers.dart';
import '../../sync/sync_providers.dart';
import '../data/goti_routing_provider.dart';
import '../data/routes_repository.dart';
import '../data/valhalla_provider.dart';
import '../domain/route_math.dart';
import '../domain/route_models.dart';

/// The configured routing engine, or null when this build has none.
final routingProviderProvider = Provider<RoutingProvider?>((ref) {
  final config = ref.watch(appConfigProvider);
  switch (config.routingProvider) {
    case RoutingProviderKind.goti:
      return GotiRoutingProvider(
        ref.watch(supabaseClientProvider),
        isSignedIn: () => ref.read(currentUserIdProvider) != null,
      );
    case RoutingProviderKind.valhalla:
      final client = http.Client();
      ref.onDispose(client.close);
      return ValhallaRoutingProvider(client, config.routingBaseUrl);
    case RoutingProviderKind.none:
      return null;
  }
});

final routesRepositoryProvider = Provider<RoutesRepository>(
  (ref) => RoutesRepository(
    ref.watch(databaseProvider),
    clock: ref.watch(clockProvider),
  ),
);

class PlannerLeg {
  const PlannerLeg({
    this.result,
    this.loading = false,
    this.error,
    this.straight = false,
  });

  final RoutingResult? result;
  final bool loading;
  final RoutingException? error;

  /// Drawn as a straight line by the user's choice, never routed.
  final bool straight;
}

class PlannerState {
  const PlannerState({
    this.waypoints = const [],
    this.legs = const [],
    this.options = const RouteOptions(),
    this.straightLines = false,
    this.hasEngine = true,
  });

  final List<GeoPoint> waypoints;

  /// One per gap between consecutive waypoints.
  final List<PlannerLeg> legs;
  final RouteOptions options;

  /// New gaps are joined with straight lines instead of routed.
  final bool straightLines;

  /// False when this build has no routing engine.
  final bool hasEngine;

  bool get isEmpty => waypoints.isEmpty;
  bool get busy => legs.any((l) => l.loading);
  bool get canSave => route != null;
  bool get hasStraight => legs.any((l) => l.straight);

  RoutingException? get error =>
      legs.map((l) => l.error).whereType<RoutingException>().firstOrNull;

  /// The whole route, once every gap has a line.
  RoutingResult? get route {
    if (legs.isEmpty || legs.any((l) => l.result == null)) return null;
    return joinLegs([for (final l in legs) l.result!]);
  }

  /// Lines to draw now, including finished legs while others load.
  List<List<GeoPoint>> get lines => [
    for (final l in legs)
      if (l.result != null) l.result!.points,
  ];

  PlannerState copyWith({
    List<GeoPoint>? waypoints,
    List<PlannerLeg>? legs,
    RouteOptions? options,
    bool? straightLines,
  }) => PlannerState(
    waypoints: waypoints ?? this.waypoints,
    legs: legs ?? this.legs,
    options: options ?? this.options,
    straightLines: straightLines ?? this.straightLines,
    hasEngine: hasEngine,
  );
}

/// Tap-to-plan: each gap between waypoints is routed on its own, so adding a
/// point costs one request, and results are cached for undo and redo.
class RoutePlanner extends Notifier<PlannerState> {
  static const maxWaypoints = 25;

  final _cache = <String, RoutingResult>{};

  RoutingProvider? get _engine => ref.read(routingProviderProvider);

  @override
  PlannerState build() {
    final hasEngine = ref.watch(routingProviderProvider) != null;
    return PlannerState(hasEngine: hasEngine, straightLines: !hasEngine);
  }

  static String _key(GeoPoint a, GeoPoint b, RouteOptions o, bool straight) =>
      straight
      ? 'S|${a.lat},${a.lon}|${b.lat},${b.lon}'
      : 'R|${a.lat},${a.lon}|${b.lat},${b.lon}|${o.profile.name}|'
            '${o.avoidHills}|${o.preferQuietRoads}';

  /// Returns false when the plan already has [maxWaypoints].
  bool addWaypoint(GeoPoint p) {
    if (state.waypoints.length >= maxWaypoints) return false;
    final waypoints = [...state.waypoints, GeoPoint(p.lat, p.lon)];
    final legs = [...state.legs];
    if (waypoints.length >= 2) {
      legs.add(PlannerLeg(loading: true, straight: state.straightLines));
    }
    state = state.copyWith(waypoints: waypoints, legs: legs);
    if (legs.isNotEmpty) _computeLeg(legs.length - 1);
    return true;
  }

  void undo() {
    if (state.waypoints.isEmpty) return;
    state = state.copyWith(
      waypoints: state.waypoints.sublist(0, state.waypoints.length - 1),
      legs: state.legs.isEmpty
          ? const []
          : state.legs.sublist(0, state.legs.length - 1),
    );
  }

  void clear() => state = state.copyWith(waypoints: const [], legs: const []);

  /// Back to the start, as the last waypoint.
  void closeLoop() {
    if (state.waypoints.length >= 2) addWaypoint(state.waypoints.first);
  }

  /// Rides the plan the other way. Legs are routed again: one-way streets
  /// make the reverse a different route.
  void reverse() {
    if (state.waypoints.length < 2) return;
    state = state.copyWith(
      waypoints: state.waypoints.reversed.toList(),
      legs: [
        for (final l in state.legs.reversed)
          PlannerLeg(loading: true, straight: l.straight),
      ],
    );
    _recomputeAll();
  }

  void setOptions(RouteOptions o) {
    if (o == state.options) return;
    state = state.copyWith(
      options: o,
      legs: [
        for (final l in state.legs)
          l.straight ? l : PlannerLeg(loading: true, result: l.result),
      ],
    );
    _recomputeAll();
  }

  /// How new gaps are joined. Existing ones keep their line.
  void setStraightLines(bool on) {
    if (!state.hasEngine && !on) return;
    state = state.copyWith(straightLines: on);
  }

  /// Joins every failed gap with a straight line.
  void useStraightForFailed() {
    final legs = [
      for (final l in state.legs)
        l.error != null ? const PlannerLeg(loading: true, straight: true) : l,
    ];
    state = state.copyWith(legs: legs);
    _recomputeAll();
  }

  void retry() {
    state = state.copyWith(
      legs: [
        for (final l in state.legs)
          l.error != null ? PlannerLeg(loading: true, straight: l.straight) : l,
      ],
    );
    _recomputeAll();
  }

  void _recomputeAll() {
    for (var i = 0; i < state.legs.length; i++) {
      if (state.legs[i].loading) _computeLeg(i);
    }
  }

  Future<void> _computeLeg(int i) async {
    final s = state;
    final a = s.waypoints[i], b = s.waypoints[i + 1];
    final straight = s.legs[i].straight;
    final key = _key(a, b, s.options, straight);

    RoutingResult? result;
    RoutingException? error;
    final cached = _cache[key];
    if (straight) {
      result = straightSegment(a, b);
    } else if (cached != null) {
      result = cached;
    } else {
      final engine = _engine;
      if (engine == null) {
        error = const RoutingException(RoutingFailure.notConfigured);
      } else {
        try {
          result = await engine.route([a, b], s.options);
          _cache[key] = result;
        } on RoutingException catch (e) {
          error = e;
        }
      }
    }
    if (!ref.mounted) return;
    // Apply only if this gap is still the same gap with the same settings.
    final now = state;
    if (i >= now.legs.length || i + 1 >= now.waypoints.length) return;
    final stillSame =
        _key(
          now.waypoints[i],
          now.waypoints[i + 1],
          now.options,
          now.legs[i].straight,
        ) ==
        key;
    if (!stillSame) return;
    final legs = [...now.legs];
    legs[i] = PlannerLeg(result: result, error: error, straight: straight);
    state = now.copyWith(legs: legs);
  }

  /// Saves the finished plan and starts over. Returns the new route's id.
  Future<String> save(String name) async {
    final route = state.route;
    if (route == null) throw StateError('The route is not complete');
    final id = await ref
        .read(routesRepositoryProvider)
        .save(
          RouteDraft.fromResult(name, route),
          userId: ref.read(currentUserIdProvider),
        );
    ref.read(activitySyncServiceProvider).syncPending().ignore();
    clear();
    return id;
  }
}

final routePlannerProvider = NotifierProvider<RoutePlanner, PlannerState>(
  RoutePlanner.new,
);
