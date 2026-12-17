import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../community/application/community_providers.dart';
import '../../../community/domain/community_models.dart';
import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../routing/domain/route_models.dart' show GeoPoint;
import '../../explore/application/explore_providers.dart';
import '../../explore/presentation/explore_screen.dart' show MyLocationButton;
import '../../explore/presentation/goti_map.dart';
import '../../settings/application/settings_providers.dart';
import 'community_widgets.dart';

/// Points on a circle of [radiusM] around [center], for drawing a zone.
List<GeoPoint> circleAround(GeoPoint center, double radiusM, {int steps = 48}) {
  const earth = 6371008.8;
  final dLat = radiusM / earth * 180 / math.pi;
  final k = math.cos(center.lat * math.pi / 180).abs().clamp(0.01, 1.0);
  return [
    for (var i = 0; i <= steps; i++)
      GeoPoint(
        center.lat + dLat * math.cos(2 * math.pi * i / steps),
        center.lon + dLat / k * math.sin(2 * math.pi * i / steps),
      ),
  ];
}

/// Banner for the shared-map rebuild after a privacy change.
class RebuildBanner extends ConsumerWidget {
  const RebuildBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sharedRoutesRebuilderProvider);
    final left = s.remaining ?? 0;
    if (s.running) {
      return InlineBanner(
        icon: Icons.sync,
        message:
            'Updating the maps others see of your rides… $left left. '
            'They stay hidden until updated.',
      );
    }
    if (s.error != null || left > 0) {
      return InlineBanner(
        icon: Icons.sync_problem_outlined,
        tone: BannerTone.warning,
        message:
            "$left of your rides don't show a map to others until their "
            'shared map is updated.',
        actionLabel: 'Update now',
        onAction: () => ref.read(sharedRoutesRebuilderProvider.notifier).run(),
      );
    }
    return const SizedBox.shrink();
  }
}

class PrivacyZonesScreen extends ConsumerStatefulWidget {
  const PrivacyZonesScreen({super.key});

  @override
  ConsumerState<PrivacyZonesScreen> createState() => _PrivacyZonesScreenState();
}

