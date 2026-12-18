import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/theme.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/units/units.dart';
import '../../../gps/application/recorder_controller.dart';
import '../../../gps/data/battery_restrictions.dart';
import '../../../gps/domain/recording_state.dart';
import '../../settings/application/settings_providers.dart';
import '../../shell/adaptive_shell.dart' show platformRecordsRides;
import 'route_map.dart';

/// Live ride recorder. Big tabular numbers, a stats/map toggle and one
/// prominent orange control, with confirmations for finish and discard.
class RecordScreen extends ConsumerStatefulWidget {
  const RecordScreen({this.recordingSupported, super.key});

  /// Overrides platform detection (tests).
  final bool? recordingSupported;

  @override
  ConsumerState<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends ConsumerState<RecordScreen> {
  bool _showMap = false;

  RecorderController get _recorder => ref.read(recorderProvider.notifier);

  Future<void> _confirmFinish() async {
    final ok = await _confirm(
      title: 'Finish this ride?',
      message: 'Recording stops and your ride is saved.',
      action: 'Finish',
    );
    if (ok) await _recorder.finish();
  }

  Future<void> _confirmDiscard() async {
    final ok = await _confirm(
      title: 'Discard this ride?',
      message:
          'The recording is deleted from this device. This cannot be undone.',
      action: 'Discard',
      destructive: true,
    );
    if (ok) await _recorder.discard();
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
    bool destructive = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: destructive
                ? TextButton.styleFrom(foregroundColor: GotiColors.danger)
                : null,
            child: Text(action),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    // A saved ride opens its summary, then the recorder resets.
    ref.listen<RecorderState>(recorderProvider, (previous, next) {
      final id = next.finishedActivityId;
      if (id != null && previous?.finishedActivityId != id) {
        _recorder.acknowledgeFinished();
        context.push('/activity/$id');
      }
    });

    if (!(widget.recordingSupported ?? platformRecordsRides)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Record')),
        body: const ReadableWidth(
          child: EmptyState(
            icon: Icons.phone_android_outlined,
            title: 'Record on your phone',
            message:
                'This computer has no precise location source. Record rides '
                'with GOTI on your phone; they appear here after syncing.',
          ),
        ),
      );
    }

    final state = ref.watch(recorderProvider);
    final fmt = ref.watch(unitFormatterProvider);
    final active =
        state.phase.isActive || state.phase == RecordingState.finishing;

    return Scaffold(
      appBar: AppBar(
        title: Text(switch (state.phase) {
          RecordingState.paused => 'Paused',
          RecordingState.recording => 'Recording',
          RecordingState.finishing => 'Saving…',
          _ => 'Record',
        }),
        actions: [
          if (active)
            IconButton(
              tooltip: _showMap ? 'Show stats' : 'Show map',
              icon: Icon(_showMap ? Icons.speed : Icons.map_outlined),
              onPressed: () => setState(() => _showMap = !_showMap),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (state.issue != null) _IssueBanner(issue: state.issue!),
            if (state.recovered && state.phase == RecordingState.paused)
              const Padding(
                padding: EdgeInsets.fromLTRB(
                  GotiSpace.lg,
                  GotiSpace.sm,
                  GotiSpace.lg,
                  0,
                ),
                child: InlineBanner(
                  icon: Icons.restore,
                  message:
                      'GOTI was closed during this ride. Everything recorded '
                      'so far is safe — resume, finish or discard it.',
                ),
              ),
            if (!active) const _BatteryBanner(),
            Expanded(
              child: !active
                  ? const _ReadyView()
                  : _showMap
                  ? ref.watch(routeMapBuilderProvider)(
                      route: state.route,
                      position: state.position,
                      follow: true,
                    )
                  : _LiveStats(state: state, fmt: fmt),
            ),
            _Controls(
              state: state,
              onStart: _recorder.start,
              onPause: _recorder.pause,
              onResume: _recorder.resume,
              onFinish: _confirmFinish,
              onDiscard: _confirmDiscard,
            ),
          ],
        ),
      ),
    );
  }
}

/// Before a ride on Android: battery optimisation can stop long recordings on
/// some phones, so offer the settings screen that exempts GOTI.
class _BatteryBanner extends ConsumerStatefulWidget {
  const _BatteryBanner();

  @override
  ConsumerState<_BatteryBanner> createState() => _BatteryBannerState();
}

