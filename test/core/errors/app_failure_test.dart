import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/errors/app_failure.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('mapAuthError', () {
    test('known codes get specific messages', () {
      final f = mapAuthError(
        const AuthException('bad', code: 'invalid_credentials'),
      );
      expect(f, isA<AuthFailure>());
      expect(f.message, 'Email or password is incorrect.');
      expect((f as AuthFailure).code, 'invalid_credentials');
    });

    test('rate limits by status code', () {
      final f = mapAuthError(
        const AuthException('slow down', statusCode: '429'),
      );
      expect(f.message, contains('Too many attempts'));
    });

    test('unknown auth errors never leak server text', () {
      final f = mapAuthError(const AuthException('internal detail xyz'));
      expect(f.message, isNot(contains('xyz')));
    });

    test('transport errors become NetworkFailure', () {
      expect(
        mapAuthError(const SocketException('offline')),
        isA<NetworkFailure>(),
      );
    });
  });

  group('mapDataError', () {
    test('unique violation', () {
      final f = mapDataError(
        const PostgrestException(message: 'dup', code: '23505'),
      );
      expect(f, isA<ValidationFailure>());
    });

    test('rate limit trigger', () {
      final f = mapDataError(
        const PostgrestException(message: 'rate', code: 'P0429'),
      );
      expect(f.message, contains('too often'));
    });
  });

  test('failureMessage hides non-AppFailure errors', () {
    expect(failureMessage(StateError('boom')), isNot(contains('boom')));
    expect(failureMessage(const ValidationFailure('Nope.')), 'Nope.');
  });
}
