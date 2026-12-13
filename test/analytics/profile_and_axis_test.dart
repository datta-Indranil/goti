import 'package:flutter_test/flutter_test.dart';
import 'package:goti/analytics/domain/profile_series.dart';
import 'package:goti/core/design/chart_axis.dart';

void main() {
  group('niceRange', () {
    test('rounds outward to 1/2/2.5/5 steps', () {
      expect(niceRange(0, 2.9), (min: 0.0, max: 3.0, step: 1.0));
      expect(niceRange(0, 13.04), (min: 0.0, max: 15.0, step: 5.0));
      expect(niceRange(17.7, 140, ticks: 3), (
        min: 0.0,
        max: 150.0,
        step: 50.0,
      ));
      expect(niceRange(0, 0.37).step, 0.1);
      expect(niceRange(5, 5).max, greaterThan(5));
    });

    test('niceStep handles degenerate spans', () {
      expect(niceStep(0), 1);
      expect(niceStep(double.nan), 1);
      expect(niceStep(1000, ticks: 5), 200);
    });
  });

  group('buildProfile', () {
    List<ProfileSample> ride(int n, {double? Function(int)? alt}) => [
      for (var i = 0; i < n; i++)
        ProfileSample(
          timestampMs: i * 1000,
          distanceM: i * 5.0,
          altitudeM: alt == null ? 10 : alt(i),
          speedMps: 5,
        ),
    ];

    test('thins to at most maxPoints + 1, keeping both ends', () {
      final p = buildProfile(ride(3600), maxPoints: 300);
      expect(p.length, inInclusiveRange(299, 301));
      expect(p.first.distanceM, 0);
      expect(p.last.distanceM, 3599 * 5.0);
    });

    test('median removes single altitude spikes', () {
      final p = buildProfile(
        ride(100, alt: (i) => i == 50 ? 400 : 20),
        maxPoints: 1000,
      );
      expect(p.every((x) => x.elevationM == 20), isTrue);
      expect(p.every((x) => x.speedMps == 5), isTrue);
    });

    test('missing altitude stays missing', () {
      final p = buildProfile(ride(40, alt: (_) => null));
      expect(p.every((x) => x.elevationM == null), isTrue);
    });

    test('too few samples', () {
      expect(buildProfile(ride(1)), isEmpty);
    });
  });
}