class _BatteryBannerState extends ConsumerState<_BatteryBanner>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the settings screen: check again.
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(batteryUnrestrictedProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(batteryUnrestrictedProvider).value != false) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        GotiSpace.lg,
        GotiSpace.sm,
        GotiSpace.lg,
        0,
      ),
      child: InlineBanner(
        icon: Icons.battery_alert_outlined,
        tone: BannerTone.warning,
        message:
            'Battery saving can stop long rides on some phones. Let GOTI run '
            'without battery restrictions.',
        actionLabel: 'Settings',
        onAction: () => ref.read(batteryRestrictionsProvider).openSettings(),
      ),
    );
  }
}

class _ReadyView extends StatelessWidget {
  const _ReadyView();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(GotiSpace.xl),
        child: ReadableWidth(
          child: Column(
            children: [
              Icon(Icons.directions_bike, size: 56, color: GotiColors.accent),
              SizedBox(height: GotiSpace.lg),
              Text('Ready to ride', style: GotiText.headline),
              SizedBox(height: GotiSpace.sm),
              Text(
                'Tap Start to record. GOTI uses your location only while a '
                'ride is being recorded, and keeps recording with the screen '
                'locked. Everything is saved on your phone first, so no '
                'internet connection is needed.',
                style: GotiText.bodySecondary,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveStats extends StatelessWidget {
  const _LiveStats({required this.state, required this.fmt});

  final RecorderState state;
  final UnitFormatter fmt;

  @override
  Widget build(BuildContext context) {
    final m = state.metrics;
    final speed = m.currentSpeedMps;
    final speedMeasure = fmt.speed(speed ?? 0);
    final distance = fmt.distance(m.distanceM);
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: GotiSpace.lg),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _GpsPill(signal: state.signal, accuracyM: state.accuracyM),
              _BigMetric(
                label: 'TIME',
                value: UnitFormatter.clockDuration(
                  Duration(milliseconds: m.elapsedMs),
                ),
                style: GotiText.metricLarge,
              ),
              const Divider(),
              _BigMetric(
                label: 'SPEED',
                value: speed == null ? '–' : speedMeasure.value,
                unit: speedMeasure.unit,
                style: GotiText.metricHero,
              ),
              const Divider(),
              _BigMetric(
                label: 'DISTANCE',
                value: distance.value,
                unit: distance.unit,
                style: GotiText.metricLarge,
              ),
              const SizedBox(height: GotiSpace.md),
              StatRow(
                children: [
                  StatTile(
                    label: 'Avg speed',
                    measure: fmt.speed(m.averageSpeedMps),
                  ),
                  StatTile(
                    label: 'Max speed',
                    measure: fmt.speed(m.maxSpeedMps),
                  ),
                  StatTile(
                    label: 'Moving time',
                    measure: Measure(
                      UnitFormatter.clockDuration(
                        Duration(milliseconds: m.movingMs),
                      ),
                      '',
                    ),
                  ),
                  StatTile(
                    label: 'Climb (est.)',
                    measure: fmt.elevation(m.elevationGainM),
                  ),
                ],
              ),
              const SizedBox(height: GotiSpace.md),
            ],
          ),
        ),
      ),
    );
  }
}

class _BigMetric extends StatelessWidget {
  const _BigMetric({
    required this.label,
    required this.value,
    required this.style,
    this.unit,
  });

  final String label;
  final String value;
  final String? unit;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label $value ${unit ?? ''}',
      excludeSemantics: true,
      child: Column(
        children: [
          Text(label, style: GotiText.overline),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: style, maxLines: 1),
          ),
          if (unit != null) Text(unit!.toUpperCase(), style: GotiText.overline),
        ],
      ),
    );
  }
}

class _GpsPill extends StatelessWidget {
  const _GpsPill({required this.signal, this.accuracyM});

