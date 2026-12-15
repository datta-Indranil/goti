import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/config/app_config.dart';

String _jwtWithRole(String role) {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'role': role})}.signature';
}

AppConfig _config(String url, String key) =>
    AppConfig(supabaseUrl: url, supabasePublishableKey: key, tileStyleUrl: '');

void main() {
  group('AppConfig.validate', () {
    test('an empty configuration is valid (guest-only build)', () {
      final config = _config('', '');
      expect(config.hasBackend, isFalse);
      expect(config.validate(isReleaseBuild: true), isEmpty);
    });

    test('url and key must be provided together', () {
      expect(
        _config('https://x.supabase.co', '').validate(isReleaseBuild: false),
        hasLength(1),
      );
    });

    test('accepts https with a publishable key', () {
      final config = _config('https://abc.supabase.co', 'sb_publishable_123');
      expect(config.hasBackend, isTrue);
      expect(config.validate(isReleaseBuild: true), isEmpty);
    });

    test('accepts a legacy anon JWT', () {
      final config = _config('https://abc.supabase.co', _jwtWithRole('anon'));
      expect(config.validate(isReleaseBuild: true), isEmpty);
    });

    test('allows http only for local development hosts in debug builds', () {
      final local = _config('http://127.0.0.1:54321', 'sb_publishable_1');
      expect(local.validate(isReleaseBuild: false), isEmpty);
      expect(local.validate(isReleaseBuild: true), isNotEmpty);
      expect(
        _config(
          'http://example.com',
          'sb_publishable_1',
        ).validate(isReleaseBuild: false),
        isNotEmpty,
      );
    });

    test('rejects secret and service-role keys', () {
      expect(AppConfig.isSecretKey('sb_secret_abc'), isTrue);
      expect(AppConfig.isSecretKey(_jwtWithRole('service_role')), isTrue);
      expect(AppConfig.isSecretKey(_jwtWithRole('anon')), isFalse);
      expect(AppConfig.isSecretKey('not.a.jwt'), isFalse);
      expect(
        _config(
          'https://abc.supabase.co',
          'sb_secret_abc',
        ).validate(isReleaseBuild: false),
        isNotEmpty,
      );
    });

    test('routing provider names and Valhalla URL checks', () {
      expect(
        RoutingProviderKind.parse('openrouteservice'),
        RoutingProviderKind.goti,
      );
      expect(RoutingProviderKind.parse(''), RoutingProviderKind.goti);
      expect(
        RoutingProviderKind.parse('Valhalla'),
        RoutingProviderKind.valhalla,
      );
      expect(RoutingProviderKind.parse('off'), RoutingProviderKind.none);

      AppConfig valhalla(String base) => AppConfig(
        supabaseUrl: '',
        supabasePublishableKey: '',
        tileStyleUrl: '',
        routingProvider: RoutingProviderKind.valhalla,
        routingBaseUrl: base,
      );
      expect(valhalla('').validate(isReleaseBuild: false), isNotEmpty);
      expect(
        valhalla('http://route.example.org').validate(isReleaseBuild: false),
        isNotEmpty,
      );
      expect(
        valhalla('http://localhost:8002').validate(isReleaseBuild: false),
        isEmpty,
      );
      expect(
        valhalla('http://localhost:8002').validate(isReleaseBuild: true),
        isNotEmpty,
      );
      expect(
        valhalla('https://route.example.org').validate(isReleaseBuild: true),
        isEmpty,
      );
    });
  });
}
