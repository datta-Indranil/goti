import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/units/units.dart';

void main() {
  final metric = UnitFormatter(DistanceUnit.metric);
  final imperial = UnitFormatter(DistanceUnit.imperial);

  group('distance', () {
    test('kilometres with two decimals below 100', () {
      expect(metric.distance(58830), const Measure('58.83', 'km'));
      expect(metric.distance(0), const Measure('0.00', 'km'));
    });

    test('one decimal at 100 and above, with grouping', () {
      expect(metric.distance(142680), const Measure('142.7', 'km'));
      expect(metric.distance(1234567), const Measure('1,234.6', 'km'));
    });

    test('miles', () {
      expect(imperial.distance(1609.344), const Measure('1.00', 'mi'));
      expect(imperial.distance(94680), const Measure('58.83', 'mi'));
    });

    test('invalid input shows zero rather than NaN', () {
      expect(metric.distance(double.nan).value, '0.00');
      expect(metric.distance(-5).value, '0.00');
    });
  });

  test('speed', () {
    expect(metric.speed(10), const Measure('36.0', 'km/h'));
    expect(imperial.speed(10), const Measure('22.4', 'mph'));
  });

  test('elevation', () {
    expect(metric.elevation(920.4), const Measure('920', 'm'));
    expect(imperial.elevation(619.7), const Measure('2,033', 'ft'));
  });

  test('compact duration', () {
    expect(UnitFormatter.compactDuration(Duration.zero), '0m');
    expect(UnitFormatter.compactDuration(const Duration(minutes: 45)), '45m');
    expect(
      UnitFormatter.compactDuration(const Duration(hours: 7, minutes: 39)),
      '7h 39m',
    );
  });

  test('clock duration', () {
    expect(UnitFormatter.clockDuration(const Duration(seconds: 247)), '4:07');
    expect(
      UnitFormatter.clockDuration(
        const Duration(hours: 1, minutes: 3, seconds: 15),
      ),
      '1:03:15',
    );
  });

  test('default unit by country', () {
    expect(defaultUnitForCountry('US'), DistanceUnit.imperial);
    expect(defaultUnitForCountry('BD'), DistanceUnit.metric);
    expect(defaultUnitForCountry(null), DistanceUnit.metric);
  });

  test('unit names round-trip', () {
    for (final u in DistanceUnit.values) {
      expect(DistanceUnit.fromName(u.name), u);
    }
    expect(DistanceUnit.fromName('nonsense'), DistanceUnit.metric);
  });
}
