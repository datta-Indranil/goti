import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/gps/domain/geo.dart';

void main() {
  test('one degree of latitude is R·π/180 metres', () {
    expect(haversineM(0, 0, 1, 0), closeTo(earthRadiusM * math.pi / 180, 1e-6));
    expect(haversineM(23, 90, 24, 90), closeTo(111195.08, 0.01));
  });

  test('longitude degrees shrink with latitude', () {
    final atEquator = haversineM(0, 0, 0, 1);
    final atDhaka = haversineM(23.8, 90, 23.8, 91);
    expect(atDhaka / atEquator, closeTo(math.cos(23.8 * math.pi / 180), 1e-4));
  });

  test('symmetric, zero for identical points, stable near antipodes', () {
    expect(
      haversineM(23.78, 90.41, 22.33, 91.83),
      closeTo(haversineM(22.33, 91.83, 23.78, 90.41), 1e-9),
    );
    expect(haversineM(23.78, 90.41, 23.78, 90.41), 0);
    expect(haversineM(0, 0, 0, 180), closeTo(math.pi * earthRadiusM, 1e-6));
  });

  test('Dhaka to Chattogram is about 212 km in a straight line', () {
    // Shahbag (23.7380, 90.3957) to GEC Circle (22.3593, 91.8213).
    expect(
      haversineM(23.7380, 90.3957, 22.3593, 91.8213) / 1000,
      closeTo(211.6, 0.5),
    );
  });
}
