import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// Single-row table with device-level preferences and app state.
@DataClassName('LocalSettingsRow')
class LocalSettings extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  BoolColumn get onboardingCompleted =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get guestMode => boolean().withDefault(const Constant(false))();
  TextColumn get distanceUnit => text().withDefault(const Constant('metric'))();
  TextColumn get defaultVisibility =>
      text().withDefault(const Constant('followers'))();
  BoolColumn get hideStartEnd => boolean().withDefault(const Constant(true))();
  IntColumn get startEndTrimM => integer().withDefault(const Constant(200))();
  BoolColumn get autoAcceptFollowers =>
      boolean().withDefault(const Constant(true))();

  /// Set when settings changed while offline (or signed out) and must be
  /// pushed to the server at the next opportunity.
  BoolColumn get settingsNeedSync =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

/// Last known copy of a profile so the Profile tab works offline.
@DataClassName('CachedProfileRow')
class CachedProfiles extends Table {
  TextColumn get id => text()();
  TextColumn get username => text().nullable()();
  TextColumn get displayName => text().withDefault(const Constant(''))();
  TextColumn get bio => text().nullable()();
  TextColumn get city => text().nullable()();
  TextColumn get avatarPath => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Local activity records, written by the recorder. Times are stored as UTC.
@DataClassName('LocalActivity')
@TableIndex(name: 'activities_start_time_idx', columns: {#startTime})
class Activities extends Table {
  TextColumn get id => text()();

  /// Null for activities recorded in guest mode.
  TextColumn get userId => text().nullable()();
  TextColumn get title => text().withLength(min: 1, max: 120)();
  TextColumn get description => text().nullable()();
  TextColumn get activityType => text().withDefault(const Constant('ride'))();

  /// recording | paused | finished
  TextColumn get status => text()();
  DateTimeColumn get startTime => dateTime()();
  DateTimeColumn get endTime => dateTime().nullable()();
  IntColumn get elapsedMs => integer().withDefault(const Constant(0))();
  IntColumn get movingMs => integer().withDefault(const Constant(0))();
  RealColumn get distanceM => real().withDefault(const Constant(0))();
  RealColumn get averageSpeedMps => real().withDefault(const Constant(0))();
  RealColumn get maxSpeedMps => real().withDefault(const Constant(0))();
  RealColumn get elevationGainM => real().withDefault(const Constant(0))();
  IntColumn get caloriesEstimate => integer().nullable()();
  TextColumn get visibility =>
      text().withDefault(const Constant('followers'))();
  TextColumn get source => text().withDefault(const Constant('recorded'))();

  /// local_only (guest) | pending | synced | failed
  TextColumn get syncState =>
      text().withDefault(const Constant('local_only'))();
  DateTimeColumn get clientUpdatedAt => dateTime()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  // --- schema v2: recording results and GPS quality ---------------------------
  RealColumn get elevationLossM => real().withDefault(const Constant(0))();
  IntColumn get gpsConfigVersion => integer().nullable()();
  IntColumn get acceptedPoints => integer().withDefault(const Constant(0))();
  IntColumn get rejectedPoints => integer().withDefault(const Constant(0))();
  RealColumn get accuracyP50M => real().nullable()();
  RealColumn get accuracyP95M => real().nullable()();
  IntColumn get interruptions => integer().withDefault(const Constant(0))();
  IntColumn get longestGapMs => integer().withDefault(const Constant(0))();
  DateTimeColumn get syncedAt => dateTime().nullable()();

  // --- schema v3: records and rides from other devices -----------------------
  /// Version of the best-efforts algorithm the stored [BestEfforts] rows were
  /// computed with; null when they have not been computed yet.
  IntColumn get bestEffortsVersion => integer().nullable()();

  /// local (recorded or imported here) | remote (pulled from the server, track
  /// not downloaded yet) | downloaded (track fetched from the server).
  TextColumn get pointsState => text().withDefault(const Constant('local'))();

  /// Server `updated_at` of the last version pulled or pushed.
  DateTimeColumn get remoteUpdatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Fastest time over each standard distance within one activity (schema v3).
@DataClassName('BestEffortRow')
class BestEfforts extends Table {
  TextColumn get activityId =>
      text().references(Activities, #id, onDelete: KeyAction.cascade)();

  /// Standard distance in metres (400, 1000, 5000, …).
  IntColumn get distanceM => integer()();
  IntColumn get elapsedMs => integer()();

  /// Cumulative activity distance where the effort starts and ends. Null for
  /// efforts pulled from the server (it stores only the times).
  RealColumn get startDistanceM => real().nullable()();
  RealColumn get endDistanceM => real().nullable()();

  @override
  Set<Column> get primaryKey => {activityId, distanceM};
}

/// Personal goals (schema v3). Mirrors `public.goals`.
@DataClassName('LocalGoal')
class Goals extends Table {
  TextColumn get id => text()();

  /// Null for goals created in guest mode.
  TextColumn get userId => text().nullable()();

  /// distance | ride_count | longest_ride | elevation
  TextColumn get goalType => text()();

  /// week | month | year | once
  TextColumn get period => text()();
  RealColumn get targetValue => real()();

  /// Null means all activity types.
  TextColumn get activityType => text().nullable()();

  /// Calendar dates as `YYYY-MM-DD` (a goal's dates are not instants).
  TextColumn get startsOn => text()();
  TextColumn get endsOn => text().nullable()();
  DateTimeColumn get archivedAt => dateTime().nullable()();
  DateTimeColumn get clientUpdatedAt => dateTime()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  /// local_only | pending | synced
  TextColumn get syncState =>
      text().withDefault(const Constant('local_only'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Saved routes (schema v4). Mirrors `public.routes`; the geometry is fixed
/// once saved (re-planning saves a new route), so sync never has to reconcile
/// point lists.
@DataClassName('LocalRoute')
class SavedRoutes extends Table {
  @override
  String get tableName => 'routes';

  TextColumn get id => text()();

  /// Null for routes saved in guest mode.
  TextColumn get userId => text().nullable()();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();

  /// planned | imported | from_activity
  TextColumn get source => text().withDefault(const Constant('planned'))();
  RealColumn get distanceM => real()();

  /// Null when unknown (straight segments or a file without elevation).
  RealColumn get elevationGainM => real().nullable()();
  RealColumn get elevationLossM => real().nullable()();

  /// easy | moderate | hard | expert (null when climbing is unknown).
  TextColumn get difficulty => text().nullable()();
  TextColumn get visibility => text().withDefault(const Constant('private'))();

  /// Who computed the line: "openrouteservice", "Valhalla",
  /// "straight line", a GPX file… Shown with the route; not synced.
  TextColumn get routedBy => text().nullable()();
  DateTimeColumn get clientUpdatedAt => dateTime()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  /// local_only | pending | synced | failed | deleted_elsewhere
  TextColumn get syncState =>
      text().withDefault(const Constant('local_only'))();

  /// MapLibre offline region holding this route's map, if downloaded.
  IntColumn get offlineRegionId => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('RoutePointRow')
class RoutePoints extends Table {
  TextColumn get routeId =>
      text().references(SavedRoutes, #id, onDelete: KeyAction.cascade)();
  IntColumn get seq => integer()();
  RealColumn get latitude => real()();
  RealColumn get longitude => real()();
  RealColumn get elevation => real().nullable()();

  @override
  Set<Column> get primaryKey => {routeId, seq};
}

/// Small key/value store for sync cursors and one-time prompts (schema v3).
@DataClassName('KeyValueRow')
class KeyValues extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Every location observation exactly as received (schema v2). Append-only
/// while the activity exists; the processed result is derived from it.
@DataClassName('RawSampleRow')
class RawLocationSamples extends Table {
  TextColumn get activityId =>
      text().references(Activities, #id, onDelete: KeyAction.cascade)();
  IntColumn get seq => integer()();
  IntColumn get timestampMs => integer()();
  RealColumn get latitude => real()();
  RealColumn get longitude => real()();
  RealColumn get altitude => real().nullable()();
  RealColumn get horizontalAccuracy => real().nullable()();
  RealColumn get verticalAccuracy => real().nullable()();
  RealColumn get speed => real().nullable()();
  RealColumn get speedAccuracy => real().nullable()();
  IntColumn get receivedAtMs => integer().nullable()();
  BoolColumn get isMocked => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {activityId, seq};
}

/// Pause and resume events, anchored to the sample stream (schema v2).
@DataClassName('RecordingEventRow')
class RecordingEvents extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get activityId =>
      text().references(Activities, #id, onDelete: KeyAction.cascade)();

  /// pause | resume
  TextColumn get kind => text()();
  IntColumn get timestampMs => integer()();
  IntColumn get beforeSeq => integer()();
}

/// Output of the GPS pipeline for a finished activity (schema v2).
@DataClassName('ProcessedPointRow')
class ProcessedPoints extends Table {
  TextColumn get activityId =>
      text().references(Activities, #id, onDelete: KeyAction.cascade)();
  IntColumn get seq => integer()();
  IntColumn get timestampMs => integer()();
  RealColumn get latitude => real()();
  RealColumn get longitude => real()();
  RealColumn get smoothedLatitude => real().nullable()();
  RealColumn get smoothedLongitude => real().nullable()();
  RealColumn get altitude => real().nullable()();
  RealColumn get horizontalAccuracy => real().nullable()();

  /// `public.point_status` names (accepted, rejected_jump, …).
  TextColumn get status => text()();
  IntColumn get segment => integer()();
  RealColumn get distanceM => real()();
  RealColumn get speedMps => real().nullable()();

  @override
  Set<Column> get primaryKey => {activityId, seq};
}

/// Photos added to a ride (schema v5). The picture itself is in
/// [PhotoBlobs], already re-encoded without location or camera metadata.
@DataClassName('LocalPhoto')
class ActivityPhotos extends Table {
  TextColumn get id => text()();
  TextColumn get activityId =>
      text().references(Activities, #id, onDelete: KeyAction.cascade)();
  IntColumn get width => integer()();
  IntColumn get height => integer()();
  IntColumn get byteCount => integer().withDefault(const Constant(0))();

  /// `<user>/<activity>/<id>.jpg` once uploaded (or when it came from the
  /// server, in which case there may be no local copy).
  TextColumn get storagePath => text().nullable()();

  /// local_only | pending | synced
  TextColumn get syncState =>
      text().withDefault(const Constant('local_only'))();
  DateTimeColumn get createdAt => dateTime()();

  /// Set when the user deletes it; the row goes once the server confirms.
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PhotoBlobRow')
class PhotoBlobs extends Table {
  TextColumn get photoId =>
      text().references(ActivityPhotos, #id, onDelete: KeyAction.cascade)();
  BlobColumn get jpeg => blob()();

  @override
  Set<Column> get primaryKey => {photoId};
}

/// Outbox: work that must reach the server, written in the same transaction
/// as the change it describes (schema v2).
@DataClassName('SyncJobRow')
class SyncQueue extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// activity | goal | route | photo
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();

  /// activity: upload | update | delete; goal, route: upsert | delete
  TextColumn get operation => text()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextAttemptAt => dateTime()();
  TextColumn get lastError => text().nullable()();

  /// pending | failed (failed jobs wait for the user; they are not retried)
  TextColumn get state => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  List<Set<Column>> get uniqueKeys => [
    {entityType, entityId, operation},
  ];
}

@DriftDatabase(
  tables: [
    LocalSettings,
    CachedProfiles,
    Activities,
    RawLocationSamples,
    RecordingEvents,
    ProcessedPoints,
    SyncQueue,
    BestEfforts,
    Goals,
    KeyValues,
    SavedRoutes,
    RoutePoints,
    ActivityPhotos,
    PhotoBlobs,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Opens the on-device database file (`goti.sqlite` in the app support
  /// directory).
  factory AppDatabase.open() => AppDatabase(driftDatabase(name: 'goti'));

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(activities, activities.elevationLossM);
        await m.addColumn(activities, activities.gpsConfigVersion);
        await m.addColumn(activities, activities.acceptedPoints);
        await m.addColumn(activities, activities.rejectedPoints);
        await m.addColumn(activities, activities.accuracyP50M);
        await m.addColumn(activities, activities.accuracyP95M);
        await m.addColumn(activities, activities.interruptions);
        await m.addColumn(activities, activities.longestGapMs);
        await m.addColumn(activities, activities.syncedAt);
        await m.createTable(rawLocationSamples);
        await m.createTable(recordingEvents);
        await m.createTable(processedPoints);
        await m.createTable(syncQueue);
      }
      if (from < 3) {
        await m.addColumn(activities, activities.bestEffortsVersion);
        await m.addColumn(activities, activities.pointsState);
        await m.addColumn(activities, activities.remoteUpdatedAt);
        await m.createTable(bestEfforts);
        await m.createTable(goals);
        await m.createTable(keyValues);
      }
      if (from < 4) {
        await m.createTable(savedRoutes);
        await m.createTable(routePoints);
      }
      if (from < 5) {
        await m.createTable(activityPhotos);
        await m.createTable(photoBlobs);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // Guarantee the settings row exists (also after future migrations).
      await into(localSettings).insert(
        const LocalSettingsCompanion(id: Value(1)),
        mode: InsertMode.insertOrIgnore,
      );
    },
  );
}
