import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:logging/logging.dart';
import 'package:uuid/uuid.dart';

import '../core/database/app_database.dart';
import '../core/errors/app_failure.dart';
import '../core/providers.dart';
import '../sync/sync_providers.dart';
import '../sync/sync_remote.dart';
import 'photo_processing.dart';

/// Photos of the user's own rides: stored on the device (already stripped of
/// metadata), uploaded through the outbox after the ride itself.
class PhotosRepository {
  PhotosRepository(
    this._db, {
    this._remote,
    DateTime Function()? clock,
    String Function()? newId,
  }) : _clock = clock ?? DateTime.now,
       _newId = newId ?? (() => const Uuid().v7());

  final AppDatabase _db;
  final SyncRemote? _remote;
  final DateTime Function() _clock;
  final String Function() _newId;
  static final _log = Logger('photos');

  Stream<List<LocalPhoto>> watch(String activityId) =>
      (_db.select(_db.activityPhotos)
            ..where(
              (t) => t.activityId.equals(activityId) & t.deletedAt.isNull(),
            )
            ..orderBy([
              (t) => OrderingTerm.asc(t.createdAt),
              (t) => OrderingTerm.asc(t.id),
            ]))
          .watch();

  /// The stored JPEG, or null for a photo that only exists on the server.
  Future<Uint8List?> bytes(String photoId) async => (await (_db.select(
    _db.photoBlobs,
  )..where((t) => t.photoId.equals(photoId))).getSingleOrNull())?.jpeg;

  /// Adds prepared photos to a ride, up to [PhotoLimits.perActivity].
  /// Returns how many were added.
  Future<int> add(String activityId, List<PreparedPhoto> photos) =>
      _db.transaction(() async {
        final activity = await (_db.select(
          _db.activities,
        )..where((t) => t.id.equals(activityId))).getSingle();
        final existing = await _count(activityId);
        final room = PhotoLimits.perActivity - existing;
        if (room <= 0) {
          throw const ValidationFailure(
            'A ride can have at most ${PhotoLimits.perActivity} photos.',
          );
        }
        final now = _clock().toUtc();
        var added = 0;
        for (final p in photos.take(room)) {
          final id = _newId();
          await _db
              .into(_db.activityPhotos)
              .insert(
                ActivityPhotosCompanion.insert(
                  id: id,
                  activityId: activityId,
                  width: p.width,
                  height: p.height,
                  byteCount: Value(p.jpeg.lengthInBytes),
                  syncState: Value(
                    activity.userId == null ? 'local_only' : 'pending',
                  ),
                  // Keeps the chosen order when several are added at once.
                  createdAt: now.add(Duration(microseconds: added)),
                ),
              );
          await _db
              .into(_db.photoBlobs)
              .insert(PhotoBlobsCompanion.insert(photoId: id, jpeg: p.jpeg));
          await _enqueue(id, 'upload');
          added++;
        }
        return added;
      });

  Future<int> _count(String activityId) async {
    final n = _db.activityPhotos.id.count();
    final row =
        await (_db.selectOnly(_db.activityPhotos)
              ..addColumns([n])
              ..where(
                _db.activityPhotos.activityId.equals(activityId) &
                    _db.activityPhotos.deletedAt.isNull(),
              ))
            .getSingle();
    return row.read(n) ?? 0;
  }

  /// Removes a photo. One that may have reached the server is hidden at once
  /// and removed there by the outbox; a guest ride's photo goes right away.
  Future<void> delete(LocalPhoto photo) => _db.transaction(() async {
    final activity = await (_db.select(
      _db.activities,
    )..where((t) => t.id.equals(photo.activityId))).getSingleOrNull();
    if (activity?.userId == null && photo.storagePath == null) {
      await (_db.delete(
        _db.activityPhotos,
      )..where((t) => t.id.equals(photo.id))).go();
      await (_db.delete(_db.syncQueue)..where(
            (t) => t.entityType.equals('photo') & t.entityId.equals(photo.id),
          ))
          .go();
      return;
    }
    await (_db.update(_db.activityPhotos)..where((t) => t.id.equals(photo.id)))
        .write(ActivityPhotosCompanion(deletedAt: Value(_clock().toUtc())));
    await _enqueue(photo.id, 'delete');
  });

