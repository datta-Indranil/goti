import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../analytics/application/analytics_providers.dart';
import '../../../analytics/domain/achievements.dart';
import '../../../community/application/community_providers.dart';
import '../../../core/database/app_database.dart';
import '../../../core/design/text_field.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/domain/activity_visibility.dart';
import '../../../core/router/app_gate.dart';
import '../../../core/units/units.dart';
import '../../../core/validation/validators.dart';
import '../../../files/activity_files.dart';
import '../../../files/file_exporter.dart';
import '../../../gps/application/recorder_controller.dart';
import '../../../gps/domain/geo.dart';
import '../../../routing/application/route_planner.dart';
import '../../../sync/sync_providers.dart';
import '../../auth/application/auth_providers.dart';
import '../../data/presentation/data_screen.dart';
import '../../record/presentation/route_map.dart';
import '../../settings/application/settings_providers.dart';
import 'activity_charts.dart';
import 'activity_photos_section.dart';

final activityProvider = StreamProvider.family<LocalActivity?, String>(
  (ref, id) => ref.watch(recordingRepositoryProvider).watchActivity(id),
);

/// Smoothed accepted positions of a finished activity, thinned for drawing.
final activityRouteProvider = FutureProvider.family<List<RoutePoint>, String>((
  ref,
  id,
) async {
  // Recompute once a pulled ride's track has been downloaded.
  ref.watch(activityProvider(id).select((a) => a.value?.pointsState));
  final rows = await ref.watch(recordingRepositoryProvider).processedPoints(id);
  final route = <RoutePoint>[];
  for (final r in rows) {
    if (r.status != 'accepted') continue;
    // Tracks downloaded from the server have no smoothed positions.
    final lat = r.smoothedLatitude ?? r.latitude;
    final lon = r.smoothedLongitude ?? r.longitude;
    if (route.isNotEmpty &&
        haversineM(route.last.lat, route.last.lon, lat, lon) < 5) {
      continue;
    }
    route.add((lat: lat, lon: lon));
  }
  return route;
});

/// Ride summary: statistics, route, charts, best efforts, GPS quality, and
/// editing of title, description and visibility.
class ActivitySummaryScreen extends ConsumerWidget {
  const ActivitySummaryScreen({required this.activityId, super.key});

  final String activityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watch(activityProvider(activityId));
    return switch (activity) {
      AsyncData(value: final a?) when a.deletedAt == null => _Summary(
        activity: a,
      ),
      AsyncData() => Scaffold(
        appBar: AppBar(),
        body: const EmptyState(
          icon: Icons.search_off,
          title: 'Activity not found',
          message: 'It may have been deleted.',
        ),
      ),
      AsyncError() => Scaffold(
        appBar: AppBar(),
        body: const EmptyState(
          icon: Icons.error_outline,
          title: "This activity couldn't be opened",
          message: 'Please try again.',
        ),
      ),
      _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }
}

class _Summary extends ConsumerWidget {
  const _Summary({required this.activity});

