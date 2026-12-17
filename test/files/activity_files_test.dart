import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/photos/photo_processing.dart';
import 'package:goti/photos/photos_repository.dart';
import 'package:image/image.dart' as img;
import 'package:goti/core/database/app_database.dart';
import 'package:goti/files/activity_files.dart';
import 'package:goti/files/gpx.dart';

import '../helpers/fixture_rides.dart';
import '../helpers/test_database.dart';

final now = DateTime.utc(2026, 12, 13, 12);

String gpx(String body, {String extra = ''}) =>
    '''<?xml version="1.0"?>
<gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">$extra
<trk><name>Test ride</name><type>cycling</type>$body</trk></gpx>''';

String pt(double lat, double lon, String time, {double? ele}) =>
    '<trkpt lat="$lat" lon="$lon">${ele == null ? '' : '<ele>$ele</ele>'}'
    '<time>$time</time></trkpt>';

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());
  tearDown(() => db.close());

  group('GPX parsing', () {
    test('reads segments, names, types and elevation', () {
      final t = parseGpxTrack(
        gpx(
          '<trkseg>${pt(23.78, 90.41, '2026-12-01T07:00:00Z', ele: 12)}'
          '${pt(23.7801, 90.41, '2026-12-01T07:00:20Z')}</trkseg>'
          '<trkseg>${pt(23.7802, 90.41, '2026-12-01T07:05:00Z')}</trkseg>',
        ),
        now: now,
      );
      expect(t.name, 'Test ride');
      expect(t.activityType, 'ride');
      expect(t.segments.map((s) => s.length), [2, 1]);
      expect(t.segments.first.first.elevation, 12);
      expect(t.start, DateTime.utc(2026, 12, 1, 7));
      expect(t.skippedPoints, 0);
    });

    test('skips bad points instead of repairing them', () {
      final t = parseGpxTrack(
        gpx(
          '<trkseg>${pt(23.78, 90.41, '2026-12-01T07:00:00Z')}'
          '<trkpt lat="95" lon="90.41"><time>2026-12-01T07:00:05Z</time></trkpt>'
          '<trkpt lat="23.78" lon="90.41"></trkpt>'
          '${pt(23.7801, 90.41, '2026-12-01T06:59:00Z')}' // goes back in time
          '${pt(23.7803, 90.41, '2026-12-01T07:01:00Z')}</trkseg>',
        ),
        now: now,
      );
      expect(t.pointCount, 2);
      expect(t.skippedPoints, 3);
    });

    test('rejects what is not a recorded ride', () {
      Matcher fails(String text) => throwsA(
        isA<GpxImportException>().having(
          (e) => e.message,
          'message',
          contains(text),
        ),
      );
      expect(() => parseGpxTrack('not xml', now: now), fails('valid GPX'));
      expect(() => parseGpxTrack('<kml/>', now: now), fails("isn't a GPX"));
      expect(
        () => parseGpxTrack(
          '<gpx xmlns="http://www.topografix.com/GPX/1/1"><rte><rtept lat="1" lon="1"/></rte></gpx>',
          now: now,
        ),
        fails('planned route'),
      );
      expect(
        () => parseGpxTrack(
          gpx(
            '<trkseg><trkpt lat="23.7" lon="90.4"/><trkpt lat="23.8" lon="90.4"/></trkseg>',
          ),
          now: now,
        ),
        fails('no timestamps'),
      );
      expect(
        () => parseGpxTrack(
          gpx(
            '<trkseg>${pt(23.78, 90.41, '2027-03-01T07:00:00Z')}'
            '${pt(23.79, 90.41, '2027-03-01T08:00:00Z')}</trkseg>',
          ),
          now: now,
        ),
        fails('future'),
      );
      expect(
        () => parseGpxTrack(
          gpx('<trkseg>${pt(23.78, 90.41, '2026-12-01T07:00:00Z')}</trkseg>'),
          now: now,
        ),
        fails('fewer than two'),
      );
    });
  });

  group('GPX export and import', () {
    test(
      'export → parse keeps every accepted point and the segments',
      () async {
        await FixtureRide.load('paused_walk').recordInto(
          db,
          id: 'r',
          start: DateTime.utc(2026, 12, 1, 7),
          title: 'Ride & "coffee" <stop>',
        );
        final files = ActivityFiles(db, clock: () => now);
        final text = await files.gpxFor('r');
        expect(text, contains('creator="GOTI"'));
        expect(text, contains('&amp;'), reason: 'XML-escaped title');

        final track = parseGpxTrack(text, now: now);
        final accepted = (await db.select(db.processedPoints).get())
            .where((p) => p.status == 'accepted')
            .toList();
        expect(track.pointCount, accepted.length);
        expect(track.segments.length, greaterThan(1), reason: 'pause splits');
        expect(track.name, 'Ride & "coffee" <stop>');
        expect(
          track.segments.first.first.time!.millisecondsSinceEpoch,
          accepted.first.timestampMs,
        );
      },
    );

    test('an exported ride re-imports to nearly the same distance', () async {
      for (final fixture in ['hilly', 'city_stop_start', 'paused_walk']) {
        await FixtureRide.load(fixture)
            .recordInto(db, id: fixture, start: DateTime.utc(2026, 12, 1, 7));
        final files = ActivityFiles(db, clock: () => now);
        final original = await (db.select(
          db.activities,
        )..where((t) => t.id.equals(fixture))).getSingle();
        final track = parseGpxTrack(await files.gpxFor(fixture), now: now);
        final result = await files.importTrack(
          track,
          userId: null,
          visibility: 'private',
        );
        final imported = await (db.select(
          db.activities,
        )..where((t) => t.id.equals(result.activityId))).getSingle();
        expect(imported.source, 'imported_gpx');
        expect(imported.status, 'finished');
        expect(imported.syncState, 'local_only');
        // GPX carries no Doppler speed or accuracy, so the engine uses its
        // displacement fallback; that stays within a few percent.
        expect(
          imported.distanceM,
          closeTo(original.distanceM, original.distanceM * 0.04),
          reason: fixture,
        );
        expect(imported.movingMs, lessThanOrEqualTo(imported.elapsedMs));
        expect(imported.bestEffortsVersion, isNotNull);
        if (fixture == 'paused_walk') {
          // The pause between segments is not moving time.
          expect(imported.elapsedMs - imported.movingMs, greaterThan(60000));
        }
      }
    });

    test(
      'a ride at the same start time is reported as a possible duplicate',
      () async {
        final start = DateTime.utc(2026, 12, 1, 7);
        await insertActivity(db, id: 'a', start: start);
        final files = ActivityFiles(db, clock: () => now);
        expect(
          (await files.findDuplicate(
            null,
            start.add(const Duration(seconds: 30)),
          ))?.id,
          'a',
        );
        expect(
          await files.findDuplicate(
            null,
            start.add(const Duration(minutes: 5)),
          ),
          isNull,
        );
      },
    );
  });

  group('data export', () {
    test('CSV escapes quotes and neutralises spreadsheet formulas', () {
      expect(ActivityFiles.csvField('plain'), 'plain');
      expect(ActivityFiles.csvField('a,b'), '"a,b"');
      expect(ActivityFiles.csvField('say "hi"'), '"say ""hi"""');
      expect(
        ActivityFiles.csvField('=HYPERLINK("x")'),
        '"\'=HYPERLINK(""x"")"',
      );
      expect(ActivityFiles.csvField('-5 km'), "'-5 km");
      expect(ActivityFiles.csvField(12), '12');
      expect(ActivityFiles.csvField(null), '');
    });

    test('CSV and JSON list finished activities in SI units', () async {
      await insertActivity(
        db,
        id: 'a',
        start: DateTime.utc(2026, 12, 1, 7),
        distanceM: 12345.67,
      );
      await insertActivity(
        db,
        id: 'b',
        start: DateTime.utc(2026, 12, 2, 7),
        status: 'recording',
      );
      final files = ActivityFiles(db, clock: () => now);
      final csv = await files.activitiesCsv(null);
      final lines = const LineSplitter().convert(csv);
      expect(lines.first, ActivityFiles.csvColumns.join(','));
      expect(lines, hasLength(2), reason: 'recording in progress is excluded');
      expect(lines[1], contains('12345.7'));
      final json =
          jsonDecode(await files.activitiesJson(null)) as List<dynamic>;
      expect((json.single as Map)['distance_m'], 12345.7);
      expect((json.single as Map)['moving_time_s'], 1800);
    });

    test(
      'the archive holds README, activities, GPX, goals and settings',
      () async {
        await FixtureRide.load('hilly').recordInto(
          db,
          id: 'r',
          start: DateTime.utc(2026, 12, 1, 7),
          title: 'Hill repeats',
        );
        await insertActivity(
          db,
          id: 'manual',
          start: DateTime.utc(2026, 12, 2, 7),
        );
        await PhotosRepository(db, newId: () => 'p1').add('manual', [
          preparePhotoSync(img.encodePng(img.Image(width: 20, height: 10))),
        ]);
        final bytes = await ActivityFiles(
          db,
          clock: () => now,
        ).exportArchive(null);
        final zip = ZipDecoder().decodeBytes(bytes);
        final names = zip.files.map((f) => f.name).toSet();
        expect(
          names,
          containsAll([
            'README.txt',
            'activities.csv',
            'activities.json',
            'goals.json',
            'settings.json',
            'gpx/2026-12-01-hill-repeats.gpx',
            'photos/manual/p1.jpg',
          ]),
        );
        expect(
          names.where((n) => n.startsWith('gpx/')),
          hasLength(1),
          reason: 'only activities with a track get a GPX',
        );
        final gpxFile = zip.files.firstWhere((f) => f.name.startsWith('gpx/'));
        final track = parseGpxTrack(utf8.decode(gpxFile.content), now: now);
        expect(track.pointCount, greaterThan(600));
        expect(names.contains('profile.json'), isFalse, reason: 'guest');
      },
    );
  });
}
