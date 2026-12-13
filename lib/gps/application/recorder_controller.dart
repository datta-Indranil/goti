import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:uuid/uuid.dart';

import '../../core/domain/activity_visibility.dart';
import '../../core/providers.dart';
import '../../features/auth/application/auth_providers.dart';
import '../../features/settings/application/settings_providers.dart';
import '../../sync/sync_providers.dart';
import '../data/geolocator_location_source.dart';
import '../data/location_source.dart';
import '../data/recording_repository.dart';
import '../domain/geo.dart';
import '../domain/gps_config.dart';
import '../domain/location_sample.dart';
import '../domain/recording_state.dart';
import '../domain/track_processor.dart';

final locationSourceProvider = Provider<LocationSource>(
  (ref) => const GeolocatorLocationSource(),
);

final recordingRepositoryProvider = Provider<RecordingRepository>(
  (ref) => RecordingRepository(
    ref.watch(databaseProvider),
    clock: ref.watch(clockProvider),
  ),
);

final gpsConfigProvider = Provider<GpsConfig>((ref) => const GpsConfig());

/// Refreshes the elapsed-time display every second. Tests turn it off.
final recorderTickerEnabledProvider = Provider<bool>((ref) => true);

final recorderProvider = NotifierProvider<RecorderController, RecorderState>(
  RecorderController.new,
);

enum GpsSignal { none, searching, weak, good }

enum RecorderIssue {
  permissionDenied,
  permissionDeniedForever,
  locationOff,
  unsupported,
  failedToStart,
  saveFailed,
}

typedef RoutePoint = ({double lat, double lon});

class LiveMetrics {
  const LiveMetrics({
    this.distanceM = 0,
    this.movingMs = 0,
    this.elapsedMs = 0,
    this.currentSpeedMps,
    this.maxSpeedMps = 0,
    this.elevationGainM = 0,
  });

  final double distanceM;
  final int movingMs;
  final int elapsedMs;
  final double? currentSpeedMps;
  final double maxSpeedMps;
  final double elevationGainM;

  double get averageSpeedMps =>
      movingMs > 0 ? distanceM / (movingMs / 1000) : 0;
}

class RecorderState {
  const RecorderState({
    this.phase = RecordingState.idle,
    this.activityId,
    this.startedAt,
    this.metrics = const LiveMetrics(),
    this.signal = GpsSignal.none,
    this.accuracyM,
    this.route = const [],
    this.position,
    this.issue,
    this.recovered = false,
    this.finishedActivityId,
  });

  final RecordingState phase;
  final String? activityId;
  final DateTime? startedAt;
  final LiveMetrics metrics;
  final GpsSignal signal;
  final double? accuracyM;

  /// Smoothed accepted positions, thinned to one every few metres for drawing.
  final List<RoutePoint> route;

  /// Latest raw position (shown as the "you are here" dot).
  final RoutePoint? position;
  final RecorderIssue? issue;

  /// True when this session was restored after the app was closed mid-ride.
  final bool recovered;

  /// Set once when a ride has been saved, so the UI can open its summary.
  final String? finishedActivityId;

  bool get isActive => phase.isActive;

  RecorderState copyWith({
    RecordingState? phase,
    LiveMetrics? metrics,
    GpsSignal? signal,
    double? accuracyM,
    List<RoutePoint>? route,
    RoutePoint? position,
    RecorderIssue? issue,
    bool clearIssue = false,
  }) => RecorderState(
    phase: phase ?? this.phase,
    activityId: activityId,
    startedAt: startedAt,
    metrics: metrics ?? this.metrics,
    signal: signal ?? this.signal,
    accuracyM: accuracyM ?? this.accuracyM,
    route: route ?? this.route,
    position: position ?? this.position,
    issue: clearIssue ? null : (issue ?? this.issue),
    recovered: recovered,
    finishedActivityId: finishedActivityId,
  );
}

/// "Morning ride", "Evening ride", … from the local start time.
String defaultActivityTitle(DateTime start) {
  final h = start.toLocal().hour;
  final part = h >= 5 && h < 12
      ? 'Morning'
      : h >= 12 && h < 17
      ? 'Afternoon'
      : h >= 17 && h < 21
      ? 'Evening'
      : 'Night';
  return '$part ride';
}