  final GpsSignal signal;
  final double? accuracyM;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (signal) {
      GpsSignal.good => ('GPS good', GotiColors.success),
      GpsSignal.weak => ('GPS weak', GotiColors.warning),
      GpsSignal.searching => ('Searching for GPS…', GotiColors.textSecondary),
      GpsSignal.none => ('No GPS signal', GotiColors.textSecondary),
    };
    final accuracy = accuracyM;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: GotiSpace.md,
        vertical: GotiSpace.xs + 2,
      ),
      decoration: BoxDecoration(
        color: GotiColors.bgRaised,
        borderRadius: BorderRadius.circular(GotiRadius.pill),
        border: Border.all(color: GotiColors.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 10, color: color),
          const SizedBox(width: GotiSpace.sm),
          Text(
            accuracy == null ? label : '$label · ±${accuracy.round()} m',
            style: GotiText.label.copyWith(color: GotiColors.textPrimary),
          ),
        ],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.state,
    required this.onStart,
    required this.onPause,
    required this.onResume,
    required this.onFinish,
    required this.onDiscard,
  });

  final RecorderState state;
  final VoidCallback onStart;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onFinish;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final phase = state.phase;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        GotiSpace.lg,
        GotiSpace.md,
        GotiSpace.lg,
        GotiSpace.xl,
      ),
      child: switch (phase) {
        RecordingState.idle ||
        RecordingState.finished ||
        RecordingState.discarded => _RoundButton(
          label: 'Start',
          icon: Icons.play_arrow_rounded,
          onPressed: onStart,
        ),
        RecordingState.acquiring || RecordingState.finishing => const SizedBox(
          height: 72,
          child: Center(child: CircularProgressIndicator()),
        ),
        RecordingState.recording => _RoundButton(
          label: 'Pause',
          icon: Icons.pause_rounded,
          onPressed: onPause,
        ),
        RecordingState.paused => Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _SideButton(
              label: 'Discard',
              icon: Icons.delete_outline,
              color: GotiColors.danger,
              onPressed: onDiscard,
            ),
            _RoundButton(
              label: 'Resume',
              icon: Icons.play_arrow_rounded,
              onPressed: onResume,
            ),
            _SideButton(
              label: 'Finish',
              icon: Icons.flag_outlined,
              color: GotiColors.textPrimary,
              onPressed: onFinish,
            ),
          ],
        ),
      },
    );
  }
}

/// The prominent 72 dp orange control.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 72,
            child: FilledButton(
              onPressed: onPressed,
              style: FilledButton.styleFrom(
                shape: const CircleBorder(),
                padding: EdgeInsets.zero,
                minimumSize: const Size.square(72),
                foregroundColor: Colors.white,
              ),
              child: Icon(icon, size: 36),
            ),
          ),
          const SizedBox(height: GotiSpace.xs),
          Text(label, style: GotiText.label),
        ],
      ),
    );
  }
}

class _SideButton extends StatelessWidget {
  const _SideButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.outlined(
          tooltip: label,
          iconSize: 28,
          onPressed: onPressed,
          icon: Icon(icon, color: color),
          style: IconButton.styleFrom(
            minimumSize: const Size.square(56),
            side: const BorderSide(color: GotiColors.divider),
          ),
        ),
        const SizedBox(height: GotiSpace.xs),
        Text(label, style: GotiText.label),
      ],
    );
  }
}

class _IssueBanner extends ConsumerWidget {
  const _IssueBanner({required this.issue});

  final RecorderIssue issue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recorder = ref.read(recorderProvider.notifier);
    final (message, canOpenSettings) = switch (issue) {
      RecorderIssue.permissionDenied => (
        'GOTI needs location access to record a ride. Tap Start to be asked again.',
        false,
      ),
      RecorderIssue.permissionDeniedForever => (
        'Location access is turned off for GOTI. Allow it in Settings to record rides.',
        true,
      ),
      RecorderIssue.locationOff => (
        'Location services are off. Turn them on to record a ride.',
        true,
      ),
      RecorderIssue.unsupported => (
        'This device cannot provide a location for recording.',
        false,
      ),
      RecorderIssue.failedToStart => (
        "The recording couldn't start. Please try again.",
        false,
      ),
      RecorderIssue.saveFailed => (
        "Your ride couldn't be saved. Nothing is lost — tap Finish to try again.",
        false,
      ),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        GotiSpace.lg,
        GotiSpace.sm,
        GotiSpace.lg,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          InlineBanner(
            tone: BannerTone.warning,
            icon: Icons.location_off_outlined,
            message: message,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (canOpenSettings)
                TextButton(
                  onPressed: () => recorder.openSettingsFor(issue),
                  child: const Text('Open settings'),
                ),
              TextButton(
                onPressed: recorder.dismissIssue,
                child: const Text('Dismiss'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
