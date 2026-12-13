import 'dart:math' as math;

/// Mean Earth radius (IUGG), metres.
const earthRadiusM = 6371008.8;
const degToRad = math.pi / 180;

/// Great-circle distance in metres (haversine). Mirrors
/// `tool/gps_reference/reference.py: haversine_m` operation for operation.
double haversineM(double lat1, double lon1, double lat2, double lon2) {
  final p1 = lat1 * degToRad;
  final p2 = lat2 * degToRad;
  final dp = p2 - p1;
  final dl = (lon2 - lon1) * degToRad;
  final s1 = math.sin(dp / 2);
  final s2 = math.sin(dl / 2);
  final a = s1 * s1 + math.cos(p1) * math.cos(p2) * s2 * s2;
  return 2 * earthRadiusM * math.asin(math.min(1.0, math.sqrt(a)));
}