/// Orchestrates one recording: permissions → location stream → raw sample
/// persistence (batched) → live [TrackProcessor] → final replay and save.
///
/// The UI only calls [start], [pause], [resume], [finish], [discard] and
/// reads [RecorderState]; no GPS logic lives in widgets.
class RecorderController extends Notifier<RecorderState> {
  static final _log = Logger('recorder');

  /// Raw samples are written every this many fixes …
  static const flushEvery = 5;

  /// … or after this long, whichever comes first.
  static const flushIntervalMs = 2000;

  /// Route points closer than this to the previous one are not drawn.
  static const routeSpacingM = 5.0;

  late RecordingStateMachine _machine;
  TrackProcessor? _processor;
  StreamSubscription<GpsFix>? _sub;
  Timer? _ticker;
  final List<LocationSample> _buffer = [];
  Future<void> _writes = Future<void>.value();
  int _nextSeq = 0;
  int _lastFlushMs = 0;
  DateTime? _startedAt;
  String? _activityId;

  RecordingRepository get _repo => ref.read(recordingRepositoryProvider);
  LocationSource get _source => ref.read(locationSourceProvider);
  GpsConfig get _config => ref.read(gpsConfigProvider);
  DateTime _now() => ref.read(clockProvider)();

  @override
  RecorderState build() {
    _machine = RecordingStateMachine();
    ref.onDispose(_teardown);
    Future.microtask(_recover);
    return const RecorderState();
  }

  void _teardown() {
    _sub?.cancel();
    _sub = null;
    _ticker?.cancel();
    _ticker = null;
  }

  // -- commands ----------------------------------------------------------------

  Future<void> start() async {
    if (!_machine.canStart) return;
    _machine.start();
    state = RecorderState(phase: _machine.state, signal: GpsSignal.searching);

    final access = await _safeAccess();
    if (!ref.mounted) return;
    if (access != LocationAccess.granted) {
      _machine.cancel();
      state = RecorderState(issue: _issueFor(access));
      return;
    }
    try {
      await _source.requestNotificationPermission();
    } on Exception catch (e) {
      _log.info('Notification permission not requested: $e');
    }

    final now = _now();
    final id = const Uuid().v7();
    try {
      await _repo.createActivity(
        id: id,
        userId: ref.read(currentUserIdProvider),
        title: defaultActivityTitle(now),
        start: now,
        visibility:
            (ref.read(preferencesProvider).value?.defaultVisibility ??
                    ActivityVisibility.followers)
                .name,
      );
    } on Object catch (e, s) {
      _log.severe('Could not create activity', e, s);
      if (!ref.mounted) return;
      _machine.cancel();
      state = const RecorderState(issue: RecorderIssue.failedToStart);
      return;
    }
    if (!ref.mounted) return;

    _activityId = id;
    _startedAt = now;
    _nextSeq = 0;
    _buffer.clear();
    _lastFlushMs = now.millisecondsSinceEpoch;
    _processor = TrackProcessor(_config);
    _machine.beginRecording();
    state = RecorderState(
      phase: _machine.state,
      activityId: id,
      startedAt: now,
      signal: GpsSignal.searching,
    );
    _listen();
    _startTicker();
  }

  Future<void> pause() async {
    final id = _activityId;
    final processor = _processor;
    if (!_machine.canPause || id == null || processor == null) return;
    final event = RecordingEvent(
      kind: RecordingEventKind.pause,
      timestampMs: _now().millisecondsSinceEpoch,
      beforeSeq: _nextSeq,
    );
    processor.apply(event);
    _machine.pause();
    state = state.copyWith(phase: _machine.state, metrics: _metrics(null));
    await flush();
    await _write(() => _repo.addEvent(id, event));
  }

  Future<void> resume() async {
    final id = _activityId;
    final processor = _processor;
    if (!_machine.canResume || id == null || processor == null) return;
    if (_sub == null) {
      // Recovered session or retry after a failed save: restart the stream.
      final access = await _safeAccess();
      if (!ref.mounted) return;
      if (access != LocationAccess.granted) {
        state = state.copyWith(issue: _issueFor(access));
        return;
      }
      _listen();
    }
    final event = RecordingEvent(
      kind: RecordingEventKind.resume,
      timestampMs: _now().millisecondsSinceEpoch,
      beforeSeq: _nextSeq,
    );
    processor.apply(event);
    _machine.resume();
    state = state.copyWith(phase: _machine.state, clearIssue: true);
    await _write(() => _repo.addEvent(id, event));
  }

