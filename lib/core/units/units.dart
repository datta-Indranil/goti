import 'package:intl/intl.dart';

/// Distance unit preference. Stored as [name] locally and on the server
/// (`public.distance_unit`).
enum DistanceUnit {
  metric,
  imperial;

  static DistanceUnit fromName(String? value) =>
      value == 'imperial' ? DistanceUnit.imperial : DistanceUnit.metric;

  String get distanceLabel => this == metric ? 'km' : 'mi';
}

/// Countries whose road distances are usually given in miles.
const _imperialCountries = {'US', 'LR', 'MM', 'GB'};

DistanceUnit defaultUnitForCountry(String? countryCode) =>
    _imperialCountries.contains(countryCode?.toUpperCase())
    ? DistanceUnit.imperial
    : DistanceUnit.metric;

/// A formatted number and its unit, kept apart so the UI can style them
/// differently (large value, small unit).
class Measure {
  const Measure(this.value, this.unit);

  final String value;
  final String unit;

  @override
  String toString() => unit.isEmpty ? value : '$value $unit';

  @override
  bool operator ==(Object other) =>
      other is Measure && other.value == value && other.unit == unit;

  @override
  int get hashCode => Object.hash(value, unit);
}

/// Converts SI values (metres, seconds, m/s) into display strings.
class UnitFormatter {
  UnitFormatter(this.unit, {String locale = 'en'})
    : _twoDecimals = NumberFormat('#,##0.00', locale),
      _oneDecimal = NumberFormat('#,##0.0', locale),
      _whole = NumberFormat('#,##0', locale);

  static const metersPerKilometer = 1000.0;
  static const metersPerMile = 1609.344;
  static const metersPerFoot = 0.3048;

  final DistanceUnit unit;
  final NumberFormat _twoDecimals;
  final NumberFormat _oneDecimal;
  final NumberFormat _whole;

  bool get _metric => unit == DistanceUnit.metric;

  /// 2 decimals below 100 km/mi, 1 decimal above (e.g. "58.83 km", "142.7 mi").
  Measure distance(double meters) {
    final value =
        _sanitize(meters) / (_metric ? metersPerKilometer : metersPerMile);
    final text = value < 100
        ? _twoDecimals.format(value)
        : _oneDecimal.format(value);
    return Measure(text, _metric ? 'km' : 'mi');
  }

  /// Speed with one decimal ("24.6 km/h", "15.3 mph").
  Measure speed(double metersPerSecond) {
    final perHour = _sanitize(metersPerSecond) * 3600;
    final value = perHour / (_metric ? metersPerKilometer : metersPerMile);
    return Measure(_oneDecimal.format(value), _metric ? 'km/h' : 'mph');
  }

  /// Whole metres or feet with grouping ("920 m", "2,033 ft").
  Measure elevation(double meters) {
    final value = _sanitize(meters) / (_metric ? 1 : metersPerFoot);
    return Measure(_whole.format(value.round()), _metric ? 'm' : 'ft');
  }

  /// Compact duration for summaries: "45m", "7h 39m", "0m".
  static String compactDuration(Duration d) {
    final totalMinutes = d.isNegative ? 0 : d.inMinutes;
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    return hours == 0 ? '${minutes}m' : '${hours}h ${minutes}m';
  }

  /// Clock duration for live recording: "4:07", "1:03:15".
  static String clockDuration(Duration d) {
    final total = d.isNegative ? 0 : d.inSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${two(minutes)}:${two(seconds)}'
        : '$minutes:${two(seconds)}';
  }

  /// Metres → the user's distance unit (km or mi), as a plain number.
  double distanceToUser(double meters) =>
      meters / (_metric ? metersPerKilometer : metersPerMile);

  /// The user's distance unit → metres.
  double distanceFromUser(double value) =>
      value * (_metric ? metersPerKilometer : metersPerMile);

  /// Metres → m or ft.
  double elevationToUser(double meters) =>
      _metric ? meters : meters / metersPerFoot;

  double elevationFromUser(double value) =>
      _metric ? value : value * metersPerFoot;

  String get elevationLabel => _metric ? 'm' : 'ft';

  /// Short number for chart axes: "1.2k", "850", "12.5".
  String compactNumber(double v) {
    if (v >= 10000) return '${(v / 1000).toStringAsFixed(0)}k';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}k';
    if (v >= 100 || v == v.roundToDouble()) return v.toStringAsFixed(0);
    return v.toStringAsFixed(1);
  }

  static double _sanitize(double v) => v.isFinite && v > 0 ? v : 0;
}