class _PrivacyZonesScreenState extends ConsumerState<PrivacyZonesScreen> {
  GeoPoint? _center;
  double _radius = PrivacyZone.defaultRadiusM.toDouble();
  final _label = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Finish any rebuild left over from an earlier change.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(sharedRoutesRebuilderProvider.notifier).run();
    });
  }

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final c = _center;
    if (c == null) return;
    setState(() => _saving = true);
    final failure = await ref
        .read(privacyZonesProvider.notifier)
        .add(
          PrivacyZone(
            latitude: c.lat,
            longitude: c.lon,
            radiusM: _radius.round(),
            label: _label.text,
          ),
        );
    if (!mounted) return;
    setState(() => _saving = false);
    if (failure != null) {
      showFailure(context, failure);
      return;
    }
    setState(() {
      _center = null;
      _label.clear();
    });
    showGotiSnackBar(context, 'Zone added. Updating your shared maps.');
  }

  Future<void> _delete(PrivacyZone z) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this zone?'),
        content: const Text(
          'Parts of your rides inside it will be shown to the people who can '
          'see those rides again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final failure = await ref.read(privacyZonesProvider.notifier).delete(z);
    if (mounted) showFailure(context, failure);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(communityRemoteProvider) == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Privacy zones')),
        body: const CommunityUnavailable(),
      );
    }
    final zones = ref.watch(privacyZonesProvider);
    final prefs = ref.watch(preferencesProvider).value;
    final location = ref.watch(myLocationProvider);
    final list = zones.value ?? const <PrivacyZone>[];
    final circles = [
      for (final z in list)
        circleAround(GeoPoint(z.latitude, z.longitude), z.radiusM.toDouble()),
    ];
    final candidate = _center == null ? null : circleAround(_center!, _radius);

    return Scaffold(
      appBar: AppBar(title: const Text('Privacy zones')),
      body: ListView(
        padding: const EdgeInsets.all(GotiSpace.lg),
        children: [
          ReadableWidth(
            maxWidth: 720,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Parts of your rides inside a zone are cut out of the map '
                  'other people see, on old rides as well as new ones. Your '
                  'own ride history on your devices keeps everything.',
                  style: GotiText.bodySecondary,
                ),
                if (prefs != null) ...[
                  const SizedBox(height: GotiSpace.sm),
                  Text(
                    prefs.hideStartEnd
                        ? 'Also hidden: the first and last '
                              '${prefs.startEndTrimM} m of every ride '
                              '(Settings › Privacy).'
                        : 'Start and finish trimming is off (Settings › '
                              'Privacy).',
                    style: GotiText.label,
                  ),
                ],
                const SizedBox(height: GotiSpace.md),
                const RebuildBanner(),
                const SizedBox(height: GotiSpace.md),
                ClipRRect(
                  borderRadius: BorderRadius.circular(GotiRadius.lg),
                  child: SizedBox(
                    height: 320,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ref.watch(mapBuilderProvider)(
                            MapSpec(
                              lines: [...circles, ?candidate],
                              markers: [
                                if (_center != null)
                                  MapMarker(_center!, MarkerKind.via),
                              ],
                              myLocation: location.locations,
                              onTap: (p) => setState(() => _center = p),
                              fitTo: [
                                for (final c in circles) ...c,
                                ...?candidate,
                              ],
                              semanticLabel:
                                  'Map of your privacy zones. Tap to place a '
                                  'new zone.',
                            ),
                          ),
                        ),
                        const Positioned(
                          right: GotiSpace.md,
                          bottom: GotiSpace.xl,
                          child: MyLocationButton(),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: GotiSpace.sm),
                Text(
                  _center == null
                      ? 'Tap the map where a zone should be, such as home or '
                            'work.'
                      : 'New zone at ${_center!.lat.toStringAsFixed(5)}, '
                            '${_center!.lon.toStringAsFixed(5)}',
                  style: GotiText.label,
                ),
                if (_center != null) ...[
                  const SizedBox(height: GotiSpace.md),
                  TextField(
                    controller: _label,
                    maxLength: 60,
                    decoration: const InputDecoration(
                      labelText: 'Name (only you see it)',
                      hintText: 'Home',
                    ),
                  ),
                  Text('Radius: ${_radius.round()} m', style: GotiText.body),
                  Slider(
                    value: _radius,
                    min: PrivacyZone.minRadiusM.toDouble(),
                    max: PrivacyZone.maxRadiusM.toDouble(),
                    divisions:
                        (PrivacyZone.maxRadiusM - PrivacyZone.minRadiusM) ~/ 50,
                    label: '${_radius.round()} m',
                    onChanged: (v) => setState(() => _radius = v),
                  ),
                  Row(
                    children: [
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => setState(() => _center = null),
                        child: const Text('Cancel'),
                      ),
                      const Spacer(),
                      PrimaryButton(
                        label: 'Add zone',
                        expand: false,
                        loading: _saving,
                        onPressed: _saving ? null : _add,
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: GotiSpace.lg),
                const SectionHeader('Your zones'),
                const SizedBox(height: GotiSpace.sm),
                switch (zones) {
                  AsyncData(value: final l) when l.isEmpty => const Text(
                    'No privacy zones yet.',
                    style: GotiText.bodySecondary,
                  ),
                  AsyncData(value: final l) => Card(
                    child: Column(
                      children: [
                        for (final z in l)
                          ListTile(
                            leading: const Icon(
                              Icons.shield_outlined,
                              color: GotiColors.accent,
                            ),
                            title: Text(
                              z.label.isEmpty ? 'Unnamed zone' : z.label,
                            ),
                            subtitle: Text('${z.radiusM} m radius'),
                            trailing: IconButton(
                              tooltip: 'Remove zone',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _delete(z),
                            ),
                          ),
                      ],
                    ),
                  ),
                  AsyncError(:final error) => EmptyState(
                    icon: Icons.cloud_off_outlined,
                    title: "Couldn't load your zones",
                    message: describeError(error),
                    action: SecondaryButton(
                      label: 'Try again',
                      onPressed: () => ref.invalidate(privacyZonesProvider),
                    ),
                  ),
                  _ => const Center(child: CircularProgressIndicator()),
                },
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class BlockedPeopleScreen extends ConsumerWidget {
  const BlockedPeopleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(communityRemoteProvider) == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Blocked people')),
        body: const CommunityUnavailable(),
      );
    }
    final blocked = ref.watch(blockedUsersProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Blocked people')),
      body: switch (blocked) {
        AsyncData(value: final people) when people.isEmpty => const Center(
          child: Padding(
            padding: EdgeInsets.all(GotiSpace.lg),
            child: EmptyState(
              icon: Icons.block,
              title: "You haven't blocked anyone",
              message:
                  'Block someone from their profile. Neither of you will see '
                  "the other's profile, rides or comments.",
            ),
          ),
        ),
        AsyncData(value: final people) => ListView(
          children: [
            for (final p in people)
              ListTile(
                leading: PersonAvatar(person: p),
                title: Text(p.label),
                subtitle: p.username == null ? null : Text('@${p.username}'),
                trailing: OutlinedButton(
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text('Unblock ${p.label}?'),
                        content: const Text(
                          'You will see each other again. Follows removed by '
                          'the block are not restored.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('Unblock'),
                          ),
                        ],
                      ),
                    );
                    if (ok != true) return;
                    final f = await ref
                        .read(peopleActionsProvider)
                        .unblock(p.id);
                    if (context.mounted) showFailure(context, f);
                  },
                  child: const Text('Unblock'),
                ),
              ),
          ],
        ),
        AsyncError(:final error) => Center(
          child: EmptyState(
            icon: Icons.cloud_off_outlined,
            title: "Couldn't load the list",
            message: describeError(error),
            action: SecondaryButton(
              label: 'Try again',
              onPressed: () => ref.invalidate(blockedUsersProvider),
            ),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
