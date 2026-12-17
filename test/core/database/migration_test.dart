import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/database/app_database.dart';

import 'generated/schema.dart';
import 'generated/schema_v2.dart' as v2;

/// Upgrades are checked against schema snapshots in drift_schemas/ (dumped
/// with `dart run drift_dev schema dump`). Add a snapshot for every new
/// schema version and extend these tests.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  test('upgrading v2 → v3 produces exactly the v3 schema', () async {
    final connection = await verifier.startAt(2);
    final db = AppDatabase(connection);
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 3);
  });

  test('upgrading v3 → v4 produces exactly the v4 schema', () async {
    final connection = await verifier.startAt(3);
    final db = AppDatabase(connection);
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 4);
  });

  test('upgrading v2 straight to v4 works too', () async {
    final connection = await verifier.startAt(2);
    final db = AppDatabase(connection);
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 4);
  });

  test('upgrading v4 → v5 produces exactly the v5 schema', () async {
    final connection = await verifier.startAt(4);
    final db = AppDatabase(connection);
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 5);
  });

  test('upgrading v2 straight to v5 works too', () async {
    final connection = await verifier.startAt(2);
    final db = AppDatabase(connection);
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 5);
  });

  test('v2 → v3 keeps existing rides and their points', () async {
    final schema = await verifier.schemaAt(2);
    final old = v2.DatabaseAtV2(schema.newConnection());
    final start = DateTime.utc(2026, 12, 1, 7).millisecondsSinceEpoch ~/ 1000;
    await old
        .into(old.activities)
        .insert(
          v2.ActivitiesCompanion.insert(
            id: 'ride-1',
            title: 'Morning ride',
            status: 'finished',
            startTime: start,
            clientUpdatedAt: start,
            distanceM: const Value(12345),
          ),
        );
    await old
        .into(old.processedPoints)
        .insert(
          v2.ProcessedPointsCompanion.insert(
            activityId: 'ride-1',
            seq: 0,
            timestampMs: start * 1000,
            latitude: 23.78,
            longitude: 90.41,
            status: 'accepted',
            segment: 0,
            distanceM: 0,
          ),
        );
    await old.close();

    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);
    final ride = await db.select(db.activities).getSingle();
    expect(ride.title, 'Morning ride');
    expect(ride.distanceM, 12345);
    expect(ride.pointsState, 'local');
    expect(ride.bestEffortsVersion, isNull, reason: 'computed on demand');
    expect(await db.select(db.processedPoints).get(), hasLength(1));
    expect(await db.select(db.goals).get(), isEmpty);
  });
}
