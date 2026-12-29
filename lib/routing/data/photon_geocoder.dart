import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:http/http.dart' as http;

import '../../core/app_info.dart';
import '../domain/places.dart';
import '../domain/route_models.dart';

/// Place search with Photon (https://github.com/komoot/photon), an
/// OpenStreetMap geocoder built for search-as-you-type. The public instance
/// at photon.komoot.io is free for fair use; operators can self-host.
///
/// What is sent: the text typed and, to rank nearby places first, the centre
/// of the map being looked at. Never the user's own position.
class PhotonGeocoder implements Geocoder {
  PhotonGeocoder(this._client, this.baseUrl);

  final http.Client _client;
  final String baseUrl;

  /// The request URL (public for tests).
  Uri searchUri(String query, {GeoPoint? near, int limit = 8}) {
    final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base/api').replace(
      queryParameters: {
        'q': query,
        'limit': '$limit',
        // English names where OpenStreetMap has them, local names otherwise.
        'lang': 'en',
        if (near != null) ...{
          'lat': near.lat.toStringAsFixed(4),
          'lon': near.lon.toStringAsFixed(4),
        },
      },
    );
  }

  @override
  Future<List<Place>> search(
    String query, {
    GeoPoint? near,
    int limit = 8,
  }) async {
    final http.Response res;
    try {
      res = await _client
          .get(
            searchUri(query, near: near, limit: limit),
            headers: {
              'User-Agent': AppInfo.userAgent,
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 12));
    } on SocketException {
      throw const GeocodingException("Place search can't be reached.");
    } on TimeoutException {
      throw const GeocodingException('Place search took too long.');
    } on http.ClientException {
      throw const GeocodingException("Place search can't be reached.");
    }
    if (res.statusCode == 429) {
      throw const GeocodingException(
        'Too many searches in a short time. Try again in a minute.',
      );
    }
    if (res.statusCode != 200) {
      throw GeocodingException('Place search failed (${res.statusCode}).');
    }
    try {
      return parse(jsonDecode(utf8.decode(res.bodyBytes)));
    } on FormatException {
      throw const GeocodingException('Place search sent an unreadable answer.');
    }
  }

  /// Reads Photon's GeoJSON answer (public for tests).
  static List<Place> parse(Object? json) {
    if (json is! Map || json['features'] is! List) {
      throw const FormatException('not a FeatureCollection');
    }
    final places = <Place>[];
    final seen = <String>{};
    for (final f in json['features'] as List) {
      if (f is! Map) continue;
      final coords = (f['geometry'] as Map?)?['coordinates'];
      if (coords is! List || coords.length < 2) continue;
      final lon = (coords[0] as num?)?.toDouble();
      final lat = (coords[1] as num?)?.toDouble();
      if (lat == null || lon == null) continue;
      final props = (f['properties'] as Map?) ?? const {};
      String? str(String k) {
        final v = props[k];
        return v is String && v.trim().isNotEmpty ? v.trim() : null;
      }

      final street = str('street');
      final number = str('housenumber');
      final name =
          str('name') ??
          (street == null ? null : [street, ?number].join(' ')) ??
          str('city');
      if (name == null) continue;

      final detail = <String>[];
      for (final k in [
        if (str('name') != null && street != null) 'street',
        'district',
        'locality',
        'city',
        'county',
        'state',
        'country',
      ]) {
        final v = k == 'street' ? [street, ?number].join(' ') : str(k);
        if (v != null && v != name && !detail.contains(v)) detail.add(v);
      }

      final key = props['osm_key'];
      final kind = switch (key) {
        'highway' => PlaceKind.street,
        'place' || 'boundary' => PlaceKind.area,
        _ => PlaceKind.poi,
      };
      // The same place often comes back as node and way: show it once.
      final dedupe = '$name|${detail.take(2).join(',')}';
      if (!seen.add(dedupe)) continue;
      places.add(
        Place(
          name: name,
          detail: detail.join(', '),
          point: GeoPoint(lat, lon),
          kind: kind,
        ),
      );
    }
    return places;
  }
}
