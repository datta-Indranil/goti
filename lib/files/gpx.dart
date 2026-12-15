/// GPX 1.1 (https://www.topografix.com/GPX/1/1/) writing and validated
/// reading. Pure Dart: no files, no Flutter.
library;

import 'package:xml/xml.dart';

class GpxPoint {
  const GpxPoint({
    required this.latitude,
    required this.longitude,
    this.elevation,
    this.time,
  });

  final double latitude;
  final double longitude;
  final double? elevation;

  /// UTC.
  final DateTime? time;
}

/// GPX `<type>` values written, and the ones recognised when reading.
String gpxTypeFor(String activityType) => switch (activityType) {
  'e_bike_ride' => 'e_biking',
  'run' => 'running',
  'walk' => 'walking',
  'hike' => 'hiking',
  _ => 'cycling',
};

String activityTypeFromGpx(String? type) {
  final t = (type ?? '').trim().toLowerCase();
  if (t.contains('e_bik') || t.contains('ebik') || t.contains('e-bik')) {
    return 'e_bike_ride';
  }
  if (t.contains('run')) return 'run';
  if (t.contains('walk')) return 'walk';
  if (t.contains('hik')) return 'hike';
  return 'ride';
}

String _iso(DateTime t) => t.toUtc().toIso8601String();

/// A GPX 1.1 document with one track; each list in [segments] becomes a
/// `<trkseg>` (GOTI starts a new segment after a pause).
String writeGpx({
  required String name,
  required String activityType,
  required DateTime start,
  required List<List<GpxPoint>> segments,
  String? description,
}) {
  final b = XmlBuilder()..processing('xml', 'version="1.0" encoding="UTF-8"');
  b.element(
    'gpx',
    attributes: {
      'version': '1.1',
      'creator': 'GOTI',
      'xmlns': 'http://www.topografix.com/GPX/1/1',
      'xmlns:xsi': 'http://www.w3.org/2001/XMLSchema-instance',
      'xsi:schemaLocation':
          'http://www.topografix.com/GPX/1/1 '
          'http://www.topografix.com/GPX/1/1/gpx.xsd',
    },
    nest: () {
      b.element(
        'metadata',
        nest: () {
          b.element('name', nest: name);
          b.element('time', nest: _iso(start));
        },
      );
      b.element(
        'trk',
        nest: () {
          b.element('name', nest: name);
          if (description != null && description.trim().isNotEmpty) {
            b.element('desc', nest: description);
          }
          b.element('type', nest: gpxTypeFor(activityType));
          for (final seg in segments) {
            if (seg.isEmpty) continue;
            b.element(
              'trkseg',
              nest: () {
                for (final p in seg) {
                  b.element(
                    'trkpt',
                    attributes: {
                      'lat': p.latitude.toStringAsFixed(7),
                      'lon': p.longitude.toStringAsFixed(7),
                    },
                    nest: () {
                      if (p.elevation != null) {
                        b.element('ele', nest: p.elevation!.toStringAsFixed(1));
                      }
                      if (p.time != null) {
                        b.element('time', nest: _iso(p.time!));
                      }
                    },
                  );
                }
              },
            );
          }
        },
      );
    },
  );
  return b.buildDocument().toXmlString(pretty: true, indent: '  ');
}

/// Why a file can't be imported as a ride.
class GpxImportException implements Exception {
  const GpxImportException(this.message);

  /// Shown to the user as is.
  final String message;

  @override
  String toString() => message;
}

class GpxTrack {
  const GpxTrack({
    required this.name,
    required this.activityType,
    required this.segments,
    required this.skippedPoints,
    this.description,
  });

  final String? name;
  final String? description;
  final String activityType;

  /// Non-empty segments of timestamped, time-ordered points.
  final List<List<GpxPoint>> segments;

  /// Points dropped for missing or invalid coordinates or times.
  final int skippedPoints;

  int get pointCount => segments.fold(0, (n, s) => n + s.length);
  DateTime get start => segments.first.first.time!;
  DateTime get end => segments.last.last.time!;
}

const maxGpxBytes = 25 * 1024 * 1024;
const maxGpxPoints = 200000;
const maxGpxDuration = Duration(days: 7);

