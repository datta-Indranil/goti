import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:logging/logging.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/app_database.dart';
import '../../../core/errors/app_failure.dart';
import '../domain/profile.dart';

/// Profiles are read from the local cache first (offline-friendly) and
/// refreshed from Supabase when possible.
class ProfileRepository {
  ProfileRepository(this._db, this._client);

  final AppDatabase _db;
  final SupabaseClient? _client;
  static final _log = Logger('profile');

  static const avatarBucket = 'avatars';
  static const maxAvatarBytes = 2 * 1024 * 1024;

  SupabaseClient get _requireClient =>
      _client ?? (throw const NotConfiguredFailure());

  Stream<Profile?> watchCached(String userId) =>
      (_db.select(_db.cachedProfiles)..where((t) => t.id.equals(userId)))
          .watchSingleOrNull()
          .map((row) => row == null ? null : _fromRow(row));

  static Profile _fromRow(CachedProfileRow row) => Profile(
    id: row.id,
    username: row.username,
    displayName: row.displayName,
    bio: row.bio,
    city: row.city,
    avatarPath: row.avatarPath,
  );

  Future<void> _cache(Profile p) => _db
      .into(_db.cachedProfiles)
      .insertOnConflictUpdate(
        CachedProfilesCompanion.insert(
          id: p.id,
          username: Value(p.username),
          displayName: Value(p.displayName),
          bio: Value(p.bio),
          city: Value(p.city),
          avatarPath: Value(p.avatarPath),
          updatedAt: DateTime.now().toUtc(),
        ),
      );

  /// Fetches the server copy and caches it. Throws [AppFailure].
  Future<Profile> refresh(String userId) async {
    try {
      final data = await _requireClient
          .from('profiles')
          .select('id, username, display_name, bio, city, avatar_path')
          .eq('id', userId)
          .single();
      final profile = Profile.fromJson(data);
      await _cache(profile);
      return profile;
    } catch (error) {
      throw mapDataError(error);
    }
  }

  Future<Profile> update(String userId, ProfileChanges changes) async {
    try {
      final data = await _requireClient
          .from('profiles')
          .update(changes.toJson())
          .eq('id', userId)
          .select('id, username, display_name, bio, city, avatar_path')
          .single();
      final profile = Profile.fromJson(data);
      await _cache(profile);
      return profile;
    } on PostgrestException catch (error) {
      if (error.code == '23505') {
        throw const ValidationFailure('That username is already taken.');
      }
      throw mapDataError(error);
    } catch (error) {
      throw mapDataError(error);
    }
  }

  /// Uploads a new avatar into `avatars/<userId>/` and points the profile at
  /// it, then removes the previous file.
  Future<Profile> uploadAvatar({
    required String userId,
    required Uint8List bytes,
    required String fileExtension,
    String? previousPath,
  }) async {
    final ext = fileExtension.toLowerCase().replaceFirst('.', '');
    final contentType = switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'jpg' || 'jpeg' => 'image/jpeg',
      _ => throw const ValidationFailure('Choose a JPEG, PNG or WebP image.'),
    };
    if (bytes.lengthInBytes > maxAvatarBytes) {
      throw const ValidationFailure('Choose an image under 2 MB.');
    }
    final client = _requireClient;
    final path =
        '$userId/avatar-${DateTime.now().millisecondsSinceEpoch}.$ext';
    try {
      await client.storage
          .from(avatarBucket)
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: contentType),
          );
      final data = await client
          .from('profiles')
          .update({'avatar_path': path})
          .eq('id', userId)
          .select('id, username, display_name, bio, city, avatar_path')
          .single();
      final profile = Profile.fromJson(data);
      await _cache(profile);
      if (previousPath != null && previousPath != path) {
        try {
          await client.storage.from(avatarBucket).remove([previousPath]);
        } catch (error) {
          _log.info('Old avatar not removed: $error');
        }
      }
      return profile;
    } catch (error) {
      throw mapDataError(error);
    }
  }

  /// Public URL for an avatar path (the bucket is public-read).
  String? avatarUrl(String? path) {
    final client = _client;
    if (client == null || path == null || path.isEmpty) return null;
    return client.storage.from(avatarBucket).getPublicUrl(path);
  }
}
