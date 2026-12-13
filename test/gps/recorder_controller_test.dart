import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/features/auth/application/auth_providers.dart';
import 'package:goti/features/settings/application/settings_providers.dart';
import 'package:goti/features/settings/domain/user_preferences.dart';
import 'package:goti/gps/application/recorder_controller.dart';
import 'package:goti/gps/data/location_source.dart';
import 'package:goti/gps/data/recording_repository.dart';
import 'package:goti/gps/domain/location_sample.dart';
import 'package:goti/gps/domain/recording_state.dart';

import '../helpers/fake_location_source.dart';
import '../helpers/test_database.dart';

const t0 = 1765000000000;

Future<void> settle([int rounds = 3]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late AppDatabase db;
  late FakeLocationSource source;
  late DateTime now;

  setUp(() {
    db = openTestDatabase();
    source = FakeLocationSource();
    now = DateTime.fromMillisecondsSinceEpoch(t0, isUtc: true);
  });
  tearDown(() => db.close());

  ProviderContainer makeContainer({String? userId = 'user-1'}) {
    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        locationSourceProvider.overrideWithValue(source),
        clockProvider.overrideWithValue(() => now),
        recorderTickerEnabledProvider.overrideWithValue(false),
        currentUserIdProvider.overrideWithValue(userId),
        preferencesProvider.overrideWith(
          (ref) =>
              Stream.value(const UserPreferences(onboardingCompleted: true)),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> ride(int fromIndex, int toIndex) async {
    for (var i = fromIndex; i <= toIndex; i++) {
      now = DateTime.fromMillisecondsSinceEpoch(
        t0 + i * 1000 + 200,
        isUtc: true,
      );
      source.emit(fixAt(t0, i));
      await settle(1);
    }
  }

  test('start → ride → pause → resume → finish saves the ride', () async {
    final c = makeContainer();
    final recorder = c.read(recorderProvider.notifier);
    await settle();

    await recorder.start();
    expect(c.read(recorderProvider).phase, RecordingState.recording);
    expect(source.listens, 1);

    await ride(0, 20);
    final live = c.read(recorderProvider);
    expect(live.metrics.distanceM, closeTo(100, 1e-6));
    expect(live.signal, GpsSignal.good);
    expect(live.route, isNotEmpty);

    await recorder.pause();
    expect(c.read(recorderProvider).phase, RecordingState.paused);
    await recorder.resume();
    await ride(21, 30);

    final id = await recorder.finish();
    expect(id, isNotNull);
    expect(c.read(recorderProvider).finishedActivityId, id);

    final saved = await db.select(db.activities).getSingle();
    expect(saved.status, 'finished');
    expect(saved.distanceM, closeTo(145, 1e-6)); // 20 + 9 steps of 5 m
    expect(saved.acceptedPoints, 31);
    expect(await db.select(db.processedPoints).get(), hasLength(31));
    expect(await db.select(db.rawLocationSamples).get(), hasLength(31));
    final events = await db.select(db.recordingEvents).get();
    expect(events.map((e) => e.kind), ['pause', 'resume']);
    expect((await db.select(db.syncQueue).getSingle()).operation, 'upload');

    recorder.acknowledgeFinished();
    expect(c.read(recorderProvider).phase, RecordingState.idle);
  });

  test('a denied permission explains itself and records nothing', () async {
    source.access = LocationAccess.deniedForever;
    final c = makeContainer();
    final recorder = c.read(recorderProvider.notifier);
    await settle();
    await recorder.start();
    final s = c.read(recorderProvider);
    expect(s.phase, RecordingState.idle);
    expect(s.issue, RecorderIssue.permissionDeniedForever);
    expect(await db.select(db.activities).get(), isEmpty);
    await recorder.openSettingsFor(s.issue!);
    expect(source.settingsOpened, 1);
  });

  test('discard deletes the recording', () async {
    final c = makeContainer();
    final recorder = c.read(recorderProvider.notifier);
    await settle();
    await recorder.start();
    await ride(0, 5);
    await recorder.pause();
    await recorder.discard();
    expect(c.read(recorderProvider).phase, RecordingState.idle);
    expect(await db.select(db.activities).get(), isEmpty);
    expect(await db.select(db.rawLocationSamples).get(), isEmpty);
  });

  test('a ride interrupted by a crash is restored as paused', () async {
    // Simulate a previous app run that died mid-ride.
    final repo = RecordingRepository(db, clock: () => now);
    await repo.createActivity(
      id: 'crashed',
      userId: 'user-1',
      title: 'Morning ride',
      start: now,
      visibility: 'followers',
    );
    await repo.appendSamples('crashed', [
      for (var i = 0; i < 10; i++)
        LocationSample(
          seq: i,
          timestampMs: fixAt(t0, i).timestampMs,
          latitude: fixAt(t0, i).latitude,
          longitude: startLon,
          horizontalAccuracy: 5,
          speed: 5,
          speedAccuracy: 0.3,
          receivedAtMs: fixAt(t0, i).timestampMs + 100,
        ),
    ]);
    now = now.add(const Duration(minutes: 3));

    final c = makeContainer();
    c.read(recorderProvider);
    for (var i = 0; i < 50 && !c.read(recorderProvider).recovered; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final s = c.read(recorderProvider);
    expect(s.recovered, isTrue);
    expect(s.phase, RecordingState.paused);
    expect(s.activityId, 'crashed');
    expect(s.metrics.distanceM, closeTo(45, 1e-6));
    final events = await db.select(db.recordingEvents).get();
    expect(events.single.kind, 'pause');
    expect(events.single.beforeSeq, 10);

    // Resuming restarts the location stream and continues the same ride.
    await c.read(recorderProvider.notifier).resume();
    expect(source.listens, 1);
    expect(c.read(recorderProvider).phase, RecordingState.recording);
  });

  test('default titles follow the time of day', () {
    expect(defaultActivityTitle(DateTime(2026, 12, 13, 7)), 'Morning ride');
    expect(defaultActivityTitle(DateTime(2026, 12, 13, 13)), 'Afternoon ride');
    expect(defaultActivityTitle(DateTime(2026, 12, 13, 18)), 'Evening ride');
    expect(defaultActivityTitle(DateTime(2026, 12, 13, 23)), 'Night ride');
  });
}