/// Reads the first track of a GPX file as a ride.
///
/// Rejects files that aren't GPX, routes without timestamps, empty tracks,
/// absurd durations and tracks from the future. Points with bad coordinates
/// or times are skipped and counted, never invented or repaired.
GpxTrack parseGpxTrack(String text, {required DateTime now}) {
  if (text.length > maxGpxBytes) {
    throw const GpxImportException('This file is larger than 25 MB.');
  }
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(text);
  } on XmlException {
    throw const GpxImportException("This file isn't valid GPX (XML error).");
  }
  final root = doc.rootElement;
  if (root.localName != 'gpx') {
    throw const GpxImportException("This file isn't a GPX file.");
  }

  XmlElement? child(XmlElement e, String name) {
    for (final c in e.childElements) {
      if (c.localName == name) return c;
    }
    return null;
  }

  Iterable<XmlElement> children(XmlElement e, String name) =>
      e.childElements.where((c) => c.localName == name);

  final trk = child(root, 'trk');
  if (trk == null) {
    final hasRoute = child(root, 'rte') != null;
    throw GpxImportException(
      hasRoute
          ? 'This file holds a planned route, not a recorded ride. Routes '
                'can be imported once route planning arrives.'
          : 'This file has no track to import.',
    );
  }

  var skipped = 0;
  var untimed = 0;
  var kept = 0;
  final segments = <List<GpxPoint>>[];
  for (final seg in children(trk, 'trkseg')) {
    final points = <GpxPoint>[];
    for (final pt in children(seg, 'trkpt')) {
      final lat = double.tryParse(pt.getAttribute('lat') ?? '');
      final lon = double.tryParse(pt.getAttribute('lon') ?? '');
      if (lat == null ||
          lon == null ||
          !lat.isFinite ||
          !lon.isFinite ||
          lat.abs() > 90 ||
          lon.abs() > 180 ||
          (lat == 0 && lon == 0)) {
        skipped++;
        continue;
      }
      final timeText = child(pt, 'time')?.innerText.trim();
      final time = timeText == null ? null : DateTime.tryParse(timeText);
      if (time == null) {
        untimed++;
        skipped++;
        continue;
      }
      if (points.isNotEmpty && time.isBefore(points.last.time!)) {
        skipped++; // out of order: never reordered or guessed
        continue;
      }
      final ele = double.tryParse(child(pt, 'ele')?.innerText.trim() ?? '');
      points.add(
        GpxPoint(
          latitude: lat,
          longitude: lon,
          elevation: ele != null && ele.isFinite && ele.abs() < 12000
              ? ele
              : null,
          time: time.toUtc(),
        ),
      );
      if (++kept > maxGpxPoints) {
        throw const GpxImportException(
          'This track has more than 200,000 points.',
        );
      }
    }
    if (points.isNotEmpty) segments.add(points);
  }

  final total = segments.fold<int>(0, (n, s) => n + s.length);
  if (total == 0 && untimed > 0) {
    throw const GpxImportException(
      'This track has no timestamps, so speed and time can’t be calculated. '
      'It looks like a route rather than a recorded ride.',
    );
  }
  if (total < 2) {
    throw const GpxImportException('This track has fewer than two points.');
  }
  if (untimed > total) {
    throw const GpxImportException(
      'Most points in this track have no time, so it can’t be imported as a '
      'ride.',
    );
  }
  // Segments must not overlap in time.
  for (var i = 1; i < segments.length; i++) {
    if (segments[i].first.time!.isBefore(segments[i - 1].last.time!)) {
      throw const GpxImportException(
        'The segments of this track overlap in time.',
      );
    }
  }
  final track = GpxTrack(
    name:
        _text(child(trk, 'name')) ??
        _text(child(child(root, 'metadata') ?? root, 'name')),
    description: _text(child(trk, 'desc')),
    activityType: activityTypeFromGpx(_text(child(trk, 'type'))),
    segments: segments,
    skippedPoints: skipped,
  );
  if (track.end.difference(track.start) > maxGpxDuration) {
    throw const GpxImportException('This track is longer than 7 days.');
  }
  if (track.end.difference(track.start) < const Duration(seconds: 10)) {
    throw const GpxImportException('This track is shorter than 10 seconds.');
  }
  if (track.start.isAfter(now.toUtc().add(const Duration(days: 1)))) {
    throw const GpxImportException('This track starts in the future.');
  }
  return track;
}

