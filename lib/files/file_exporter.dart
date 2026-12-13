import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/providers.dart';
import 'activity_files.dart';
import 'gpx.dart';

enum ExportOutcome { saved, shared, cancelled }

class PickedText {
  const PickedText(this.name, this.text);
  final String name;
  final String text;
}

/// Saving and opening files. Phones hand exports to the share sheet (Files,
/// Drive, email…); desktops show a save dialog.
abstract interface class FileExporter {
  Future<ExportOutcome> export({
    required String fileName,
    required List<int> bytes,
    required String mimeType,
    Rect? shareOrigin,
  });

  /// Lets the user pick a GPX file; null when cancelled.
  Future<PickedText?> pickGpx();
}

class PlatformFileExporter implements FileExporter {
  const PlatformFileExporter();

  static bool get _mobile =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<ExportOutcome> export({
    required String fileName,
    required List<int> bytes,
    required String mimeType,
    Rect? shareOrigin,
  }) async {
    if (_mobile) {
      final dir = Directory(
        p.join((await getTemporaryDirectory()).path, 'exports'),
      );
      await dir.create(recursive: true);
      final file = File(p.join(dir.path, fileName));
      await file.writeAsBytes(bytes, flush: true);
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: mimeType)],
          fileNameOverrides: [fileName],
          sharePositionOrigin: shareOrigin,
        ),
      );
      return result.status == ShareResultStatus.dismissed
          ? ExportOutcome.cancelled
          : ExportOutcome.shared;
    }
    final ext = p.extension(fileName).replaceFirst('.', '');
    final location = await getSaveLocation(
      suggestedName: fileName,
      acceptedTypeGroups: [
        XTypeGroup(label: ext.toUpperCase(), extensions: [ext]),
      ],
    );
    if (location == null) return ExportOutcome.cancelled;
    await File(location.path).writeAsBytes(bytes, flush: true);
    return ExportOutcome.saved;
  }

  @override
  Future<PickedText?> pickGpx() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'GPX',
          extensions: ['gpx'],
          // Android reports GPX under several MIME types.
          mimeTypes: [
            'application/gpx+xml',
            'application/xml',
            'text/xml',
            'application/octet-stream',
          ],
          uniformTypeIdentifiers: ['com.topografix.gpx', 'public.xml'],
        ),
      ],
    );
    if (file == null) return null;
    if (await file.length() > maxGpxBytes) {
      throw const GpxImportException('This file is larger than 25 MB.');
    }
    final bytes = await file.readAsBytes();
    return PickedText(file.name, utf8.decode(bytes, allowMalformed: true));
  }
}

final fileExporterProvider = Provider<FileExporter>(
  (ref) => const PlatformFileExporter(),
);

final activityFilesProvider = Provider<ActivityFiles>(
  (ref) => ActivityFiles(
    ref.watch(databaseProvider),
    clock: ref.watch(clockProvider),
  ),
);
