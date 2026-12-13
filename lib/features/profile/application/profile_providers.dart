import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../core/errors/app_failure.dart';
import '../../../core/providers.dart';
import '../../auth/application/auth_providers.dart';
import '../data/profile_repository.dart';
import '../domain/profile.dart';

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(
    ref.watch(databaseProvider),
    ref.watch(supabaseClientProvider),
  ),
);

final _log = Logger('profile');

/// The signed-in user's profile: cached copy immediately, refreshed from the
/// server in the background. Null when signed out or not cached yet.
final myProfileProvider = StreamProvider<Profile?>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return Stream.value(null);
  final repo = ref.watch(profileRepositoryProvider);
  repo
      .refresh(userId)
      .then<void>(
        (_) {},
        onError: (Object error) => _log.fine('Profile refresh skipped: $error'),
      );
  return repo.watchCached(userId);
});

/// Saves profile edits and avatar uploads. State holds the last error.
class ProfileEditor extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  ProfileRepository get _repo => ref.read(profileRepositoryProvider);

  String _requireUser() {
    final id = ref.read(currentUserIdProvider);
    if (id == null) {
      throw const AuthFailure('Sign in to edit your profile.');
    }
    return id;
  }

  Future<bool> save(ProfileChanges changes) =>
      _run(() => _repo.update(_requireUser(), changes));

  Future<bool> uploadAvatar(
    Uint8List bytes,
    String fileExtension, {
    String? previousPath,
  }) => _run(
    () => _repo.uploadAvatar(
      userId: _requireUser(),
      bytes: bytes,
      fileExtension: fileExtension,
      previousPath: previousPath,
    ),
  );

  Future<bool> _run(Future<Object?> Function() action) async {
    state = const AsyncLoading();
    try {
      await action();
      if (!ref.mounted) return true;
      state = const AsyncData(null);
      return true;
    } on AppFailure catch (failure, stack) {
      if (ref.mounted) state = AsyncError(failure, stack);
      return false;
    }
  }
}

final profileEditorProvider = NotifierProvider<ProfileEditor, AsyncValue<void>>(
  ProfileEditor.new,
);