  /// Stops recording, recomputes everything from the stored raw samples (so
  /// the saved result is exactly reproducible) and saves it. Returns the
  /// activity id, or null if saving failed (the ride stays recoverable).
  Future<String?> finish() async {
    final id = _activityId;
    final startedAt = _startedAt;
    if (!_machine.canFinish || id == null || startedAt == null) return null;
    _machine.finish();
    state = state.copyWith(phase: _machine.state);
    await _sub?.cancel();
    _sub = null;
    _ticker?.cancel();
    await flush();
    await _writes;

    final end = _now();
    try {
      final samples = await _repo.loadSamples(id);
      final events = await _repo.loadEvents(id);
      final processed = replay(samples, events, _config);
      final summary = processed.summary(
        startMs: startedAt.millisecondsSinceEpoch,
        endMs: end.millisecondsSinceEpoch,
      );
      await _repo.finish(
        activityId: id,
        end: end,
        summary: summary,
        points: processed.points,
        samplesBySeq: {for (final s in samples) s.seq: s},
        gpsConfigVersion: _config.version,
      );
    } on Object catch (e, s) {
      _log.severe('Saving the ride failed', e, s);
      if (!ref.mounted) return null;
      // Nothing is lost: raw samples are stored. Let the user retry.
      _machine = RecordingStateMachine(RecordingState.paused);
      state = state.copyWith(
        phase: _machine.state,
        issue: RecorderIssue.saveFailed,
      );
      return null;
    }
    if (!ref.mounted) return id;
    _machine.markFinished();
    _clearSession();
    state = RecorderState(
      phase: RecordingState.finished,
      finishedActivityId: id,
    );
    // Upload now if signed in and online; otherwise the outbox keeps it.
    ref.read(activitySyncServiceProvider).syncPending().ignore();
    return id;
  }

  /// Deletes the unfinished recording. The UI asks for confirmation first.
  Future<void> discard() async {
    if (!_machine.canDiscard) return;
    await _sub?.cancel();
    _sub = null;
    _ticker?.cancel();
    _buffer.clear();
    await _writes;
    final id = _activityId;
    if (id != null) await _repo.discard(id);
    if (!ref.mounted) return;
    _machine.discard();
    _clearSession();
    _machine = RecordingStateMachine();
    state = const RecorderState();
  }

  /// The UI has shown the summary of a finished ride; get ready for the next.
  void acknowledgeFinished() {
    if (_machine.state != RecordingState.finished) return;
    _machine = RecordingStateMachine();
    state = const RecorderState();
  }

  void dismissIssue() => state = state.copyWith(clearIssue: true);

  Future<void> openSettingsFor(RecorderIssue issue) =>
      issue == RecorderIssue.locationOff
      ? _source.openLocationSettings()
      : _source.openAppSettings();

  /// Writes buffered raw samples now (also called when the app goes to the
  /// background, so an OS kill loses at most the last second or two).
  Future<void> flush() {
    final id = _activityId;
    if (id == null || _buffer.isEmpty) return _writes;
    final batch = List<LocationSample>.of(_buffer);
    _buffer.clear();
    _lastFlushMs = _now().millisecondsSinceEpoch;
    return _write(
      () => _repo.appendSamples(id, batch),
      onError: () {
        _buffer.insertAll(0, batch); // keep them for the next attempt
      },
    );
  }

  // -- internals ---------------------------------------------------------------

  /// Serialises database writes so samples and events land in order.
  Future<void> _write(Future<void> Function() op, {void Function()? onError}) {
    _writes = _writes.then((_) => op()).catchError((Object e, StackTrace s) {
      _log.severe('Recording write failed', e, s);
      onError?.call();
    });
    return _writes;
  }

  Future<LocationAccess> _safeAccess() async {
    try {
      return await _source.ensureAccess();
    } on Object catch (e) {
      _log.warning('Location access check failed: $e');
      return LocationAccess.unsupported;
    }
  }

  static RecorderIssue _issueFor(LocationAccess access) => switch (access) {
    LocationAccess.denied => RecorderIssue.permissionDenied,
    LocationAccess.deniedForever => RecorderIssue.permissionDeniedForever,
    LocationAccess.serviceDisabled => RecorderIssue.locationOff,
    LocationAccess.unsupported ||
    LocationAccess.granted => RecorderIssue.unsupported,
  };

  void _listen() {
    _sub = _source.fixes().listen(
      _onFix,
      onError: (Object e) {
        _log.warning('Location stream error: $e');
        if (ref.mounted) state = state.copyWith(signal: GpsSignal.none);
      },
    );
  }