  /// Brings in photos added on the user's other devices (shown from the
  /// server) and drops ones deleted elsewhere. Never touches photos that
  /// are still waiting to upload.
  Future<void> refreshFromServer(String activityId) async {
    final remote = _remote;
    if (remote == null) return;
    final List<Map<String, dynamic>> rows;
    try {
      rows = await remote.activityPhotos(activityId);
    } on Object catch (e) {
      _log.fine('Photo refresh skipped: $e');
      return;
    }
    await _db.transaction(() async {
      final local = {
        for (final p in await (_db.select(
          _db.activityPhotos,
        )..where((t) => t.activityId.equals(activityId))).get())
          p.id: p,
      };
      final onServer = {for (final r in rows) r['id']! as String: r};
      for (final r in rows) {
        if (local.containsKey(r['id'])) continue;
        await _db
            .into(_db.activityPhotos)
            .insert(
              ActivityPhotosCompanion.insert(
                id: r['id']! as String,
                activityId: activityId,
                width: (r['width'] as num?)?.toInt() ?? 0,
                height: (r['height'] as num?)?.toInt() ?? 0,
                storagePath: Value(r['storage_path'] as String?),
                syncState: const Value('synced'),
                createdAt: DateTime.parse(r['created_at']! as String),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
      for (final p in local.values) {
        if (p.syncState == 'synced' &&
            p.deletedAt == null &&
            !onServer.containsKey(p.id)) {
          await (_db.delete(
            _db.activityPhotos,
          )..where((t) => t.id.equals(p.id))).go();
        }
      }
    });
  }

  Future<void> _enqueue(String id, String op) => _db
      .into(_db.syncQueue)
      .insert(
        SyncQueueCompanion.insert(
          entityType: 'photo',
          entityId: id,
          operation: op,
          nextAttemptAt: _clock().toUtc(),
        ),
        onConflict: DoUpdate(
          (_) => SyncQueueCompanion(
            attempts: const Value(0),
            state: const Value('pending'),
            nextAttemptAt: Value(_clock().toUtc()),
          ),
          target: [
            _db.syncQueue.entityType,
            _db.syncQueue.entityId,
            _db.syncQueue.operation,
          ],
        ),
      );
}

final photosRepositoryProvider = Provider<PhotosRepository>(
  (ref) => PhotosRepository(
    ref.watch(databaseProvider),
    remote: ref.watch(syncRemoteProvider),
    clock: ref.watch(clockProvider),
  ),
);

final activityPhotosProvider = StreamProvider.autoDispose
    .family<List<LocalPhoto>, String>(
      (ref, activityId) =>
          ref.watch(photosRepositoryProvider).watch(activityId),
    );

final photoBytesProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>(
      (ref, photoId) => ref.watch(photosRepositoryProvider).bytes(photoId),
    );

/// Picks pictures: returns the raw bytes of each chosen file (at most [max]).
typedef PhotoPicker = Future<List<Uint8List>> Function(int max);

/// The platform picker (gallery on phones, a file dialog on desktop). Tests
/// supply files instead.
final photoPickerProvider = Provider<PhotoPicker>(
  (ref) => (max) async {
    final picker = ImagePicker();
    // requestFullMetadata: false avoids asking for full photo-library access
    // on iOS; GOTI removes metadata anyway.
    final files = max == 1
        ? [
            ?await picker.pickImage(
              source: ImageSource.gallery,
              requestFullMetadata: false,
            ),
          ]
        : await picker.pickMultiImage(limit: max, requestFullMetadata: false);
    return [for (final f in files.take(max)) await f.readAsBytes()];
  },
);

/// Adds, deletes and uploads photos of one ride.
class PhotoActions {
  PhotoActions(this._ref);

  final Ref _ref;

  /// Prepares (strips metadata) and stores the picked files, then starts an
  /// upload. Returns a message for the user, or null when all went well.
  Future<String?> addPicked(String activityId, List<Uint8List> files) async {
    final prepared = <PreparedPhoto>[];
    var unreadable = 0;
    for (final f in files) {
      try {
        prepared.add(await preparePhoto(f));
      } on ValidationFailure {
        unreadable++;
      }
    }
    String? note;
    if (unreadable > 0) {
      note = unreadable == files.length
          ? "GOTI couldn't read ${files.length == 1 ? 'that photo' : 'those photos'}. "
                "Use JPEG, PNG or WebP (HEIC and RAW aren't supported yet)."
          : "$unreadable of the photos couldn't be read and were skipped.";
    }
    if (prepared.isEmpty) return note;
    try {
      final added = await _ref
          .read(photosRepositoryProvider)
          .add(activityId, prepared);
      if (added < prepared.length) {
        note =
            'Only $added added: a ride can have at most '
            '${PhotoLimits.perActivity} photos.';
      }
    } on ValidationFailure catch (e) {
      return e.message;
    }
    _ref.read(activitySyncServiceProvider).syncPending().ignore();
    return note;
  }

  Future<void> delete(LocalPhoto photo) async {
    await _ref.read(photosRepositoryProvider).delete(photo);
    _ref.read(activitySyncServiceProvider).syncPending().ignore();
  }
}

final photoActionsProvider = Provider<PhotoActions>(PhotoActions.new);
