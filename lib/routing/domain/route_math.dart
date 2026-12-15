import 'dart:math' as math;

import '../../gps/domain/geo.dart';
import 'route_models.dart';

/// Decodes an encoded polyline (Google algorithm). Valhalla uses precision 6.
List<GeoPoint> decodePolyline(String encoded, {int precision = 6}) {
  final factor = math.pow(10, precision).toDouble();
  final out = <GeoPoint>[];
  var index = 0, lat = 0, lon = 0;
  int next() {
    var result = 0, shift = 0, b = 0;
    do {
      if (index >= encoded.length) {
        throw const FormatException('Truncated polyline');
      }
      b = encoded.codeUnitAt(index++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20);
    return (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
  }

  while (index < encoded.length) {
    lat += next();
    lon += next();
    out.add(GeoPoint(lat / factor, lon / factor));
  }
  return out;
}

/// Inverse of [decodePolyline]; used by tests and for compact storage.
String encodePolyline(List<GeoPoint> points, {int precision = 6}) {
  final factor = math.pow(10, precision).toDouble();
  final b = StringBuffer();
  var pLat = 0, pLon = 0;
  void write(int v) {
    var x = v < 0 ? ~(v << 1) : (v << 1);
    while (x >= 0x20) {
      b.writeCharCode((0x20 | (x & 0x1f)) + 63);
      x >>= 5;
    }
    b.writeCharCode(x + 63);
  }

  for (final p in points) {
    final lat = (p.lat * factor).round();
    final lon = (p.lon * factor).round();
    write(lat - pLat);
    write(lon - pLon);
    pLat = lat;
    pLon = lon;
  }
  return b.toString();
}

/// Length of a line in metres.
double lineLengthM(List<GeoPoint> points) {
  var d = 0.0;
  for (var i = 1; i < points.length; i++) {
    d += haversineM(
      points[i - 1].lat,
      points[i - 1].lon,
      points[i].lat,
      points[i].lon,
    );
  }
  return d;
}

/// Elevation along a line from the points' own elevations.
List<ElevationSample> elevationAlong(List<GeoPoint> points) {
  final out = <ElevationSample>[];
  var d = 0.0;
  for (var i = 0; i < points.length; i++) {
    if (i > 0) {
      d += haversineM(
        points[i - 1].lat,
        points[i - 1].lon,
        points[i].lat,
        points[i].lon,
      );
    }
    final e = points[i].ele;
    if (e != null) out.add(ElevationSample(d, e));
  }
  return out;
}

/// Total climb and descent with a [threshold] hysteresis, so model noise of
/// a metre or two isn't counted as climbing.
({double ascent, double descent}) climbOf(
  List<double> elevations, {
  double threshold = 3,
}) {
  if (elevations.isEmpty) return (ascent: 0, descent: 0);
  var ascent = 0.0, descent = 0.0;
  var ref = elevations.first;
  for (final e in elevations.skip(1)) {
    final diff = e - ref;
    if (diff >= threshold) {
      ascent += diff;
      ref = e;
    } else if (diff <= -threshold) {
      descent -= diff;
      ref = e;
    }
  }
  return (ascent: ascent, descent: descent);
}

enum RouteDifficulty {
  easy('Easy'),
  moderate('Moderate'),
  hard('Hard'),
  expert('Expert');

  const RouteDifficulty(this.label);
  final String label;

  /// `public.routes.difficulty`.
  String get dbName => name;

  static RouteDifficulty? fromDb(String? v) =>
      values.where((d) => d.name == v).firstOrNull;
}

/// A rough guide from distance and climbing, not a promise: every 50 m of
/// climbing counts like an extra kilometre, and steep routes rate higher
/// whatever their length.
///
/// | rating   | flat-equivalent km | or climbing per km |
/// |----------|--------------------|--------------------|
/// | expert   | ≥ 150              | ≥ 25 m/km          |
/// | hard     | ≥ 80               | ≥ 15 m/km          |
/// | moderate | ≥ 30               | ≥ 8 m/km           |
/// | easy     | below              | below              |
///
/// Climbing per km only counts from 5 km, so a short ramp doesn't rate a
/// whole route "expert".
RouteDifficulty difficultyOf(double distanceM, double ascentM) {
  final km = distanceM / 1000;
  final equivalent = km + ascentM / 50;
  final perKm = km >= 5 ? ascentM / km : 0.0;
  if (equivalent >= 150 || perKm >= 25) return RouteDifficulty.expert;
  if (equivalent >= 80 || perKm >= 15) return RouteDifficulty.hard;
  if (equivalent >= 30 || perKm >= 8) return RouteDifficulty.moderate;
  return RouteDifficulty.easy;
}

/// Joins routed legs into one route. Shared endpoints are not duplicated.
RoutingResult joinLegs(List<RoutingResult> legs) {
  if (legs.length == 1) return legs.single;
  final points = <GeoPoint>[];
  final elevation = <ElevationSample>[];
  var distance = 0.0;
  double? ascent = 0, descent = 0, duration = 0;
  for (final l in legs) {
    final skip = points.isNotEmpty && l.points.isNotEmpty ? 1 : 0;
    points.addAll(l.points.skip(skip));
    for (final e in l.elevation) {
      elevation.add(ElevationSample(distance + e.distanceM, e.elevationM));
    }
    distance += l.distanceM;
    ascent = (ascent == null || l.ascentM == null) ? null : ascent + l.ascentM!;
    descent = (descent == null || l.descentM == null)
        ? null
        : descent + l.descentM!;
    duration = (duration == null || l.durationS == null)
        ? null
        : duration + l.durationS!;
  }
  final providers = {for (final l in legs) l.provider};
  return RoutingResult(
    points: points,
    distanceM: distance,
    ascentM: ascent,
    descentM: descent,
    durationS: duration,
    elevation: elevation,
    provider: providers.join(' + '),
  );
}

/// A straight segment between two points, labelled as such. Used only when
/// the user chooses straight lines (no engine, or offline).
RoutingResult straightSegment(GeoPoint a, GeoPoint b) => RoutingResult(
  points: [GeoPoint(a.lat, a.lon), GeoPoint(b.lat, b.lon)],
  distanceM: haversineM(a.lat, a.lon, b.lat, b.lon),
  provider: straightLineProvider,
);

const straightLineProvider = 'straight line';