  void _startTicker() {
    _ticker?.cancel();
    if (!ref.read(recorderTickerEnabledProvider)) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!ref.mounted || _startedAt == null) return;
      state = state.copyWith(metrics: _metrics(state.metrics.currentSpeedMps));
    });
  }

  void _onFix(GpsFix f) {
    final processor = _processor;
    if (processor == null || _activityId == null) return;
    final nowMs = _now().millisecondsSinceEpoch;
    final sample = LocationSample(
      seq: _nextSeq++,
      timestampMs: f.timestampMs,
      latitude: f.latitude,
      longitude: f.longitude,
      altitude: f.altitude,
      horizontalAccuracy: f.horizontalAccuracy,
      verticalAccuracy: f.verticalAccuracy,
      speed: f.speed,
      speedAccuracy: f.speedAccuracy,
      receivedAtMs: nowMs,
    );
    _buffer.add(sample);
    final point = processor.add(sample);
    if (_buffer.length >= flushEvery ||
        nowMs - _lastFlushMs >= flushIntervalMs) {
      unawaited(flush());
    }

    final accuracy = f.horizontalAccuracy;
    final signal = accuracy != null && accuracy <= 15
        ? GpsSignal.good
        : GpsSignal.weak;
    state = state.copyWith(
      signal: signal,
      accuracyM: accuracy,
      position: (lat: f.latitude, lon: f.longitude),
      route: _extendRoute(state.route, point),
      metrics: _metrics(
        point.status == PointStatus.accepted
            ? point.speedMps
            : state.metrics.currentSpeedMps,
      ),
    );
  }

  LiveMetrics _metrics(double? currentSpeed) {
    final p = _processor;
    final start = _startedAt;
    final elapsed = start == null ? 0 : _now().difference(start).inMilliseconds;
    return LiveMetrics(
      distanceM: p?.distanceM ?? 0,
      movingMs: p?.movingMs ?? 0,
      elapsedMs: elapsed < 0 ? 0 : elapsed,
      currentSpeedMps: _machine.state == RecordingState.paused
          ? null
          : currentSpeed,
      maxSpeedMps: p?.maxSpeedMps ?? 0,
      elevationGainM: p?.elevationGainM ?? 0,
    );
  }

  static List<RoutePoint> _extendRoute(
    List<RoutePoint> route,
    ProcessedPoint point,
  ) {
    final lat = point.smoothedLatitude;
    final lon = point.smoothedLongitude;
    if (point.status != PointStatus.accepted || lat == null || lon == null) {
      return route;
    }
    if (route.isNotEmpty) {
      final last = route.last;
      if (haversineM(last.lat, last.lon, lat, lon) < routeSpacingM) {
        return route;
      }
    }
    return List.unmodifiable([...route, (lat: lat, lon: lon)]);
  }

  void _clearSession() {
    _processor = null;
    _activityId = null;
    _startedAt = null;
    _nextSeq = 0;
    _buffer.clear();
    _ticker?.cancel();
  }

  /// Restores a session left behind by a crash or OS kill as *paused*, so the
  /// user decides whether to resume, finish or discard it.
  Future<void> _recover() async {
    if (_machine.state != RecordingState.idle) return;
    final InterruptedSession? session;
    try {
      session = await _repo.findInterrupted();
    } on Object catch (e) {
      _log.warning('Recovery check failed: $e');
      return;
    }
    if (session == null || !ref.mounted) return;
    if (_machine.state != RecordingState.idle) return; // user started meanwhile

    final id = session.activity.id;
    final processor = replay(session.samples, session.events, _config);
    _activityId = id;
    _startedAt = session.activity.startTime;
    _nextSeq = session.nextSeq;
    _processor = processor;
    if (!processor.isPaused) {
      final event = RecordingEvent(
        kind: RecordingEventKind.pause,
        timestampMs: _now().millisecondsSinceEpoch,
        beforeSeq: _nextSeq,
      );
      processor.apply(event);
      await _write(() => _repo.addEvent(id, event));
      if (!ref.mounted) return;
    }
    _machine.recoverInterrupted();
    var route = const <RoutePoint>[];
    for (final p in processor.points) {
      route = _extendRoute(route, p);
    }
    state = RecorderState(
      phase: _machine.state,
      activityId: id,
      startedAt: _startedAt,
      metrics: _metrics(null),
      route: route,
      recovered: true,
    );
    _startTicker();
  }
}
