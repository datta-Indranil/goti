import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:goti/core/database/app_database.dart';

/// A fresh in-memory database for each test.
AppDatabase openTestDatabase() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase(NativeDatabase.memory());
}

/// Inserts a local activity with sensible defaults.
Future<void> insertActivity(
  AppDatabase db, {
  required String id,
  required DateTime start,
  String status = 'finished',
  double distanceM = 10000,
  int movingMs = 1800000,
  double elevationGainM = 50,
  DateTime? deletedAt,
}) => db
    .into(db.activities)
    .insert(
      ActivitiesCompanion.insert(
        id: id,
        title: 'Ride $id',
        status: status,
        startTime: start,
        clientUpdatedAt: start,
        distanceM: Value(distanceM),
        movingMs: Value(movingMs),
        elevationGainM: Value(elevationGainM),
        deletedAt: Value(deletedAt),
      ),
    );