String? _text(XmlElement? e) {
  final t = e?.innerText.trim();
  return t == null || t.isEmpty ? null : t;
}

/// A planned route read from GPX: a `<rte>` or, failing that, the first
/// `<trk>` (all segments joined). Times are not needed.
class GpxRoute {
  const GpxRoute({
    required this.name,
    required this.points,
    required this.skippedPoints,
    this.description,
  });

  final String? name;
  final String? description;
  final List<GpxPoint> points;
  final int skippedPoints;

  bool get hasElevation => points.where((p) => p.elevation != null).length >= 2;
}

const maxRoutePoints = 50000;

GpxRoute parseGpxRoute(String text) {
  if (text.length > maxGpxBytes) {
    throw const GpxImportException('This file is larger than 25 MB.');
  }
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(text);
  } on XmlException {
    throw const GpxImportException("This file isn't valid GPX (XML error).");
  }
  final root = doc.rootElement;
  if (root.localName != 'gpx') {
    throw const GpxImportException("This file isn't a GPX file.");
  }
  XmlElement? child(XmlElement e, String name) {
    for (final c in e.childElements) {
      if (c.localName == name) return c;
    }
    return null;
  }

  Iterable<XmlElement> children(XmlElement e, String name) =>
      e.childElements.where((c) => c.localName == name);

  final rte = child(root, 'rte');
  final trk = child(root, 'trk');
  final container = rte ?? trk;
  if (container == null) {
    throw const GpxImportException('This file has no route or track.');
  }
  final raw = rte != null
      ? children(rte, 'rtept')
      : children(trk!, 'trkseg').expand((s) => children(s, 'trkpt'));

  var skipped = 0;
  final points = <GpxPoint>[];
  for (final pt in raw) {
    final lat = double.tryParse(pt.getAttribute('lat') ?? '');
    final lon = double.tryParse(pt.getAttribute('lon') ?? '');
    if (lat == null ||
        lon == null ||
        !lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 90 ||
        lon.abs() > 180 ||
        (lat == 0 && lon == 0)) {
      skipped++;
      continue;
    }
    final ele = double.tryParse(child(pt, 'ele')?.innerText.trim() ?? '');
    points.add(
      GpxPoint(
        latitude: lat,
        longitude: lon,
        elevation: ele != null && ele.isFinite && ele.abs() < 12000
            ? ele
            : null,
      ),
    );
    if (points.length > maxRoutePoints) {
      throw const GpxImportException('This route has more than 50,000 points.');
    }
  }
  if (points.length < 2) {
    throw const GpxImportException('This route has fewer than two points.');
  }
  return GpxRoute(
    name:
        _text(child(container, 'name')) ??
        _text(child(child(root, 'metadata') ?? root, 'name')),
    description: _text(child(container, 'desc')),
    points: points,
    skippedPoints: skipped,
  );
}

/// A route as GPX 1.1: one untimed track, which route planners and bike
/// computers import as a course.
String writeGpxRoute({
  required String name,
  required List<GpxPoint> points,
  String? description,
}) {
  final b = XmlBuilder()..processing('xml', 'version="1.0" encoding="UTF-8"');
  b.element(
    'gpx',
    attributes: {
      'version': '1.1',
      'creator': 'GOTI',
      'xmlns': 'http://www.topografix.com/GPX/1/1',
    },
    nest: () {
      b.element('metadata', nest: () => b.element('name', nest: name));
      b.element(
        'trk',
        nest: () {
          b.element('name', nest: name);
          if (description != null && description.trim().isNotEmpty) {
            b.element('desc', nest: description);
          }
          b.element(
            'trkseg',
            nest: () {
              for (final p in points) {
                b.element(
                  'trkpt',
                  attributes: {
                    'lat': p.latitude.toStringAsFixed(7),
                    'lon': p.longitude.toStringAsFixed(7),
                  },
                  nest: () {
                    if (p.elevation != null) {
                      b.element('ele', nest: p.elevation!.toStringAsFixed(1));
                    }
                  },
                );
              }
            },
          );
        },
      );
    },
  );
  return b.buildDocument().toXmlString(pretty: true, indent: '  ');
}
