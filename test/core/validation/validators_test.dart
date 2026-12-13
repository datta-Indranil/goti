import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/validation/validators.dart';

void main() {
  test('email', () {
    expect(Validators.email('rider@goti.app'), isNull);
    expect(Validators.email('  rider@goti.app  '), isNull);
    expect(Validators.email(''), isNotNull);
    expect(Validators.email('rider@'), isNotNull);
    expect(Validators.email('no spaces@goti.app'), isNotNull);
  });

  test('password needs 8+ characters with letters and numbers', () {
    expect(Validators.password('abc12345'), isNull);
    expect(Validators.password('abc123'), isNotNull);
    expect(Validators.password('abcdefgh'), isNotNull);
    expect(Validators.password('12345678'), isNotNull);
  });

  test('username matches the database rule', () {
    expect(Validators.username(''), isNull, reason: 'optional');
    expect(Validators.username('dhaka_rider_7'), isNull);
    expect(Validators.username('ab'), isNotNull);
    expect(Validators.username('Dhaka'), isNotNull);
    expect(Validators.username('a' * 31), isNotNull);
  });

  test('display name', () {
    expect(Validators.displayName('Nadia'), isNull);
    expect(Validators.displayName('   '), isNotNull);
    expect(Validators.displayName('x' * 61), isNotNull);
  });

  test('otp code', () {
    expect(Validators.otpCode('123456'), isNull);
    expect(Validators.otpCode('12345'), isNotNull);
    expect(Validators.otpCode('12a456'), isNotNull);
  });
}
