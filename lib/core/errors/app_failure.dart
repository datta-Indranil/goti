import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Errors that repositories throw. [message] is safe to show to the user.
sealed class AppFailure implements Exception {
  const AppFailure(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

final class NetworkFailure extends AppFailure {
  const NetworkFailure([
    super.message =
        "You're offline or the server can't be reached. "
        'Your changes are kept on this device.',
  ]);
}

final class AuthFailure extends AppFailure {
  const AuthFailure(super.message, {this.code});

  /// Supabase Auth error code, when one was returned.
  final String? code;
}

final class ValidationFailure extends AppFailure {
  const ValidationFailure(super.message);
}

final class NotConfiguredFailure extends AppFailure {
  const NotConfiguredFailure([
    super.message =
        'Accounts are not available in this build. '
        'You can keep using GOTI on this device.',
  ]);
}

final class UnexpectedFailure extends AppFailure {
  const UnexpectedFailure([
    super.message = 'Something went wrong. Please try again.',
  ]);
}

/// User-facing text for any error that reaches the UI.
String failureMessage(Object? error) => switch (error) {
  final AppFailure f => f.message,
  _ => const UnexpectedFailure().message,
};

bool _isNetworkError(Object error) =>
    error is SocketException ||
    error is TimeoutException ||
    error is HttpException ||
    error is AuthRetryableFetchException;

/// Maps Supabase Auth errors (and transport errors) to [AppFailure].
/// Codes: https://supabase.com/docs/guides/auth/debugging/error-codes
AppFailure mapAuthError(Object error) {
  if (error is AppFailure) return error;
  if (_isNetworkError(error)) return const NetworkFailure();
  if (error is AuthException) {
    final code = error.code;
    final message = switch (code) {
      'invalid_credentials' => 'Email or password is incorrect.',
      'email_not_confirmed' =>
        'Confirm your email first. Enter the code we sent you.',
      'user_already_exists' ||
      'email_exists' => 'An account with this email already exists.',
      'weak_password' =>
        'Choose a stronger password: at least 8 characters, mixing letters '
            'and numbers.',
      'same_password' =>
        'Your new password must be different from the current one.',
      'otp_expired' =>
        'That code is incorrect or has expired. Request a new one.',
      'email_address_invalid' ||
      'validation_failed' => 'Enter a valid email address.',
      'signup_disabled' => 'New sign-ups are currently closed.',
      'over_email_send_rate_limit' || 'over_request_rate_limit' =>
        'Too many attempts. Wait a minute and try again.',
      _ => null,
    };
    if (message != null) return AuthFailure(message, code: code);
    if (error.statusCode == '429') {
      return AuthFailure(
        'Too many attempts. Wait a minute and try again.',
        code: code,
      );
    }
    return AuthFailure(
      'Sign-in failed. Please check your details and try again.',
      code: code,
    );
  }
  return const UnexpectedFailure();
}

/// Maps PostgREST / Storage errors to [AppFailure].
AppFailure mapDataError(Object error) {
  if (error is AppFailure) return error;
  if (_isNetworkError(error)) return const NetworkFailure();
  if (error is PostgrestException) {
    return switch (error.code) {
      '23505' => const ValidationFailure('That value is already taken.'),
      '23514' => const ValidationFailure(
        'Some values are outside the allowed range.',
      ),
      '42501' => const ValidationFailure(
        "You don't have permission to do that.",
      ),
      'P0429' => const ValidationFailure(
        "You're doing that too often. Try again shortly.",
      ),
      'P0413' => const ValidationFailure(
        'An activity can have at most 10 photos.',
      ),
      _ => const UnexpectedFailure(),
    };
  }
  if (error is StorageException) {
    return const ValidationFailure(
      "The photo couldn't be uploaded. Use a JPEG, PNG or WebP under 2 MB.",
    );
  }
  return const UnexpectedFailure();
}