  final LocalActivity activity;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this activity?'),
        content: const Text(
          'It is removed from this device and, once synced, from your account. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: GotiColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final repo = ref.read(recordingRepositoryProvider);
    final sync = ref.read(activitySyncServiceProvider);
    await repo.deleteActivity(activity.id);
    sync.syncPending().ignore();
    if (context.mounted) {
      context.canPop() ? context.pop() : context.go(Routes.home);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fmt = ref.watch(unitFormatterProvider);
    final route =
        ref.watch(activityRouteProvider(activity.id)).value ?? const [];
    final start = activity.startTime.toLocal();
    final when = DateFormat.yMMMEd().add_jm().format(start);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Activity'),
        actions: [
          _SaveAsRouteButton(activity: activity),
          _ExportGpxButton(activity: activity),
          IconButton(
            tooltip: 'Delete activity',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(context, ref),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(GotiSpace.lg),
        children: [
          ReadableWidth(
            maxWidth: 820,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(activity.title, style: GotiText.headline),
                const SizedBox(height: GotiSpace.xs),
                Text(when, style: GotiText.label),
                const SizedBox(height: GotiSpace.sm),
                _EarnedOnThisRide(activityId: activity.id),
                _SyncStatus(state: activity.syncState),
                _CommunityLink(activity: activity),
                if (activity.pointsState == 'remote')
                  _TrackDownload(activityId: activity.id),
                const SizedBox(height: GotiSpace.lg),
                if (route.length >= 2)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(GotiRadius.md),
                    child: SizedBox(
                      height: 260,
                      child: ref.watch(routeMapBuilderProvider)(route: route),
                    ),
                  ),
                const SizedBox(height: GotiSpace.lg),
                GotiCard(
                  child: StatRow(
                    children: [
                      StatTile(
                        label: 'Distance',
                        measure: fmt.distance(activity.distanceM),
                      ),
                      StatTile(
                        label: 'Moving time',
                        measure: Measure(
                          UnitFormatter.clockDuration(
                            Duration(milliseconds: activity.movingMs),
                          ),
                          '',
                        ),
                      ),
                      StatTile(
                        label: 'Elapsed time',
                        measure: Measure(
                          UnitFormatter.clockDuration(
                            Duration(milliseconds: activity.elapsedMs),
                          ),
                          '',
                        ),
                      ),
                      StatTile(
                        label: 'Avg speed',
                        measure: fmt.speed(activity.averageSpeedMps),
                      ),
                      StatTile(
                        label: 'Max speed',
                        measure: fmt.speed(activity.maxSpeedMps),
                      ),
                      StatTile(
                        label: 'Climb (est.)',
                        measure: fmt.elevation(activity.elevationGainM),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: GotiSpace.md),
                ActivityCharts(activityId: activity.id),
                const SizedBox(height: GotiSpace.md),
                ActivityEfforts(activityId: activity.id),
                const SizedBox(height: GotiSpace.md),
                ActivityPhotosSection(activity: activity),
                const SizedBox(height: GotiSpace.lg),
                _GpsQuality(activity: activity),
                const SizedBox(height: GotiSpace.xl),
                _DetailsForm(activity: activity),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Achievements this ride earned (computed from all rides on this device).
class _EarnedOnThisRide extends ConsumerWidget {
  const _EarnedOnThisRide({required this.activityId});

  final String activityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final earned = [
      for (final a
          in ref.watch(achievementsProvider).value ??
              const <EarnedAchievement>[])
        if (a.ride.id == activityId) a,
    ];
    if (earned.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: GotiSpace.md),
      child: Semantics(
        container: true,
        label:
            'Achievements earned on this ride: '
            '${earned.map((a) => a.def.title).join(', ')}',
        excludeSemantics: true,
        child: Wrap(
          spacing: GotiSpace.sm,
          runSpacing: GotiSpace.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('New on this ride', style: GotiText.label),
            for (final a in earned)
              Chip(
                avatar: const Icon(
                  Icons.emoji_events_outlined,
                  size: 18,
                  color: GotiColors.accent,
                ),
                label: Text(a.def.title),
              ),
          ],
        ),
      ),
    );
  }
}

/// Opens the community view of a synced ride (likes, comments and the map
/// others see).
class _CommunityLink extends ConsumerWidget {
  const _CommunityLink({required this.activity});

  final LocalActivity activity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (activity.syncState != 'synced' ||
        ref.watch(communityRemoteProvider) == null) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: () => context.push(Routes.post(activity.id)),
        icon: const Icon(Icons.forum_outlined, size: 18),
        label: const Text('Likes, comments and the map others see'),
      ),
    );
  }
}

final _hasTrackProvider = FutureProvider.family<bool, String>((ref, id) {
  ref.watch(activityProvider(id).select((a) => a.value?.pointsState));
  return ref.watch(activityFilesProvider).hasTrack(id);
});

/// Fetches the route of a ride recorded on another device.
class _TrackDownload extends ConsumerWidget {
  const _TrackDownload({required this.activityId});

  final String activityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final download = ref.watch(trackDownloadProvider(activityId));
    return Padding(
      padding: const EdgeInsets.only(top: GotiSpace.md),
      child: switch (download) {
        AsyncData(value: false) || AsyncError() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const InlineBanner(
              icon: Icons.cloud_download_outlined,
              message:
                  'Recorded on another device. The route downloads when you '
                  'are online.',
            ),
            TextButton(
              onPressed: () =>
                  ref.invalidate(trackDownloadProvider(activityId)),
              child: const Text('Try again'),
            ),
          ],
        ),
        _ => const InlineBanner(
          icon: Icons.cloud_download_outlined,
          message: 'Downloading the route from your account…',
        ),
      },
    );
  }
}

class _SaveAsRouteButton extends ConsumerWidget {
  const _SaveAsRouteButton({required this.activity});

  final LocalActivity activity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasTrack = ref.watch(_hasTrackProvider(activity.id)).value ?? false;
    if (!hasTrack) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Save as route',
      icon: const Icon(Icons.add_road),
      onPressed: () async {
        final id = await ref
            .read(routesRepositoryProvider)
            .saveFromActivity(
              activity.id,
              userId: ref.read(currentUserIdProvider),
            );
        ref.read(activitySyncServiceProvider).syncPending().ignore();
        if (context.mounted) {
          showGotiSnackBar(context, 'Saved as a route.');
          await context.push(Routes.route(id));
        }
      },
    );
  }
}

class _ExportGpxButton extends ConsumerWidget {
  const _ExportGpxButton({required this.activity});

  final LocalActivity activity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasTrack = ref.watch(_hasTrackProvider(activity.id)).value ?? false;
    if (!hasTrack) return const SizedBox.shrink();
    return Builder(
      builder: (buttonContext) => IconButton(
        tooltip: 'Export GPX',
        icon: const Icon(Icons.ios_share),
        onPressed: () async {
          final origin = shareOriginOf(buttonContext);
          try {
            final gpx = await ref
                .read(activityFilesProvider)
                .gpxFor(activity.id);
            final name = ActivityFiles.gpxFileName(activity);
            final outcome = await ref
                .read(fileExporterProvider)
                .export(
                  fileName: name,
                  bytes: utf8.encode(gpx),
                  mimeType: 'application/gpx+xml',
                  shareOrigin: origin,
                );
            if (context.mounted && outcome == ExportOutcome.saved) {
              showGotiSnackBar(context, 'Saved $name');
            }
          } on Object {
            if (context.mounted) {
              showGotiSnackBar(context, "The GPX file couldn't be created.");
            }
          }
        },
      ),
    );
  }
}

