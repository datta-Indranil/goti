import 'dart:convert';

/// Build-time configuration, supplied with
/// `flutter run --dart-define-from-file=env/dev.json`.
///
/// Only the Supabase *publishable* (anon) key may ever be compiled into the app.
class AppConfig {
  const AppConfig({
    required this.supabaseUrl,
    required this.supabasePublishableKey,
    required this.tileStyleUrl,
  });

  factory AppConfig.fromEnvironment() => const AppConfig(
    supabaseUrl: String.fromEnvironment('SUPABASE_URL'),
    supabasePublishableKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
    tileStyleUrl: String.fromEnvironment(
      'TILE_STYLE_URL',
      defaultValue: 'https://tiles.openfreemap.org/styles/liberty',
    ),
  );

  final String supabaseUrl;
  final String supabasePublishableKey;
  final String tileStyleUrl;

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
