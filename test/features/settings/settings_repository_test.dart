import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/core/domain/activity_visibility.dart';
import 'package:goti/core/units/units.dart';
import 'package:goti/features/settings/data/settings_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late SettingsRepository repo;

  setUp(() {
    db = openTestDatabase();
    repo = SettingsRepository(db, null); // no backend configured
  });
  tearDown(() => db.close());

  test('defaults are privacy-first', () async {
    final p = await repo.read();
    expect(p.onboardingCompleted, isFalse);
    expect(p.defaultVisibility, ActivityVisibility.followers);
    expect(p.hideStartEnd, isTrue);
    expect(p.needsSync, isFalse);
  });

  test('completing onboarding stores the unit and queues a sync', () async {
    await repo.completeOnboarding(DistanceUnit.imperial);
    final p = await repo.read();
    expect(p.onboardingCompleted, isTrue);
    expect(p.distanceUnit, DistanceUnit.imperial);
    expect(p.needsSync, isTrue);
  });

  test('updates are saved locally even with no server', () async {
    final current = await repo.read();
    await repo.update(
      current.copyWith(
        defaultVisibility: ActivityVisibility.private,
        startEndTrimM: 500,
      ),
      userId: 'user-1',
    );
    final p = await repo.read();
    expect(p.defaultVisibility, ActivityVisibility.private);
    expect(p.startEndTrimM, 500);
    expect(p.needsSync, isTrue, reason: 'kept until the server confirms');
    expect(await repo.pushIfNeeded('user-1'), isFalse);
  });

  test('watch emits changes', () async {
    expect((await repo.watch().first).guestMode, isFalse);
    final turnedOn = repo
        .watch()
        .firstWhere((p) => p.guestMode)
        .timeout(const Duration(seconds: 5));
    await repo.setGuestMode(true);
    expect((await turnedOn).guestMode, isTrue);
  });

  test('server JSON uses the database column names', () async {
    final json = (await repo.read()).toServerJson();
    expect(
      json.keys,
      containsAll(<String>[
        'distance_unit',
        'default_activity_visibility',
        'hide_start_end',
        'start_end_trim_m',
        'auto_accept_followers',
      ]),
    );
    expect(json['default_activity_visibility'], 'followers');
  });
}
