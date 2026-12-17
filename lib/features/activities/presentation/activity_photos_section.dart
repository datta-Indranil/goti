import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../community/application/community_providers.dart';
import '../../../core/database/app_database.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../photos/photo_processing.dart';
import '../../../photos/photos_repository.dart';

/// Photos of one of the user's rides: add, view, delete, upload status.
class ActivityPhotosSection extends ConsumerStatefulWidget {
  const ActivityPhotosSection({required this.activity, super.key});

  final LocalActivity activity;

  @override
  ConsumerState<ActivityPhotosSection> createState() =>
      _ActivityPhotosSectionState();
}

class _ActivityPhotosSectionState extends ConsumerState<ActivityPhotosSection> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.activity.syncState == 'synced') {
      // Photos added on the user's other devices.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          ref
              .read(photosRepositoryProvider)
              .refreshFromServer(widget.activity.id),
        );
      });
    }
  }

  Future<void> _add(int room) async {
    setState(() => _busy = true);
    try {
      final files = await ref.read(photoPickerProvider)(room);
      if (files.isEmpty || !mounted) return;
      final note = await ref
          .read(photoActionsProvider)
          .addPicked(widget.activity.id, files);
      if (note != null && mounted) showGotiSnackBar(context, note);
    } on Object {
      if (mounted) {
        showGotiSnackBar(context, "The photo picker couldn't be opened.");
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(LocalPhoto photo) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this photo?'),
        content: const Text(
          'It is removed from this ride on all your devices and for '
          'everyone who could see it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) await ref.read(photoActionsProvider).delete(photo);
  }

  @override
  Widget build(BuildContext context) {
    final photos = ref.watch(activityPhotosProvider(widget.activity.id));
    final list = photos.value ?? const <LocalPhoto>[];
    final room = PhotoLimits.perActivity - list.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Photos',
          trailing: Text(
            '${list.length}/${PhotoLimits.perActivity}',
            style: GotiText.label,
          ),
        ),
        const SizedBox(height: GotiSpace.xs),
        const Text(
          'Photos are saved again without location, time or camera details '
          'before they leave this device. Others see them only if they can '
          'see the ride.',
          style: GotiText.label,
        ),
        const SizedBox(height: GotiSpace.md),
        Wrap(
          spacing: GotiSpace.sm,
          runSpacing: GotiSpace.sm,
          children: [
            for (final p in list) _Thumb(photo: p, onDelete: () => _delete(p)),
          ],
        ),
        const SizedBox(height: GotiSpace.md),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: _busy || room <= 0 ? null : () => _add(room),
            icon: _busy
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add_photo_alternate_outlined),
            label: Text(
              _busy
                  ? 'Preparing photos…'
                  : room <= 0
                  ? 'Photo limit reached'
                  : 'Add photos',
            ),
          ),
        ),
      ],
    );
  }
}

class _Thumb extends ConsumerWidget {
  const _Thumb({required this.photo, required this.onDelete});

  final LocalPhoto photo;
  final VoidCallback onDelete;

  static const size = 104.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(photoBytesProvider(photo.id));
    final path = photo.storagePath;
    String? remoteUrl;
    if (bytes.hasValue &&
        bytes.value == null &&
        path != null &&
        ref.watch(communityRemoteProvider) != null) {
      final urls = ref.watch(photoUrlsProvider(path)).value;
      remoteUrl = urls == null ? null : urls[path];
    }
    final Widget? picture = switch (bytes.value) {
      final b? => Image.memory(b, fit: BoxFit.cover),
      _ when remoteUrl != null => Image.network(
        remoteUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
      ),
      _ => null,
    };
    final (IconData icon, String status) = switch (photo.syncState) {
      'synced' => (Icons.cloud_done_outlined, 'Uploaded'),
      'pending' => (Icons.cloud_upload_outlined, 'Waiting to upload'),
      _ => (Icons.phone_android, 'On this device only'),
    };
    return Semantics(
      container: true,
      label: 'Photo, $status',
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(GotiRadius.sm),
                child: InkWell(
                  onTap: picture == null
                      ? null
                      : () => showDialog<void>(
                          context: context,
                          builder: (_) => Dialog.fullscreen(
                            backgroundColor: Colors.black,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: InteractiveViewer(child: picture),
                                ),
                                Positioned(
                                  top: GotiSpace.md,
                                  right: GotiSpace.md,
                                  child: SafeArea(
                                    child: IconButton.filledTonal(
                                      tooltip: 'Close',
                                      onPressed: () => Navigator.pop(context),
                                      icon: const Icon(Icons.close),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                  child: Container(
                    color: GotiColors.bgRaised,
                    child:
                        picture ??
                        const Icon(
                          Icons.image_outlined,
                          color: GotiColors.textSecondary,
                        ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 4,
              bottom: 4,
              child: Tooltip(
                message: status,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(GotiRadius.sm),
                  ),
                  child: Icon(icon, size: 14, color: Colors.white),
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: IconButton(
                tooltip: 'Delete photo',
                visualDensity: VisualDensity.compact,
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                icon: const Icon(Icons.close, size: 16, color: Colors.white),
                onPressed: onDelete,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
