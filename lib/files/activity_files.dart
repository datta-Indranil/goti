import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../analytics/domain/periods.dart';
import '../core/database/activity_scope.dart';
import '../core/database/app_database.dart';
import '../gps/data/recording_repository.dart';
import '../gps/domain/gps_config.dart';
import '../gps/domain/location_sample.dart';
import '../gps/domain/track_processor.dart';
import 'gpx.dart';

/// Returned when an import looks like a ride that is already on the device.
class PossibleDuplicate {
  const PossibleDuplicate(this.existing);
  final LocalActivity existing;
}

class ImportedRide {
  const ImportedRide({required this.activityId, required this.skippedPoints});
  final String activityId;
  final int skippedPoints;
}

/// GPX export and import, and the account data export. Everything here works
/// offline from the local database.
class ActivityFiles {
  ActivityFiles(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  // --- GPX export ------------------------------------------------------------

  /// True when the activity's track is on this device.
  Future<bool> hasTrack(String activityId) async {
    final row =
        await (_db.selectOnly(_db.processedPoints)
              ..addColumns([_db.processedPoints.seq.count()])
              ..where(
                _db.processedPoints.activityId.equals(activityId) &
                    _db.processedPoints.status.equals('accepted'),
              ))
            .getSingle();
    return (row.read(_db.processedPoints.seq.count()) ?? 0) >= 2;
  }

  /// GPX of the accepted points as recorded (not smoothed), one segment per
  /// riding segment. Rejected and paused samples are left out.
  Future<String> gpxFor(String activityId) async {
    final a = await (_db.select(
      _db.activities,
    )..where((t) => t.id.equals(activityId))).getSingle();
    final rows =
        await (_db.select(_db.processedPoints)
              ..where(
                (t) =>
                    t.activityId.equals(activityId) &
                    t.status.equals('accepted'),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
            .get();
    final segments = <List<GpxPoint>>[];
    int? current;
    for (final r in rows) {
      if (r.segment != current) {
        segments.add([]);
        current = r.segment;
      }
      segments.last.add(
        GpxPoint(
          latitude: r.latitude,
          longitude: r.longitude,
          elevation: r.altitude,
          time: DateTime.fromMillisecondsSinceEpoch(r.timestampMs, isUtc: true),
        ),
      );
    }
    return writeGpx(
      name: a.title,
      description: a.description,
      activityType: a.activityType,
      start: a.startTime,
      segments: segments,
    );
  }

  /// `2026-12-12-hill-repeats.gpx`
  static String gpxFileName(LocalActivity a) {
    final slug = a.title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final short = slug.length > 40 ? slug.substring(0, 40) : slug;
    final date = dateKey(a.startTime);
    return '$date-${short.isEmpty ? a.id.substring(0, 8) : short}.gpx';
  }

  // --- GPX import ------------------------------------------------------------

  /// A finished activity starting within a minute of [start], if any.
  Future<LocalActivity?> findDuplicate(String? userId, DateTime start) =>
      (_db.select(_db.activities)
            ..where(
              (t) =>
                  finishedFor(t, userId) &
                  t.startTime.isBetweenValues(
                    start.toUtc().subtract(const Duration(minutes: 1)),
                    start.toUtc().add(const Duration(minutes: 1)),
                  ),
            )
            ..limit(1))
          .getSingleOrNull();

  /// Imports [track] as a finished activity, processed by the same GPS
  /// engine as live recordings. GPX has no accuracy or Doppler speed, so the
  /// engine uses its documented fallbacks (assumed accuracy, displacement
  /// speed). The original points are stored as the raw samples.
  Future<ImportedRide> importTrack(
    GpxTrack track, {
    required String? userId,
    required String visibility,
  }) async {
    final id = const Uuid().v4();
    final samples = <LocationSample>[];
    final events = <RecordingEvent>[];
    var seq = 0;
    for (var s = 0; s < track.segments.length; s++) {
      final seg = track.segments[s];
      if (s > 0) {
        // A gap between GPX segments is a pause, exactly like in a recording.
        final prevEnd = track.segments[s - 1].last.time!.millisecondsSinceEpoch;
        final resumeAt = seg.first.time!.millisecondsSinceEpoch;
        events
          ..add(
            RecordingEvent(
              kind: RecordingEventKind.pause,
              timestampMs: prevEnd,
              beforeSeq: seq,
            ),
          )
          ..add(
            RecordingEvent(
              kind: RecordingEventKind.resume,
              timestampMs: resumeAt,
              beforeSeq: seq,
            ),
          );
      }
      for (final p in seg) {
        samples.add(
          LocationSample(
            seq: seq++,
            timestampMs: p.time!.millisecondsSinceEpoch,
            latitude: p.latitude,
            longitude: p.longitude,
            altitude: p.elevation,
          ),
        );
      }
    }
    final processed = replay(samples, events);
    final startMs = samples.first.timestampMs;
    final endMs = samples.last.timestampMs;
    final title = (track.name ?? 'Imported ride').trim();
    final repo = RecordingRepository(_db, clock: _clock);

    await _db.transaction(() async {
      await repo.createActivity(
        id: id,
        userId: userId,
        title: title.isEmpty
            ? 'Imported ride'
            : (title.length > 120 ? title.substring(0, 120) : title),
        start: track.start,
        visibility: visibility,
        activityType: track.activityType,
        source: 'imported_gpx',
      );
      await repo.appendSamples(id, samples);
      for (final e in events) {
        await repo.addEvent(id, e);
      }
      await repo.finish(
        activityId: id,
        end: track.end,
        summary: processed.summary(startMs: startMs, endMs: endMs),
        points: processed.points,
        samplesBySeq: {for (final x in samples) x.seq: x},
        gpsConfigVersion: const GpsConfig().version,
      );
      if (track.description != null) {
        await (_db.update(_db.activities)..where((t) => t.id.equals(id))).write(
          ActivitiesCompanion(description: Value(track.description)),
        );
      }
    });
    return ImportedRide(activityId: id, skippedPoints: track.skippedPoints);
  }

  // --- Data export -----------------------------------------------------------

  static const csvColumns = [
    'id',
    'title',
    'activity_type',
    'source',
    'start_time_utc',
    'end_time_utc',
    'distance_m',
    'moving_time_s',
    'elapsed_time_s',
    'average_speed_mps',
    'max_speed_mps',
    'elevation_gain_m',
    'elevation_loss_m',
    'visibility',
    'sync_state',
  ];

  static List<Object?> _csvRow(LocalActivity a) => [
    a.id,
    a.title,
    a.activityType,
    a.source,
    a.startTime.toUtc().toIso8601String(),
    a.endTime?.toUtc().toIso8601String(),
    a.distanceM.toStringAsFixed(1),
    a.movingMs ~/ 1000,
    a.elapsedMs ~/ 1000,
    a.averageSpeedMps.toStringAsFixed(3),
    a.maxSpeedMps.toStringAsFixed(3),
    a.elevationGainM.toStringAsFixed(1),
    a.elevationLossM.toStringAsFixed(1),
    a.visibility,
    a.syncState,
  ];

  /// RFC 4180 field. Text that a spreadsheet would run as a formula
  /// (=, +, -, @, tab, CR) gets a leading apostrophe.
  static String csvField(Object? v) {
    if (v == null) return '';
    var s = v.toString();
    if (v is String && s.isNotEmpty && '=+-@\t\r'.contains(s[0])) {
      s = "'$s";
    }
    if (s.contains(RegExp(r'[",\r\n]'))) {
      s = '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  Future<List<LocalActivity>> _activities(String? userId) =>
      (_db.select(_db.activities)
            ..where((t) => finishedFor(t, userId))
            ..orderBy([(t) => OrderingTerm.asc(t.startTime)]))
          .get();

  /// One row per finished activity, SI units, UTC times.
  Future<String> activitiesCsv(String? userId) async {
    final rows = await _activities(userId);
    final b = StringBuffer()
      ..write(csvColumns.join(','))
      ..write('\r\n');
    for (final a in rows) {
      b
        ..write(_csvRow(a).map(csvField).join(','))
        ..write('\r\n');
    }
    return b.toString();
  }

  Future<List<Map<String, Object?>>> _activitiesJson(String? userId) async {
    final rows = await _activities(userId);
    final efforts = await _db.select(_db.bestEfforts).get();
    final byActivity = <String, List<BestEffortRow>>{};
    for (final e in efforts) {
      (byActivity[e.activityId] ??= []).add(e);
    }
    return [
      for (final a in rows)
        {
          for (final (i, c) in csvColumns.indexed) c: _jsonValue(_csvRow(a)[i]),
          'description': a.description,
          'gps': {
            'accepted_points': a.acceptedPoints,
            'rejected_points': a.rejectedPoints,
            'accuracy_p50_m': a.accuracyP50M,
            'accuracy_p95_m': a.accuracyP95M,
            'interruptions': a.interruptions,
            'longest_gap_s': a.longestGapMs ~/ 1000,
          },
          'best_efforts_s': {
            for (final e in byActivity[a.id] ?? const <BestEffortRow>[])
              '${e.distanceM}': e.elapsedMs / 1000,
          },
        },
    ];
  }

  static Object? _jsonValue(Object? v) =>
      v is String ? (num.tryParse(v) ?? v) : v;

  Future<String> activitiesJson(String? userId) async =>
      const JsonEncoder.withIndent('  ').convert(await _activitiesJson(userId));

  /// Everything GOTI stores about the user on this device, as a zip:
  /// README, activities (CSV + JSON), one GPX per activity with a track,
  /// photos, goals, settings and the cached profile.
  Future<Uint8List> exportArchive(String? userId) async {
    final archive = Archive();
    void addText(String name, String text) {
      final bytes = utf8.encode(text);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    final json = const JsonEncoder.withIndent('  ');
    final activities = await _activities(userId);
    addText('README.txt', _readme(_clock(), activities.length));
    addText('activities.csv', await activitiesCsv(userId));
    addText('activities.json', json.convert(await _activitiesJson(userId)));

    final usedNames = <String>{};
    for (final a in activities) {
      if (!await hasTrack(a.id)) continue;
      var name = gpxFileName(a);
      if (!usedNames.add(name)) {
        name = name.replaceFirst('.gpx', '-${a.id.substring(0, 8)}.gpx');
        usedNames.add(name);
      }
      addText('gpx/$name', await gpxFor(a.id));
    }

    // Photos kept on this device (already without metadata).
    for (final a in activities) {
      final rows =
          await (_db.select(_db.activityPhotos).join([
                innerJoin(
                  _db.photoBlobs,
                  _db.photoBlobs.photoId.equalsExp(_db.activityPhotos.id),
                ),
              ])..where(
                _db.activityPhotos.activityId.equals(a.id) &
                    _db.activityPhotos.deletedAt.isNull(),
              ))
              .get();
      for (final r in rows) {
        final photo = r.readTable(_db.activityPhotos);
        final bytes = r.readTable(_db.photoBlobs).jpeg;
        archive.addFile(
          ArchiveFile('photos/${a.id}/${photo.id}.jpg', bytes.length, bytes),
        );
      }
    }

    final goals =
        await (_db.select(_db.goals)..where(
              (t) => userId == null
                  ? t.userId.isNull()
                  : (t.userId.equals(userId) | t.userId.isNull()),
            ))
            .get();
    addText(
      'goals.json',
      json.convert([
        for (final g in goals)
          {
            'id': g.id,
            'goal_type': g.goalType,
            'period': g.period,
            'target_value': g.targetValue,
            'activity_type': g.activityType,
            'starts_on': g.startsOn,
            'ends_on': g.endsOn,
            'archived_at': g.archivedAt?.toUtc().toIso8601String(),
          },
      ]),
    );

    final s = await _db.select(_db.localSettings).getSingle();
    addText(
      'settings.json',
      json.convert({
        'distance_unit': s.distanceUnit,
        'default_visibility': s.defaultVisibility,
        'hide_start_end': s.hideStartEnd,
        'start_end_trim_m': s.startEndTrimM,
        'auto_accept_followers': s.autoAcceptFollowers,
      }),
    );

    if (userId != null) {
      final p = await (_db.select(
        _db.cachedProfiles,
      )..where((t) => t.id.equals(userId))).getSingleOrNull();
      if (p != null) {
        addText(
          'profile.json',
          json.convert({
            'id': p.id,
            'username': p.username,
            'display_name': p.displayName,
            'bio': p.bio,
            'city': p.city,
          }),
        );
      }
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static String _readme(DateTime now, int count) =>
      '''
GOTI data export
Created ${now.toUtc().toIso8601String()} on this device.

activities.csv   One row per activity ($count in total). Units: metres,
                 seconds, metres per second. Times are UTC.
activities.json  The same activities with descriptions, GPS quality figures
                 and best efforts (seconds per standard distance).
gpx/             One GPX 1.1 file per activity with its full recorded route,
                 including start and end. Treat these as private.
photos/          Photos you added, by activity id, as stored on this device
                 (without location or camera details).
goals.json       Your goals (distance and climb targets in metres).
settings.json    Your app settings.
profile.json     Your profile, if you are signed in.

This export contains what is stored on this device. Rides from other
devices appear once they have been synced to this one.
''';
}
