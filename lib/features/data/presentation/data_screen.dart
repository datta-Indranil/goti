import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../analytics/domain/periods.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/providers.dart';
import '../../../core/router/app_gate.dart';
import '../../../files/file_exporter.dart';
import '../../../files/gpx.dart';
import '../../../sync/sync_providers.dart';
import '../../auth/application/auth_providers.dart';
import '../../settings/application/settings_providers.dart';
import 'account_deletion.dart';

/// Origin rectangle for the iPad share popover.
Rect? shareOriginOf(BuildContext context) {
  final box = context.findRenderObject();
  return box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
}

/// Picks a GPX file, validates it, checks for a duplicate, imports it and
/// opens the new activity.
Future<void> runGpxImport(BuildContext context, WidgetRef ref) async {
  final exporter = ref.read(fileExporterProvider);
  final files = ref.read(activityFilesProvider);
  final userId = ref.read(currentUserIdProvider);
  final now = ref.read(clockProvider)();

  Future<void> explain(String message) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text("This file can't be imported"),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('OK'),
        ),
      ],
    ),
  );

  final GpxTrack track;
  try {
    final picked = await exporter.pickGpx();
    if (picked == null) return;
    track = parseGpxTrack(picked.text, now: now);
  } on GpxImportException catch (e) {
    if (context.mounted) await explain(e.message);
    return;
  } on Object {
    if (context.mounted) await explain("The file couldn't be read.");
    return;
  }

  final duplicate = await files.findDuplicate(userId, track.start);
  if (duplicate != null && context.mounted) {
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Already imported?'),
        content: Text(
          '“${duplicate.title}” starts at the same time '
          '(${DateFormat.yMMMd().add_jm().format(duplicate.startTime.toLocal())}). '
          'Import this file anyway?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Import anyway'),
          ),
        ],
      ),
    );
    if (go != true) return;
  }

  final visibility =
      ref.read(preferencesProvider).value?.defaultVisibility.name ??
      'followers';
  final result = await files.importTrack(
    track,
    userId: userId,
    visibility: visibility,
  );
  ref.read(activitySyncServiceProvider).syncPending().ignore();
  if (!context.mounted) return;
  showGotiSnackBar(
    context,
    result.skippedPoints == 0
        ? 'Ride imported.'
        : 'Ride imported. ${result.skippedPoints} invalid points were skipped.',
  );
  await context.push(Routes.activity(result.activityId));
}

class DataScreen extends ConsumerStatefulWidget {
  const DataScreen({super.key});

  @override
  ConsumerState<DataScreen> createState() => _DataScreenState();
}

class _DataScreenState extends ConsumerState<DataScreen> {
  String? _busy;

  Future<void> _export(
    String key,
    BuildContext tileContext,
    Future<(String, List<int>, String)> Function() build,
  ) async {
    setState(() => _busy = key);
    final origin = shareOriginOf(tileContext);
    try {
      final (name, bytes, mime) = await build();
      final outcome = await ref
          .read(fileExporterProvider)
          .export(
            fileName: name,
            bytes: bytes,
            mimeType: mime,
            shareOrigin: origin,
          );
      if (mounted && outcome == ExportOutcome.saved) {
        showGotiSnackBar(context, 'Saved $name');
      }
    } on Object {
      if (mounted) showGotiSnackBar(context, "The export couldn't be saved.");
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final files = ref.read(activityFilesProvider);
    final userId = ref.watch(currentUserIdProvider);
    final today = dateKey(ref.watch(clockProvider)());
    final wide = MediaQuery.sizeOf(context).width >= GotiBreakpoints.sidebar;
    final gutter = wide ? GotiSpace.gutterDesktop : GotiSpace.gutterMobile;

    Widget tile({
      required String key,
      required IconData icon,
      required String title,
      required String subtitle,
      required Future<void> Function(BuildContext) onTap,
    }) => Builder(
      builder: (tileContext) => ListTile(
        leading: Icon(icon, color: GotiColors.accent),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: _busy == key
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.chevron_right),
        enabled: _busy == null,
        onTap: () => onTap(tileContext),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Your data')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          gutter,
          GotiSpace.sm,
          gutter,
          GotiSpace.xxl,
        ),
        children: [
          ReadableWidth(
            maxWidth: 720,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader('Export'),
                const SizedBox(height: GotiSpace.sm),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      tile(
                        key: 'zip',
                        icon: Icons.archive_outlined,
                        title: 'Everything (.zip)',
                        subtitle:
                            'Activities as CSV and JSON, a GPX file per ride, '
                            'goals, settings and profile',
                        onTap: (c) => _export(
                          'zip',
                          c,
                          () async => (
                            'goti-export-$today.zip',
                            await files.exportArchive(userId),
                            'application/zip',
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      tile(
                        key: 'csv',
                        icon: Icons.table_chart_outlined,
                        title: 'Activities as CSV',
                        subtitle: 'For spreadsheets. Metres, seconds, UTC',
                        onTap: (c) => _export(
                          'csv',
                          c,
                          () async => (
                            'goti-activities-$today.csv',
                            utf8.encode(await files.activitiesCsv(userId)),
                            'text/csv',
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      tile(
                        key: 'json',
                        icon: Icons.data_object,
                        title: 'Activities as JSON',
                        subtitle: 'Includes GPS quality and best efforts',
                        onTap: (c) => _export(
                          'json',
                          c,
                          () async => (
                            'goti-activities-$today.json',
                            utf8.encode(await files.activitiesJson(userId)),
                            'application/json',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: GotiSpace.sm),
                const Text(
                  'GPX files contain your full route, including where rides '
                  'start and end. Share them with care.',
                  style: GotiText.label,
                ),
                const SizedBox(height: GotiSpace.xl),
                const SectionHeader('Import'),
                const SizedBox(height: GotiSpace.sm),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: tile(
                    key: 'import',
                    icon: Icons.upload_file_outlined,
                    title: 'Import a GPX ride',
                    subtitle:
                        'A recorded track with timestamps, from another app '
                        'or device',
                    onTap: (_) async {
                      setState(() => _busy = 'import');
                      try {
                        await runGpxImport(context, ref);
                      } finally {
                        if (mounted) setState(() => _busy = null);
                      }
                    },
                  ),
                ),
                const SizedBox(height: GotiSpace.sm),
                const Text(
                  'Imported rides are processed like recorded ones. GPX has '
                  'no accuracy or speed data, so distances can differ from '
                  'the original app by a few percent. Imported rides count '
                  'for records but not achievements.',
                  style: GotiText.label,
                ),
                const SizedBox(height: GotiSpace.xl),
                const AccountDeletionSection(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
