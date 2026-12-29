import 'dart:convert';

/// Which routing engine plans routes (docs/MAPS_ROUTING_AND_COSTS.md §2).
enum RoutingProviderKind {
  /// GOTI's `route` Edge Function, which calls openrouteservice with a key
  /// that stays on the server. Needs a signed-in user.
  goti,

  /// A Valhalla server at [AppConfig.routingBaseUrl] (self-hosted, no key).
  valhalla,

  /// No routing engine: only straight, clearly labelled segments.
  none;

  static RoutingProviderKind parse(String v) =>
      switch (v.trim().toLowerCase()) {
        'goti' || 'openrouteservice' || '' => goti,
        'valhalla' => valhalla,
        _ => none,
      };
}

/// Build-time configuration, supplied with
/// `flutter run --dart-define-from-file=env/dev.json`.
///
/// Only the Supabase *publishable* (anon) key may ever be compiled into the app.
class AppConfig {
  const AppConfig({
    required this.supabaseUrl,
    required this.supabasePublishableKey,
    required this.tileStyleUrl,
    this.routingProvider = RoutingProviderKind.goti,
    this.routingBaseUrl = '',
    this.offlineMapDownloads = false,
    this.privacyContact = '',
    this.geocoderBaseUrl = '',
  });

  /// The public Photon instance run by komoot: free, no key, fair use only
  /// ("extensive usage will be throttled"). Self-host Photon for more.
  static const publicPhotonUrl = 'https://photon.komoot.io';

  factory AppConfig.fromEnvironment() => AppConfig(
    supabaseUrl: const String.fromEnvironment('SUPABASE_URL'),
    supabasePublishableKey: const String.fromEnvironment(
      'SUPABASE_PUBLISHABLE_KEY',
    ),
    tileStyleUrl: const String.fromEnvironment(
      'TILE_STYLE_URL',
      defaultValue: 'https://tiles.openfreemap.org/styles/liberty',
    ),
    routingProvider: RoutingProviderKind.parse(
      const String.fromEnvironment('ROUTING_PROVIDER', defaultValue: 'goti'),
    ),
    routingBaseUrl: const String.fromEnvironment('ROUTING_BASE_URL'),
    offlineMapDownloads: const bool.fromEnvironment('OFFLINE_MAP_DOWNLOADS'),
    privacyContact: const String.fromEnvironment('PRIVACY_CONTACT'),
    geocoderBaseUrl: const String.fromEnvironment(
      'GEOCODER_BASE_URL',
      defaultValue: publicPhotonUrl,
    ),
  );

  final String supabaseUrl;
  final String supabasePublishableKey;
  final String tileStyleUrl;
  final RoutingProviderKind routingProvider;

  /// Base URL of a Valhalla server (only for [RoutingProviderKind.valhalla]).
  final String routingBaseUrl;

  /// Whether the tile provider allows bulk downloads of map areas for
  /// offline use. Off by default: the public OpenFreeMap instance limits
  /// offline downloads in ways the map SDK can't guarantee (see
  /// MAPS_ROUTING_AND_COSTS.md §1a). Turn on for self-hosted tiles.
  final bool offlineMapDownloads;

  /// Who runs this GOTI service and how to reach them about privacy (an email
  /// address or web page). Shown in the privacy policy; required for store
  /// builds by the release workflow.
  final String privacyContact;

  /// Base URL of a Photon geocoder for place search (by name or address).
  /// Empty turns place search off; coordinates can still be typed.
  final String geocoderBaseUrl;

  bool get hasPlaceSearch => geocoderBaseUrl.trim().isNotEmpty;

  /// True when both Supabase values are present. Without them GOTI runs in
  /// guest (local-only) mode.
  bool get hasBackend =>
      supabaseUrl.trim().isNotEmpty && supabasePublishableKey.trim().isNotEmpty;

  /// Returns human-readable problems. An empty list means the configuration is
  /// safe to use. A configuration without a backend is valid (guest mode).
  List<String> validate({required bool isReleaseBuild}) {
    final problems = <String>[];
    final url = supabaseUrl.trim();
    final key = supabasePublishableKey.trim();

    if (routingProvider == RoutingProviderKind.valhalla) {
      final r = Uri.tryParse(routingBaseUrl.trim());
      if (r == null || !r.hasScheme || r.host.isEmpty) {
        problems.add('ROUTING_BASE_URL must be set for the Valhalla provider.');
      } else if (r.scheme != 'https' &&
          (isReleaseBuild || !_localHosts.contains(r.host))) {
        problems.add('ROUTING_BASE_URL must use https.');
      }
    }

    final g = geocoderBaseUrl.trim();
    if (g.isNotEmpty) {
      final u = Uri.tryParse(g);
      if (u == null || !u.hasScheme || u.host.isEmpty) {
        problems.add('GEOCODER_BASE_URL is not a valid URL.');
      } else if (u.scheme != 'https' &&
          (isReleaseBuild || !_localHosts.contains(u.host))) {
        problems.add('GEOCODER_BASE_URL must use https.');
      }
    }

    if (url.isEmpty && key.isEmpty) return problems;
    if (url.isEmpty || key.isEmpty) {
      problems.add(
        'SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY must be set together.',
      );
      return problems;
    }

    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      problems.add('SUPABASE_URL is not a valid URL.');
    } else if (uri.scheme != 'https') {
      final isLocalDev = _localHosts.contains(uri.host) && uri.scheme == 'http';
      if (!isLocalDev || isReleaseBuild) {
        problems.add('SUPABASE_URL must use https.');
      }
    }

    if (isSecretKey(key)) {
      problems.add(
        'SUPABASE_PUBLISHABLE_KEY is a secret/service-role key. Only the '
        'publishable (anon) key may be shipped in the app.',
      );
    }
    return problems;
  }

  static const _localHosts = {'localhost', '127.0.0.1', '10.0.2.2'};

  /// Detects keys that bypass Row Level Security: new-style `sb_secret_…`
  /// keys and legacy JWTs whose `role` claim is `service_role`.
  static bool isSecretKey(String key) {
    if (key.startsWith('sb_secret_')) return true;
    final parts = key.split('.');
    if (parts.length != 3) return false;
    try {
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final claims = jsonDecode(payload);
      return claims is Map<String, dynamic> && claims['role'] == 'service_role';
    } on FormatException {
      return false;
    }
  }
}