class _SyncStatus extends StatelessWidget {
  const _SyncStatus({required this.state});

  final String state;

  @override
  Widget build(BuildContext context) {
    final (icon, text, color) = switch (state) {
      'synced' => (
        Icons.cloud_done_outlined,
        'Synced to your account',
        GotiColors.success,
      ),
      'pending' => (
        Icons.cloud_upload_outlined,
        'Waiting to upload',
        GotiColors.textSecondary,
      ),
      'failed' => (
        Icons.sync_problem_outlined,
        "Upload failed — it's safe on this device",
        GotiColors.warning,
      ),
      'deleted_elsewhere' => (
        Icons.sync_problem_outlined,
        'Deleted on another device — see Settings › Sync',
        GotiColors.warning,
      ),
      _ => (
        Icons.phone_android_outlined,
        'Saved on this device only',
        GotiColors.textSecondary,
      ),
    };
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: GotiSpace.xs),
        Flexible(child: Text(text, style: GotiText.label)),
      ],
    );
  }
}

class _GpsQuality extends StatelessWidget {
  const _GpsQuality({required this.activity});

  final LocalActivity activity;

  @override
  Widget build(BuildContext context) {
    final p50 = activity.accuracyP50M;
    final p95 = activity.accuracyP95M;
    final total = activity.acceptedPoints + activity.rejectedPoints;
    return GotiCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader('GPS quality'),
          const SizedBox(height: GotiSpace.sm),
          Text(
            '${activity.acceptedPoints} of $total location fixes used'
            '${activity.rejectedPoints > 0 ? ' (${activity.rejectedPoints} filtered as inaccurate or impossible)' : ''}.',
            style: GotiText.body,
          ),
          if (p50 != null && p95 != null)
            Text(
              'Typical accuracy ±${p50.round()} m; 95% of fixes within '
              '±${p95.round()} m.',
              style: GotiText.bodySecondary,
            ),
          if (activity.interruptions > 0)
            Text(
              'Signal was lost ${activity.interruptions} '
              '${activity.interruptions == 1 ? 'time' : 'times'} '
              '(longest ${activity.longestGapMs ~/ 1000} s); those stretches are straight lines.',
              style: GotiText.bodySecondary,
            ),
          const SizedBox(height: GotiSpace.xs),
          const Text(
            'Climb is estimated from GPS altitude.',
            style: GotiText.label,
          ),
        ],
      ),
    );
  }
}

class _DetailsForm extends ConsumerStatefulWidget {
  const _DetailsForm({required this.activity});

  final LocalActivity activity;

  @override
  ConsumerState<_DetailsForm> createState() => _DetailsFormState();
}

class _DetailsFormState extends ConsumerState<_DetailsForm> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.activity.title);
  late final _description = TextEditingController(
    text: widget.activity.description ?? '',
  );
  late ActivityVisibility _visibility = ActivityVisibility.fromName(
    widget.activity.visibility,
  );
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final repo = ref.read(recordingRepositoryProvider);
    final sync = ref.read(activitySyncServiceProvider);
    await repo.updateDetails(
      widget.activity.id,
      title: _title.text,
      description: _description.text,
      visibility: _visibility.name,
    );
    sync.syncPending().ignore();
    if (!mounted) return;
    setState(() => _saving = false);
    showGotiSnackBar(context, 'Saved.');
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('Details'),
          const SizedBox(height: GotiSpace.md),
          GotiTextField(
            controller: _title,
            label: 'Title',
            maxLength: 120,
            validator: (v) =>
                Validators.requiredText(v, field: 'Title') ??
                Validators.maxLength(v, 120),
          ),
          GotiTextField(
            controller: _description,
            label: 'Description (optional)',
            maxLines: 4,
            maxLength: 2000,
            validator: (v) => Validators.maxLength(v, 2000),
          ),
          const Text('Who can see it', style: GotiText.label),
          const SizedBox(height: GotiSpace.sm),
          SegmentedButton<ActivityVisibility>(
            showSelectedIcon: false,
            segments: [
              for (final v in ActivityVisibility.values)
                ButtonSegment(value: v, label: Text(v.label)),
            ],
            selected: {_visibility},
            onSelectionChanged: (s) => setState(() => _visibility = s.first),
          ),
          const SizedBox(height: GotiSpace.xs),
          Text(_visibility.description, style: GotiText.label),
          const SizedBox(height: GotiSpace.lg),
          PrimaryButton(label: 'Save', loading: _saving, onPressed: _save),
          const SizedBox(height: GotiSpace.xl),
        ],
      ),
    );
  }
}
