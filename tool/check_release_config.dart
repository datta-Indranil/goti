// Checks a build configuration file before a release build, with the same
// rules the app applies at start-up (AppConfig.validate, release mode).
//
//   dart run tool/check_release_config.dart env/release.json [--store]
//
// --store also requires what a store submission needs: a backend and a
// privacy contact. Exit code 0 when fine, 1 with the problems listed.
import 'dart:convert';
import 'dart:io';

import 'package:goti/core/config/app_config.dart';

List<String> checkReleaseConfig(
  Map<String, Object?> json, {
  required bool store,
}) {
  String str(String k) => (json[k] ?? '').toString();
  final config = AppConfig(
    supabaseUrl: str('SUPABASE_URL'),
    supabasePublishableKey: str('SUPABASE_PUBLISHABLE_KEY'),
    tileStyleUrl: str('TILE_STYLE_URL'),
    routingProvider: RoutingProviderKind.parse(
      str('ROUTING_PROVIDER').isEmpty ? 'goti' : str('ROUTING_PROVIDER'),
    ),
    routingBaseUrl: str('ROUTING_BASE_URL'),
    offlineMapDownloads:
        json['OFFLINE_MAP_DOWNLOADS'] == true ||
        json['OFFLINE_MAP_DOWNLOADS'] == 'true',
    privacyContact: str('PRIVACY_CONTACT'),
    geocoderBaseUrl: str('GEOCODER_BASE_URL'),
  );
  final problems = config.validate(isReleaseBuild: true);
  final tiles = Uri.tryParse(config.tileStyleUrl);
  if (config.tileStyleUrl.isNotEmpty && tiles?.scheme != 'https') {
    problems.add('TILE_STYLE_URL must use https.');
  }
  if (store) {
    if (!config.hasBackend) {
      problems.add(
        'Store builds need SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY.',
      );
    }
    if (config.privacyContact.trim().isEmpty) {
      problems.add(
        'Store builds need PRIVACY_CONTACT (shown in the privacy policy).',
      );
    }
  }
  return problems;
}

void main(List<String> args) {
  final files = args.where((a) => !a.startsWith('--')).toList();
  if (files.length != 1) {
    stderr.writeln(
      'usage: dart run tool/check_release_config.dart <file.json> [--store]',
    );
    exit(2);
  }
  final json =
      jsonDecode(File(files.single).readAsStringSync()) as Map<String, Object?>;
  final problems = checkReleaseConfig(json, store: args.contains('--store'));
  if (problems.isEmpty) {
    stdout.writeln(
      'Release configuration OK'
      '${json['SUPABASE_URL'].toString().isEmpty ? ' (no backend: guest-only build)' : ''}.',
    );
    return;
  }
  for (final p in problems) {
    stderr.writeln('- $p');
  }
  exit(1);
}
