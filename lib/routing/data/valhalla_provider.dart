import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:http/http.dart' as http;

import '../../core/app_info.dart';
import '../domain/route_math.dart';
import '../domain/route_models.dart';

/// A Valhalla server (https://valhalla.github.io/valhalla/api/route/
/// api-reference/): self-hosted, or the public FOSSGIS instance. No key;
/// bicycle costing per request.
///
/// Requests carry GOTI's User-Agent and are spaced at least [minInterval]
/// apart, as the FOSSGIS usage policy asks (at most one per second).
class ValhallaRoutingProvider implements RoutingProvider {
  ValhallaRoutingProvider(
    this._client,
    this.baseUrl, {
    this.minInterval = const Duration(seconds: 1),
  });

  final http.Client _client;
  final String baseUrl;
  final Duration minInterval;

  /// The public demo server run by FOSSGIS e.V. Fair use: at most one
  /// request per second, no heavy use, identify the app, credit it.
  static const fossgisUrl = 'https://valhalla1.openstreetmap.de';

  /// When the next request may start.
  Future<void> _slot = Future.value();

  Future<void> _waitTurn() {
    final mine = _slot;
    _slot = mine.then((_) => Future<void>.delayed(minInterval));
    return mine;
  }

  /// Metres between elevation samples (the documentation recommends 30).
  static const elevationInterval = 30.0;

  @override
  String get name => isFossgis ? 'Valhalla (FOSSGIS)' : 'Valhalla';

  bool get isFossgis =>
      Uri.tryParse(baseUrl)?.host.endsWith('openstreetmap.de') ?? false;

  /// The JSON request body (public for tests).
  static Map<String, Object?> requestBody(
    List<GeoPoint> waypoints,
    RouteOptions o,
  ) => {
    'locations': [
      for (final w in waypoints) {'lat': w.lat, 'lon': w.lon, 'type': 'break'},
    ],
    'costing': 'bicycle',
    'costing_options': {
      'bicycle': {
        'bicycle_type': o.profile.valhallaBicycleType,
        'use_hills': o.avoidHills ? 0.1 : 0.5,
        'use_roads': o.preferQuietRoads ? 0.2 : 0.6,
        if (o.profile == RouteProfile.electric) 'cycling_speed': 25,
      },
    },
    'units': 'kilometers',
    'elevation_interval': elevationInterval,
    'directions_type': 'none',
  };

  @override
  Future<RoutingResult> route(
    List<GeoPoint> waypoints,
    RouteOptions options,
  ) async {
    await _waitTurn();
    final http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/route'),
            headers: {
              'Content-Type': 'application/json',
              'User-Agent': AppInfo.userAgent,
            },
            body: jsonEncode(requestBody(waypoints, options)),
          )
          .timeout(const Duration(seconds: 20));
    } on SocketException catch (e) {
      throw RoutingException(RoutingFailure.offline, e.message);
    } on TimeoutException {
      throw const RoutingException(RoutingFailure.offline, 'timeout');
    } on http.ClientException catch (e) {
      throw RoutingException(RoutingFailure.offline, e.message);
    }
    return parse(res.statusCode, res.body, provider: name);
  }

  /// Parses a Valhalla `/route` response (public for tests).
  static RoutingResult parse(
    int status,
    String body, {
    String provider = 'Valhalla',
  }) {
    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      throw RoutingException(RoutingFailure.server, 'HTTP $status, not JSON');
    }
    if (status == 429) throw const RoutingException(RoutingFailure.rateLimited);
    if (status != 200) {
      final code = json is Map ? json['error_code'] : null;
      // 171: no suitable edges near a location; 442/443: no path found.
      if (code == 171 || code == 442 || code == 443) {
        throw RoutingException(RoutingFailure.noRoute, '$code');
      }
      throw RoutingException(RoutingFailure.server, 'HTTP $status ($code)');
    }
    final trip =
        (json! as Map<String, dynamic>)['trip'] as Map<String, dynamic>;
    final legs = (trip['legs'] as List).cast<Map<String, dynamic>>();
    final points = <GeoPoint>[];
    final elevation = <ElevationSample>[];
    var offset = 0.0;
    for (final leg in legs) {
      final shape = decodePolyline(leg['shape'] as String);
      points.addAll(points.isEmpty ? shape : shape.skip(1));
      final legM = ((leg['summary'] as Map)['length'] as num).toDouble() * 1000;
      final interval =
          (leg['elevation_interval'] as num?)?.toDouble() ??
          (trip['elevation_interval'] as num?)?.toDouble() ??
          elevationInterval;
      final heights = (leg['elevation'] as List?) ?? const [];
      for (var i = 0; i < heights.length; i++) {
        final h = heights[i];
        if (h is! num) continue;
        final d = (i * interval).clamp(0, legM).toDouble();
        elevation.add(ElevationSample(offset + d, h.toDouble()));
      }
      offset += legM;
    }
    final summary = trip['summary'] as Map<String, dynamic>;
    final climb = elevation.isEmpty
        ? null
        : climbOf([for (final e in elevation) e.elevationM]);
    return RoutingResult(
      points: points,
      distanceM: (summary['length'] as num).toDouble() * 1000,
      durationS: (summary['time'] as num?)?.toDouble(),
      ascentM: climb?.ascent,
      descentM: climb?.descent,
      elevation: elevation,
      provider: provider,
    );
  }
}
