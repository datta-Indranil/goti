import 'dart:math' as math;

import 'geo.dart';

/// Constant-velocity Kalman filter on a local north/east plane (metres).
///
/// Both axes see the same dt and measurement variance, so one symmetric 2×2
/// covariance (p00, p01, p11) serves both state vectors. Mirrors `Kalman2D` in
/// tool/gps_reference/reference.py operation for operation.
class Kalman2D {
  Kalman2D(this.lat0, this.lon0, double sigma, double velocitySigma)
    : cos0 = math.cos(lat0 * degToRad),
      p00 = sigma * sigma,
      p11 = velocitySigma * velocitySigma;

  final double lat0;
  final double lon0;
  final double cos0;
  double n = 0;
  double e = 0;
  double vn = 0;
  double ve = 0;
  double p00;
  double p01 = 0;
  double p11;

  ({double lat, double lon}) position() => (
    lat: lat0 + n / (earthRadiusM * degToRad),
    lon: lon0 + e / (earthRadiusM * degToRad * cos0),
  );

  double speed() => math.sqrt(vn * vn + ve * ve);

  void update(double dtS, double lat, double lon, double sigma, double q) {
    // Predict.
    final dt2 = dtS * dtS;
    n += vn * dtS;
    e += ve * dtS;
    final pp00 = p00 + 2 * dtS * p01 + dt2 * p11 + q * dt2 * dt2 / 4;
    final pp01 = p01 + dtS * p11 + q * dt2 * dtS / 2;
    final pp11 = p11 + q * dt2;
    // Update with the position measurement (H = [1, 0]).
    final r = sigma * sigma;
    final s = pp00 + r;
    final k0 = pp00 / s;
    final k1 = pp01 / s;
    final zn = (lat - lat0) * degToRad * earthRadiusM;
    final ze = (lon - lon0) * degToRad * earthRadiusM * cos0;
    final yn = zn - n;
    final ye = ze - e;
    n += k0 * yn;
    e += k0 * ye;
    vn += k1 * yn;
    ve += k1 * ye;
    p00 = (1 - k0) * pp00;
    p01 = (1 - k0) * pp01;
    p11 = pp11 - k1 * pp01;
  }
}
