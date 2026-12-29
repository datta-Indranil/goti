import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/providers.dart';
import '../data/photon_geocoder.dart';
import '../domain/places.dart';
import '../domain/route_models.dart';

/// The configured place search, or null when this build has none.
final geocoderProvider = Provider<Geocoder?>((ref) {
  final config = ref.watch(appConfigProvider);
  if (!config.hasPlaceSearch) return null;
  final client = http.Client();
  ref.onDispose(client.close);
  return PhotonGeocoder(client, config.geocoderBaseUrl);
});

class PlaceSearchState {
  const PlaceSearchState({
    this.query = '',
    this.results = const [],
    this.loading = false,
    this.error,
  });

  final String query;
  final List<Place> results;
  final bool loading;
  final String? error;

  /// A finished search that found nothing.
  bool get nothingFound =>
      !loading &&
      error == null &&
      results.isEmpty &&
      query.trim().length >= PlaceSearch.minChars;
}

/// Search-as-you-type for the route planner. Waits for a pause in typing,
/// needs a few letters, remembers answers, and drops answers to old queries.
/// Coordinates are recognised on the device without any request.
class PlaceSearch extends Notifier<PlaceSearchState> {
  static const debounce = Duration(milliseconds: 450);
  static const minChars = 3;

  Timer? _timer;
  var _generation = 0;
  final _cache = <String, List<Place>>{};

  @override
  PlaceSearchState build() {
    ref.onDispose(() => _timer?.cancel());
    return const PlaceSearchState();
  }

  void setQuery(String query, {GeoPoint? near}) {
    _timer?.cancel();
    final generation = ++_generation;
    final q = query.trim();

    final coords = parseCoordinates(q);
    if (coords != null) {
      state = PlaceSearchState(
        query: query,
        results: [
          Place(
            name: formatCoordinates(coords),
            detail: 'Coordinates',
            point: coords,
            kind: PlaceKind.coordinates,
          ),
        ],
      );
      return;
    }
    if (q.length < minChars) {
      state = PlaceSearchState(query: query);
      return;
    }
    final geocoder = ref.read(geocoderProvider);
    if (geocoder == null) {
      state = PlaceSearchState(
        query: query,
        error:
            'Place search is off in this build. Coordinates work, '
            'like 23.7465, 90.3760.',
      );
      return;
    }
    // Nearby results depend on where the map is; ~10 km is close enough.
    final area = near == null
        ? '-'
        : '${near.lat.toStringAsFixed(1)},${near.lon.toStringAsFixed(1)}';
    final key = '${q.toLowerCase()}|$area';
    final hit = _cache[key];
    if (hit != null) {
      state = PlaceSearchState(query: query, results: hit);
      return;
    }
    state = PlaceSearchState(
      query: query,
      results: state.results,
      loading: true,
    );
    _timer = Timer(debounce, () async {
      try {
        final results = await geocoder.search(q, near: near);
        _cache[key] = results;
        if (!ref.mounted || generation != _generation) return;
        state = PlaceSearchState(query: query, results: results);
      } on GeocodingException catch (e) {
        if (!ref.mounted || generation != _generation) return;
        state = PlaceSearchState(query: query, error: e.message);
      }
    });
  }

  void clear() {
    _timer?.cancel();
    _generation++;
    state = const PlaceSearchState();
  }
}

final placeSearchProvider =
    NotifierProvider.autoDispose<PlaceSearch, PlaceSearchState>(
      PlaceSearch.new,
    );
