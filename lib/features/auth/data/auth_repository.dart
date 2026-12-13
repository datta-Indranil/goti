import 'package:logging/logging.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_failure.dart';

/// Who is signed in. Deliberately small so the rest of the app does not
/// depend on Supabase types.
final class AuthSnapshot {
  const AuthSnapshot({this.userId, this.email});

  static const signedOut = AuthSnapshot();

  final String? userId;
  final String? email;

  bool get isSignedIn => userId != null;

  @override
  bool operator ==(Object other) =>
      other is AuthSnapshot && other.userId == userId && other.email == email;

  @override
  int get hashCode => Object.hash(userId, email);
}

enum SignUpOutcome { signedIn, confirmationRequired }

abstract interface class AuthRepository {
  bool get isAvailable;
  AuthSnapshot get current;

  /// Emits the current state first, then every change.
  Stream<AuthSnapshot> changes();

  Future<void> signIn({required String email, required String password});

  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
    required String displayName,
  });

  Future<void> verifySignUpCode({required String email, required String code});
  Future<void> resendSignUpCode(String email);
  Future<void> requestPasswordReset(String email);

  /// Verifies the emailed recovery code, then sets [newPassword].
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  });

  Future<void> changePassword(String newPassword);
  Future<void> signOut();
}

/// Supabase Auth implementation. Email confirmation and password recovery use
/// 6-digit codes (see supabase/templates), so no deep links are required on
/// any platform.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client);

  final SupabaseClient _client;
  static final _log = Logger('auth');

  GoTrueClient get _auth => _client.auth;

  @override
  bool get isAvailable => true;

  @override
  AuthSnapshot get current => _snapshot(_auth.currentSession);

  @override
  Stream<AuthSnapshot> changes() async* {
    yield current;
    yield* _auth.onAuthStateChange.map((state) => _snapshot(state.session));
  }

  static AuthSnapshot _snapshot(Session? session) {
    final user = session?.user;
    return user == null
        ? AuthSnapshot.signedOut
        : AuthSnapshot(userId: user.id, email: user.email);
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (error, stack) {
      final failure = mapAuthError(error);
      if (failure is UnexpectedFailure) {
        _log.warning('Unexpected auth error', error, stack);
      }
      throw failure;
    }
  }

  @override
  Future<void> signIn({required String email, required String password}) =>
      _guard(
        () => _auth.signInWithPassword(email: email.trim(), password: password),
      );

  @override
  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
    required String displayName,
  }) => _guard(() async {
    final response = await _auth.signUp(
      email: email.trim(),
      password: password,
      data: {'display_name': displayName.trim()},
    );
    return response.session != null
        ? SignUpOutcome.signedIn
        : SignUpOutcome.confirmationRequired;
  });

  @override
  Future<void> verifySignUpCode({
    required String email,
    required String code,
  }) => _guard(
    () => _auth.verifyOTP(
      email: email.trim(),
      token: code.trim(),
      type: OtpType.email,
    ),
  );

  @override
  Future<void> resendSignUpCode(String email) =>
      _guard(() => _auth.resend(email: email.trim(), type: OtpType.signup));

  @override
  Future<void> requestPasswordReset(String email) =>
      _guard(() => _auth.resetPasswordForEmail(email.trim()));

  @override
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) => _guard(() async {
    await _auth.verifyOTP(
      email: email.trim(),
      token: code.trim(),
      type: OtpType.recovery,
    );
    await _auth.updateUser(UserAttributes(password: newPassword));
  });

  @override
  Future<void> changePassword(String newPassword) =>
      _guard(() => _auth.updateUser(UserAttributes(password: newPassword)));

  @override
  Future<void> signOut() async {
    try {
      // The local session is removed before the server call, so a network
      // failure here still signs the user out on this device.
      await _auth.signOut();
    } on AuthException catch (error) {
      if (mapAuthError(error) is! NetworkFailure) rethrow;
      _log.info('Signed out locally; server revoke will not be retried.');
    } on Exception catch (error) {
      if (mapAuthError(error) is! NetworkFailure) rethrow;
    }
  }
}

/// Used when the build has no Supabase configuration.
class UnavailableAuthRepository implements AuthRepository {
  const UnavailableAuthRepository();

  @override
  bool get isAvailable => false;

  @override
  AuthSnapshot get current => AuthSnapshot.signedOut;

  @override
  Stream<AuthSnapshot> changes() => Stream.value(AuthSnapshot.signedOut);

  Never _unavailable() => throw const NotConfiguredFailure();

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async => _unavailable();

  @override
  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async => _unavailable();

  @override
  Future<void> verifySignUpCode({
    required String email,
    required String code,
  }) async => _unavailable();

  @override
  Future<void> resendSignUpCode(String email) async => _unavailable();

  @override
  Future<void> requestPasswordReset(String email) async => _unavailable();

  @override
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async => _unavailable();

  @override
  Future<void> changePassword(String newPassword) async => _unavailable();

  @override
  Future<void> signOut() async {}
}
