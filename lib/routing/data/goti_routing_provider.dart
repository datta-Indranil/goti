import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/route_math.dart';
import '../domain/route_models.dart';

/// Routes through GOTI's `route` Edge Function, which calls openrouteservice
/// with a key that never leaves the server and applies a per-user quota.
class GotiRoutingProvider implements RoutingProvider {
  GotiRoutingProvider(this._client, {required this.isSignedIn});

  final SupabaseClient? _client;
  final bool Function() isSignedIn;

  @override
  String get name => 'openrouteservice';

  static Map<String, Object?> requestBody(
    List<GeoPoint> waypoints,
    RouteOptions o,
  ) => {
    'waypoints': [
      for (final w in waypoints) [w.lon, w.lat],
    ],
    'profile': o.profile.orsProfile,
    'avoid_hills': o.avoidHills,
    'prefer_quiet': o.preferQuietRoads,
  };

  @override
  Future<RoutingResult> route(
    List<GeoPoint> waypoints,
    RouteOptions options,
  ) async {
    final client = _client;
    if (client == null) {
      throw const RoutingException(RoutingFailure.notConfigured);
    }
    if (!isSignedIn()) {
      throw const RoutingException(RoutingFailure.signInRequired);
    }
    final FunctionResponse res;
    try {
      res = await client.functions.invoke(
        'route',
        body: requestBody(waypoints, options),
      );
    } on FunctionException catch (e) {
      throw RoutingException(switch (e.status) {
        401 => RoutingFailure.signInRequired,
        429 => RoutingFailure.rateLimited,
        422 => RoutingFailure.noRoute,
        _ => RoutingFailure.server,
      }, 'HTTP ${e.status}');
    } on Object catch (e) {
      throw RoutingException(RoutingFailure.offline, '$e');
    }
    return parse(res.data);
  }

  /// Parses the function's normalised response (public for tests):
  /// `{provider, distance_m, ascent_m, descent_m, duration_s,
  ///   coordinates: [[lon, lat, ele?], …]}`.
  static RoutingResult parse(Object? data) {
    if (data is! Map) {
      throw const RoutingException(RoutingFailure.server, 'bad response');
    }
    final coords = (data['coordinates'] as List?) ?? const [];
    final points = <GeoPoint>[
      for (final c in coords)
        if (c is List && c.length >= 2)
          GeoPoint(
            (c[1] as num).toDouble(),
            (c[0] as num).toDouble(),
            c.length > 2 ? (c[2] as num?)?.toDouble() : null,
          ),
    ];
    if (points.length < 2) {
      throw const RoutingException(RoutingFailure.noRoute, 'empty geometry');
    }
    final elevations = [
      for (final p in points)
        if (p.ele != null) p.ele!,
    ];
    final computed = elevations.length >= 2 ? climbOf(elevations) : null;
    return RoutingResult(
      points: points,
      distanceM: (data['distance_m'] as num).toDouble(),
      ascentM: (data['ascent_m'] as num?)?.toDouble() ?? computed?.ascent,
      descentM: (data['descent_m'] as num?)?.toDouble() ?? computed?.descent,
      durationS: (data['duration_s'] as num?)?.toDouble(),
      elevation: elevationAlong(points),
      provider: (data['provider'] as String?) ?? 'openrouteservice',
    );
  }
}
