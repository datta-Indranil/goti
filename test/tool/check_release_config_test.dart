import 'package:flutter_test/flutter_test.dart';

import '../../tool/check_release_config.dart';

void main() {
  const good = {
    'SUPABASE_URL': 'https://abc.supabase.co',
    'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_abc',
    'TILE_STYLE_URL': 'https://tiles.openfreemap.org/styles/liberty',
    'ROUTING_PROVIDER': 'goti',
    'ROUTING_BASE_URL': '',
    'OFFLINE_MAP_DOWNLOADS': false,
    'PRIVACY_CONTACT': 'privacy@goti.example',
  };

  test('a complete store configuration passes', () {
    expect(checkReleaseConfig(good, store: true), isEmpty);
  });

  test('a guest-only build is fine for testing but not for the stores', () {
    final guest = {...good, 'SUPABASE_URL': '', 'SUPABASE_PUBLISHABLE_KEY': ''};
    expect(checkReleaseConfig(guest, store: false), isEmpty);
    expect(checkReleaseConfig(guest, store: true), isNotEmpty);
  });

  test('refuses secret keys, plain http and a missing contact', () {
    expect(
      checkReleaseConfig({
        ...good,
        'SUPABASE_PUBLISHABLE_KEY': 'sb_secret_x',
      }, store: false),
      contains(contains('secret')),
    );
    expect(
      checkReleaseConfig({
        ...good,
        'SUPABASE_URL': 'http://127.0.0.1:54321',
      }, store: false),
      contains(contains('https')),
    );
    expect(
      checkReleaseConfig({
        ...good,
        'TILE_STYLE_URL': 'http://tiles.example',
      }, store: false),
      contains(contains('TILE_STYLE_URL')),
    );
    expect(
      checkReleaseConfig({...good, 'PRIVACY_CONTACT': ' '}, store: true),
      contains(contains('PRIVACY_CONTACT')),
    );
  });
}
