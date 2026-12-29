import 'route_models.dart';

/// What kind of place a search result is, for its icon.
enum PlaceKind { coordinates, myLocation, street, area, poi }

/// A search result: something you can put on a route.
class Place {
  const Place({
    required this.name,
    required this.point,
    this.detail = '',
    this.kind = PlaceKind.poi,
  });

  /// "Dhanmondi Lake", "Road 27".
  final String name;

  /// Where it is: "Dhanmondi, Dhaka, Bangladesh".
  final String detail;
  final GeoPoint point;
  final PlaceKind kind;

  @override
  bool operator ==(Object other) =>
      other is Place &&
      other.name == name &&
      other.detail == detail &&
      other.point == point &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(name, detail, point, kind);

  @override
  String toString() => 'Place($name, $detail, ${point.lat},${point.lon})';
}

class GeocodingException implements Exception {
  const GeocodingException(this.message);
  final String message;

  @override
  String toString() => 'GeocodingException($message)';
}

/// Finds places by name (and, where supported, address).
abstract interface class Geocoder {
  /// Results for [query], nearest to [near] first when given.
  Future<List<Place>> search(String query, {GeoPoint? near, int limit = 8});
}

final _number = r'([+-]?\d{1,3}(?:[.,]\d+)?)';
final _dms =
    r'''(\d{1,3})\s*[°º˚]\s*(?:(\d{1,2}(?:[.,]\d+)?)\s*['′’])?\s*(?:(\d{1,2}(?:[.,]\d+)?)\s*(?:"|″|”|''))?''';

final _decimal = RegExp(
  '^\\s*$_number\\s*°?\\s*([NSns])?\\s*[,;\\s]\\s*$_number\\s*°?\\s*([EWew])?\\s*\$',
);
final _decimalPrefixed = RegExp(
  '^\\s*([NSns])\\s*$_number\\s*°?\\s*[,;\\s]?\\s*([EWew])\\s*$_number\\s*°?\\s*\$',
);
final _dmsPair = RegExp(
  '^\\s*$_dms\\s*([NSns])\\s*[,;\\s]?\\s*$_dms\\s*([EWew])\\s*\$',
);

double _num(String s) => double.parse(s.replaceAll(',', '.'));

GeoPoint? _checked(double lat, double lon) {
  if (lat.isNaN || lon.isNaN) return null;
  if (lat.abs() > 90 || lon.abs() > 180) return null;
  return GeoPoint(lat, lon);
}

double _signed(double v, String? hemisphere) =>
    switch (hemisphere?.toUpperCase()) {
      'S' || 'W' => -v.abs(),
      _ => v,
    };

/// Reads coordinates typed or pasted into the search box, latitude first:
/// "23.7465, 90.3760" (as Google Maps copies them), "23.7465 90.3760",
/// "23.7465° N, 90.3760° E", "N 23.7465 E 90.3760" and
/// 23°44'47.4"N 90°22'33.6"E. Returns null for anything else.
GeoPoint? parseCoordinates(String input) {
  final s = input.trim();
  if (s.isEmpty) return null;

  final d = _decimal.firstMatch(s);
  if (d != null) {
    final lat = _signed(_num(d.group(1)!), d.group(2));
    final lon = _signed(_num(d.group(3)!), d.group(4));
    return _checked(lat, lon);
  }

  final p = _decimalPrefixed.firstMatch(s);
  if (p != null) {
    return _checked(
      _signed(_num(p.group(2)!), p.group(1)),
      _signed(_num(p.group(4)!), p.group(3)),
    );
  }

  final m = _dmsPair.firstMatch(s);
  if (m != null) {
    double part(int i) => m.group(i) == null ? 0 : _num(m.group(i)!);
    final latMin = part(2),
        latSec = part(3),
        lonMin = part(6),
        lonSec = part(7);
    if (latMin >= 60 || latSec >= 60 || lonMin >= 60 || lonSec >= 60) {
      return null;
    }
    final lat = part(1) + latMin / 60 + latSec / 3600;
    final lon = part(5) + lonMin / 60 + lonSec / 3600;
    return _checked(_signed(lat, m.group(4)), _signed(lon, m.group(8)));
  }
  return null;
}

/// "23.74650, 90.37600": five decimals is about a metre.
String formatCoordinates(GeoPoint p) =>
    '${p.lat.toStringAsFixed(5)}, ${p.lon.toStringAsFixed(5)}';
