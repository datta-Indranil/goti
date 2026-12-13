import 'dart:convert';
import 'dart:ui' show Rect;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:goti/core/database/app_database.dart';
import 'package:goti/core/design/theme.dart';
import 'package:goti/core/providers.dart';
import 'package:goti/features/auth/application/auth_providers.dart';
import 'package:goti/features/data/data/account_repository.dart';
import 'package:goti/features/data/presentation/account_deletion.dart';
import 'package:goti/features/data/presentation/data_screen.dart';
import 'package:goti/features/settings/application/settings_providers.dart';
import 'package:goti/features/settings/domain/user_preferences.dart';
import 'package:goti/files/activity_files.dart';
import 'package:goti/files/file_exporter.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fixture_rides.dart';
import '../../helpers/harness.dart';
import '../../helpers/test_database.dart';

class FakeExporter implements FileExporter {
  final exported = <String, List<int>>{};
  PickedText? toPick;

  @override
  Future<ExportOutcome> export({
    required String fileName,
    required List<int> bytes,
    required String mimeType,
    Rect? shareOrigin,
  }) async {
    exported[fileName] = bytes;
    return ExportOutcome.saved;
  }

  @override
  Future<PickedText?> pickGpx() async => toPick;
}

class FakeAccountRepository extends AccountRepository {
  FakeAccountRepository(AppDatabase db) : super(db, null);

  bool serverFails = false;
  final calls = <String>[];

  @override
  Future<void> deleteServerAccount() async {
    calls.add('server');
    if (serverFails) {
      throw const AccountDeletionException('offline, nothing was removed');
    }
  }

  @override
  Future<void> handleLocalData(String userId, LocalDataChoice choice) async {
    calls.add('local:${choice.name}');
    await super.handleLocalData(userId, choice);
  }
}

