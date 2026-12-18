import 'package:flutter_test/flutter_test.dart';
import 'package:goti/features/record/presentation/record_screen.dart';
import 'package:goti/features/record/presentation/route_map.dart';
import 'package:goti/features/settings/application/settings_providers.dart';
import 'package:goti/features/settings/domain/user_preferences.dart';
import 'package:goti/gps/application/recorder_controller.dart';
import 'package:goti/gps/data/battery_restrictions.dart';
import 'package:goti/gps/domain/recording_state.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/harness.dart';

/// Recorder with a fixed state that counts commands.
class FakeRecorder extends RecorderController {
  FakeRecorder(this.initial);

  final RecorderState initial;
  final calls = <String>[];

  @override
  RecorderState build() => initial;

  @override
  Future<void> start() async => calls.add('start');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> resume() async => calls.add('resume');

  @override
  Future<String?> finish() async {
    calls.add('finish');
    return null;
  }

  @override
  Future<void> discard() async => calls.add('discard');
}

class FakeBattery implements BatteryRestrictions {
  FakeBattery({this.unrestricted = true});

  bool unrestricted;
  int opened = 0;

  @override
  Future<bool> isUnrestricted() async => unrestricted;

  @override
  Future<void> openSettings() async => opened++;
}

void main() {
  late FakeRecorder recorder;
  late FakeBattery battery;

  Future<void> pump(
    WidgetTester tester,
    RecorderState state, {
    bool supported = true,
    bool batteryUnrestricted = true,
  }) async {
    battery = FakeBattery(unrestricted: batteryUnrestricted);
    useSurface(tester, width: 420, height: 1000);
    recorder = FakeRecorder(state);
    await tester.pumpWidget(
      harness(
        RecordScreen(recordingSupported: supported),
        overrides: [
          recorderProvider.overrideWith(() => recorder),
          batteryRestrictionsProvider.overrideWithValue(battery),
          preferencesProvider.overrideWith(
            (ref) =>
                Stream.value(const UserPreferences(onboardingCompleted: true)),
          ),
          routeMapBuilderProvider.overrideWithValue(
            ({required route, position, follow = false}) =>
                const Text('map placeholder'),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('idle: explains location use and offers Start', (tester) async {
    await pump(tester, const RecorderState());
    expect(find.text('Ready to ride'), findsOneWidget);
    expect(
      find.textContaining('only while a ride is being recorded'),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    expect(recorder.calls, ['start']);
  });

  testWidgets('battery restrictions: explained before a ride, with Settings', (
    tester,
  ) async {
    await pump(tester, const RecorderState(), batteryUnrestricted: false);
    expect(
      find.textContaining('Battery saving can stop long rides'),
      findsOneWidget,
    );
    await tester.tap(find.text('Settings'));
    expect(battery.opened, 1);
  });

  testWidgets('no battery banner when unrestricted', (tester) async {
    await pump(tester, const RecorderState());
    expect(find.textContaining('Battery saving'), findsNothing);
  });

  testWidgets('no battery banner while recording', (tester) async {
    await pump(
      tester,
      const RecorderState(phase: RecordingState.recording),
      batteryUnrestricted: false,
    );
    expect(find.textContaining('Battery saving'), findsNothing);
  });

  testWidgets('recording: live numbers, GPS status and Pause', (tester) async {
    await pump(
      tester,
      const RecorderState(
        phase: RecordingState.recording,
        activityId: 'a',
        signal: GpsSignal.good,
        accuracyM: 4,
        metrics: LiveMetrics(
          distanceM: 6100,
          movingMs: 3795000,
          elapsedMs: 3795000,
          currentSpeedMps: 2.69,
          maxSpeedMps: 9,
        ),
      ),
    );
    expect(find.text('1:03:15'), findsWidgets); // elapsed (and moving) time
    expect(find.text('9.7'), findsOneWidget); // 2.69 m/s in km/h
    expect(find.text('6.10'), findsOneWidget);
    expect(find.text('GPS good · ±4 m'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.pause_rounded));
    expect(recorder.calls, ['pause']);

    await tester.tap(find.byTooltip('Show map'));
    await tester.pumpAndSettle();
    expect(find.text('map placeholder'), findsOneWidget);
  });

  testWidgets('paused: finish asks for confirmation', (tester) async {
    await pump(
      tester,
      const RecorderState(phase: RecordingState.paused, activityId: 'a'),
    );
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget); // Resume
    await tester.tap(find.byTooltip('Finish'));
    await tester.pumpAndSettle();
    expect(find.text('Finish this ride?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Finish'));
    await tester.pumpAndSettle();
    expect(recorder.calls, ['finish']);
  });

  testWidgets('paused: discard can be cancelled', (tester) async {
    await pump(
      tester,
      const RecorderState(phase: RecordingState.paused, activityId: 'a'),
    );
    await tester.tap(find.byTooltip('Discard'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(recorder.calls, isEmpty);
  });

  testWidgets('a permanently denied permission links to Settings', (
    tester,
  ) async {
    await pump(
      tester,
      const RecorderState(issue: RecorderIssue.permissionDeniedForever),
    );
    expect(find.textContaining('Allow it in Settings'), findsOneWidget);
    expect(find.text('Open settings'), findsOneWidget);
  });

  testWidgets('desktop without GPS explains where to record', (tester) async {
    await pump(tester, const RecorderState(), supported: false);
    expect(find.text('Record on your phone'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
  });
}
