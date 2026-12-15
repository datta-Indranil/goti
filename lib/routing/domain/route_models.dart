/// Route planning types shared by the routing engines, the planner and
/// saved routes. Pure Dart.
library;

class GeoPoint {
  const GeoPoint(this.lat, this.lon, [this.ele]);

  final double lat;
  final double lon;

  /// Metres above sea level, when known.
  final double? ele;

  @override
  bool operator ==(Object other) =>
      other is GeoPoint &&
      other.lat == lat &&
      other.lon == lon &&
      other.ele == ele;

  @override
  int get hashCode => Object.hash(lat, lon, ele);

  @override
  String toString() => 'GeoPoint($lat, $lon${ele == null ? '' : ', $ele'})';
}

/// Bike type for routing. Each engine maps it to its own profile.
enum RouteProfile {
  regular('Everyday', 'cycling-regular', 'hybrid'),
  road('Road bike', 'cycling-road', 'road'),
  mountain('Mountain bike', 'cycling-mountain', 'mountain'),
  electric('E-bike', 'cycling-electric', 'hybrid');

  const RouteProfile(this.label, this.orsProfile, this.valhallaBicycleType);

  final String label;

  /// openrouteservice profile name.
  final String orsProfile;

  /// Valhalla `costing_options.bicycle.bicycle_type`.
  final String valhallaBicycleType;
}

class RouteOptions {
  const RouteOptions({
    this.profile = RouteProfile.regular,
    this.avoidHills = false,
    this.preferQuietRoads = true,
  });

  final RouteProfile profile;
  final bool avoidHills;

  /// Prefer cycleways and quiet streets over main roads.
  final bool preferQuietRoads;

  RouteOptions copyWith({
    RouteProfile? profile,
    bool? avoidHills,
    bool? preferQuietRoads,
  }) => RouteOptions(
    profile: profile ?? this.profile,
    avoidHills: avoidHills ?? this.avoidHills,
    preferQuietRoads: preferQuietRoads ?? this.preferQuietRoads,
  );

  @override
  bool operator ==(Object other) =>
      other is RouteOptions &&
      other.profile == profile &&
      other.avoidHills == avoidHills &&
      other.preferQuietRoads == preferQuietRoads;

  @override
  int get hashCode => Object.hash(profile, avoidHills, preferQuietRoads);
}

/// Elevation at a distance along a route.
class ElevationSample {
  const ElevationSample(this.distanceM, this.elevationM);

  final double distanceM;
  final double elevationM;
}

/// A route between waypoints as an engine returned it.
class RoutingResult {
  const RoutingResult({
    required this.points,
    required this.distanceM,
    required this.provider,
    this.ascentM,
    this.descentM,
    this.durationS,
    this.elevation = const [],
  });

  /// The line to draw, in order.
  final List<GeoPoint> points;
  final double distanceM;

  /// Null when the engine returned no elevation.
  final double? ascentM;
  final double? descentM;

  /// The engine's riding-time estimate.
  final double? durationS;

  /// Elevation along the route for the profile chart (may be empty).
  final List<ElevationSample> elevation;

  /// Who computed it, for attribution: "openrouteservice", "Valhalla", or
  /// "straight line" for manual segments.
  final String provider;
}

enum RoutingFailure {
  /// No network, or the engine didn't answer.
  offline,

  /// Too many routing requests; try again later.
  rateLimited,

  /// The engine found no route between these points.
  noRoute,

  /// Routing through GOTI's server needs an account.
  signInRequired,

  /// No routing engine is configured in this build.
  notConfigured,

  /// The engine failed in another way.
  server,
}

class RoutingException implements Exception {
  const RoutingException(this.failure, [this.detail]);

  final RoutingFailure failure;
  final String? detail;

  String get message => switch (failure) {
    RoutingFailure.offline => "The routing service can't be reached.",
    RoutingFailure.rateLimited =>
      'Too many routes planned in a short time. Try again in a few minutes.',
    RoutingFailure.noRoute =>
      'No cycling route was found between these points.',
    RoutingFailure.signInRequired => 'Sign in to plan routes along roads.',
    RoutingFailure.notConfigured => 'Road routing is not set up in this build.',
    RoutingFailure.server => 'The routing service returned an error.',
  };

  @override
  String toString() =>
      'RoutingException($failure${detail == null ? '' : ': $detail'})';
}

/// A routing engine. Implementations never invent geometry: on failure they
/// throw [RoutingException].
abstract interface class RoutingProvider {
  /// Display name for attribution.
  String get name;

  Future<RoutingResult> route(List<GeoPoint> waypoints, RouteOptions options);
}