final now = DateTime(2026, 12, 13, 12);

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  late AppDatabase db;
  late FakeExporter exporter;
  setUp(() {
    db = openTestDatabase();
    exporter = FakeExporter();
  });
  tearDown(() => db.close());

  Widget app({String? userId, AccountRepository? accounts}) {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const DataScreen()),
        GoRoute(
          path: '/activity/:id',
          builder: (_, s) => Text('opened ${s.pathParameters['id']}'),
        ),
      ],
    );
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        currentUserIdProvider.overrideWithValue(userId),
        fileExporterProvider.overrideWithValue(exporter),
        preferencesProvider.overrideWith(
          (ref) =>
              Stream.value(const UserPreferences(onboardingCompleted: true)),
        ),
        if (accounts != null)
          accountRepositoryProvider.overrideWithValue(accounts),
      ],
      child: MaterialApp.router(
        theme: buildGotiTheme(),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: router,
      ),
    );
  }

  testWidgets('exports CSV and the full archive through the exporter', (
    tester,
  ) async {
    useSurface(tester, width: 420, height: 1600);
    await tester.runAsync(
      () => insertActivity(db, id: 'a', start: DateTime.utc(2026, 12, 1, 7)),
    );
    await tester.pumpWidget(app());
    await settle(tester);

    await tester.tap(find.text('Activities as CSV'));
    await settle(tester);
    final csv = utf8.decode(
      exporter.exported['goti-activities-2026-12-13.csv']!,
    );
    expect(csv, startsWith('id,title,'));
    expect(find.text('Saved goti-activities-2026-12-13.csv'), findsOneWidget);

    await tester.tap(find.text('Everything (.zip)'));
    await settle(tester);
    final zip = exporter.exported['goti-export-2026-12-13.zip']!;
    expect(zip.sublist(0, 2), [0x50, 0x4B], reason: 'zip magic "PK"');
    await finish(tester);
  });

  testWidgets('imports a GPX ride and opens it', (tester) async {
    useSurface(tester, width: 420, height: 1600);
    // A real GPX produced by GOTI's own exporter from a fixture ride.
    final source = openTestDatabase();
    addTearDown(source.close);
    final gpx = (await tester.runAsync(() async {
      await FixtureRide.load('hilly').recordInto(
        source,
        id: 'src',
        start: DateTime.utc(2026, 12, 1, 7),
        title: 'From another phone',
      );
      return ActivityFiles(source).gpxFor('src');
    }))!;
    exporter.toPick = PickedText('ride.gpx', gpx);

    await tester.pumpWidget(app());
    await settle(tester);
    await tester.tap(find.text('Import a GPX ride'));
    await settle(tester);

    final imported = await tester.runAsync(
      () => db.select(db.activities).getSingle(),
    );
    expect(imported!.title, 'From another phone');
    expect(imported.source, 'imported_gpx');
    expect(find.text('opened ${imported.id}'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('an invalid file is explained and nothing is saved', (
    tester,
  ) async {
    useSurface(tester, width: 420, height: 1600);
    exporter.toPick = const PickedText('route.gpx', '<gpx><rte/></gpx>');
    await tester.pumpWidget(app());
    await settle(tester);
    await tester.tap(find.text('Import a GPX ride'));
    await settle(tester);
    expect(find.text("This file can't be imported"), findsOneWidget);
    expect(find.textContaining('planned route'), findsOneWidget);
    expect(
      await tester.runAsync(() => db.select(db.activities).get()),
      isEmpty,
    );
    await tester.tap(find.text('OK'));
    await finish(tester);
  });

  group('account deletion', () {
    Future<void> seedAccount() async {
      await insertActivity(db, id: 'mine', start: DateTime.utc(2026, 12, 1));
      await (db.update(db.activities)..where((t) => t.id.equals('mine'))).write(
        const ActivitiesCompanion(
          userId: Value('u1'),
          syncState: Value('synced'),
        ),
      );
    }

    Future<void> confirmDeletion(
      WidgetTester tester, {
      required bool erase,
    }) async {
      await tester.tap(find.text('Delete account'));
      await settle(tester);
      if (erase) await tester.tap(find.text('Erase them from this device too'));
      final button = find.widgetWithText(TextButton, 'Delete account');
      expect(
        tester.widget<TextButton>(button).onPressed,
        isNull,
        reason: 'disabled until DELETE is typed',
      );
      await tester.enterText(find.byType(TextField), 'delete');
      await tester.pump();
      await tester.tap(button);
      await settle(tester);
    }

    testWidgets('a server failure changes nothing on the device', (
      tester,
    ) async {
      useSurface(tester, width: 420, height: 1600);
      await tester.runAsync(seedAccount);
      final accounts = FakeAccountRepository(db)..serverFails = true;
      await tester.pumpWidget(app(userId: 'u1', accounts: accounts));
      await settle(tester);
      await confirmDeletion(tester, erase: true);

      expect(accounts.calls, ['server']);
      expect(find.text('Account not deleted'), findsOneWidget);
      final rows = await tester.runAsync(() => db.select(db.activities).get());
      expect(rows!.single.userId, 'u1');
      await tester.tap(find.text('OK'));
      await finish(tester);
    });

    testWidgets('after the server confirms, "erase" removes local rides', (
      tester,
    ) async {
      useSurface(tester, width: 420, height: 1600);
      await tester.runAsync(seedAccount);
      final accounts = FakeAccountRepository(db);
      await tester.pumpWidget(app(userId: 'u1', accounts: accounts));
      await settle(tester);
      await confirmDeletion(tester, erase: true);

      expect(accounts.calls, ['server', 'local:erase']);
      expect(
        await tester.runAsync(() => db.select(db.activities).get()),
        isEmpty,
      );
      await finish(tester);
    });
  });

  group('AccountRepository local data', () {
    test(
      '"keep" turns account rides into device rides and drops their jobs',
      () async {
        await insertActivity(db, id: 'a', start: DateTime.utc(2026, 12, 1));
        await insertActivity(
          db,
          id: 'remote',
          start: DateTime.utc(2026, 12, 2),
        );
        await insertActivity(db, id: 'other', start: DateTime.utc(2026, 12, 3));
        await db
            .update(db.activities)
            .write(
              const ActivitiesCompanion(
                userId: Value('u1'),
                syncState: Value('pending'),
              ),
            );
        await (db.update(db.activities)..where((t) => t.id.equals('remote')))
            .write(const ActivitiesCompanion(pointsState: Value('remote')));
        await (db.update(db.activities)..where((t) => t.id.equals('other')))
            .write(const ActivitiesCompanion(userId: Value('u2')));
        await db
            .into(db.syncQueue)
            .insert(
              SyncQueueCompanion.insert(
                entityType: 'activity',
                entityId: 'a',
                operation: 'upload',
                nextAttemptAt: DateTime.utc(2026),
              ),
            );
        await AccountRepository(
          db,
          null,
        ).handleLocalData('u1', LocalDataChoice.keep);

        final rows = {
          for (final a in await db.select(db.activities).get()) a.id: a,
        };
        expect(
          rows.keys,
          unorderedEquals(['a', 'other']),
          reason: 'a server-only ride has no local track to keep',
        );
        expect(rows['a']!.userId, isNull);
        expect(rows['a']!.syncState, 'local_only');
        expect(rows['other']!.userId, 'u2', reason: 'other accounts untouched');
        expect(await db.select(db.syncQueue).get(), isEmpty);
      },
    );

    test('without a server configured, deletion is refused', () async {
      await expectLater(
        AccountRepository(db, null).deleteServerAccount(),
        throwsA(isA<AccountDeletionException>()),
      );
    });

    test('guests can erase their device rides', () async {
      await insertActivity(db, id: 'g', start: DateTime.utc(2026, 12, 1));
      await insertActivity(db, id: 'u', start: DateTime.utc(2026, 12, 1));
      await (db.update(db.activities)..where((t) => t.id.equals('u'))).write(
        const ActivitiesCompanion(userId: Value('u1')),
      );
      expect(await AccountRepository(db, null).eraseGuestData(), 1);
      expect((await db.select(db.activities).get()).single.id, 'u');
    });
  });
}
