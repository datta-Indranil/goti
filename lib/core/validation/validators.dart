/// Form validators. Each returns an error message, or null when valid.
/// The database enforces the same limits with CHECK constraints.
abstract final class Validators {
  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static final _username = RegExp(r'^[a-z0-9_]{3,30}$');
  static final _code = RegExp(r'^\d{6}$');

  static String? email(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Enter your email address.';
    if (!_email.hasMatch(v)) return 'Enter a valid email address.';
    return null;
  }

  static String? password(String? value) {
    final v = value ?? '';
    if (v.length < 8) return 'Use at least 8 characters.';
    if (!v.contains(RegExp('[A-Za-z]')) || !v.contains(RegExp('[0-9]'))) {
      return 'Use both letters and numbers.';
    }
    return null;
  }

  static String? requiredText(String? value, {String field = 'This field'}) =>
      (value?.trim() ?? '').isEmpty ? '$field is required.' : null;

  static String? displayName(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Enter your name.';
    if (v.length > 60) return 'Keep it under 60 characters.';
    return null;
  }

  /// Usernames are optional; when present they must match the server rule.
  static String? username(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;
    if (!_username.hasMatch(v)) {
      return 'Use 3–30 lowercase letters, numbers or underscores.';
    }
    return null;
  }

  static String? maxLength(String? value, int max) =>
      (value?.trim().length ?? 0) > max
      ? 'Keep it under $max characters.'
      : null;

  static String? otpCode(String? value) => _code.hasMatch(value?.trim() ?? '')
      ? null
      : 'Enter the 6-digit code from the email.';
}
