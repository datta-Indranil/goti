/// One raw location observation exactly as the platform delivered it. Raw
/// samples are stored before any processing and never modified.
class LocationSample {
  const LocationSample({
    required this.seq,
    required this.timestampMs,
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.horizontalAccuracy,
    this.verticalAccuracy,
    this.speed,
    this.speedAccuracy,
    this.receivedAtMs,
  });

  /// Order of arrival within the activity, starting at 0.
  final int seq;

  /// Fix time, epoch milliseconds.
  final int timestampMs;
  final double latitude;
  final double longitude;

  /// Metres above sea level (GPS altitude; noisy).
  final double? altitude;

  /// Metres (≈68 % radius). Null or ≤ 0 means unknown.
  final double? horizontalAccuracy;
  final double? verticalAccuracy;

  /// Doppler speed over ground, m/s. Negative (iOS) or null means unknown.
  final double? speed;
  final double? speedAccuracy;

  /// When the app received the fix, epoch ms; used to reject stale fixes.
  final int? receivedAtMs;
}

enum RecordingEventKind { pause, resume }

/// A pause or resume. [beforeSeq] anchors it in the sample stream (it applies
/// before the sample with that seq), which makes replay deterministic.
class RecordingEvent {
  const RecordingEvent({
    required this.kind,
    required this.timestampMs,
    required this.beforeSeq,
  });

  final RecordingEventKind kind;
  final int timestampMs;
  final int beforeSeq;
}

/// Outcome for each sample. [dbName] matches `public.point_status`.
enum PointStatus {
  accepted('accepted', 'A'),
  rejectedAccuracy('rejected_accuracy', 'C'),
  rejectedJump('rejected_jump', 'J'),
  rejectedDuplicate('rejected_duplicate', 'D'),
  rejectedInvalid('rejected_invalid', 'I'),
  rejectedStale('rejected_stale', 'S'),
  paused('paused', 'P');

  const PointStatus(this.dbName, this.code);

  final String dbName;

  /// One-letter code used by the golden fixtures.
  final String code;

  bool get isRejected => dbName.startsWith('rejected_');
}
