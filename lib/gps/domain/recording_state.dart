/// Lifecycle of one recording (docs/GPS_RECORDING.md §5).
enum RecordingState {
  idle,

  /// Permissions granted, waiting for a usable fix.
  acquiring,
  recording,
  paused,

  /// Stopping location updates and computing final statistics.
  finishing,
  finished,
  discarded;

  bool get isActive =>
      this == acquiring || this == recording || this == paused;
}

/// Guards every transition so the UI cannot, for example, resume a finished
/// ride or finish one that never started. Illegal transitions throw
/// [StateError]; the UI uses the `can…` getters to enable controls.
class RecordingStateMachine {
  RecordingStateMachine([this._state = RecordingState.idle]);

  RecordingState _state;
  RecordingState get state => _state;

  bool get canStart => _state == RecordingState.idle;
  bool get canBeginRecording => _state == RecordingState.acquiring;
  bool get canPause => _state == RecordingState.recording;
  bool get canResume => _state == RecordingState.paused;
  bool get canFinish =>
      _state == RecordingState.recording || _state == RecordingState.paused;
  bool get canDiscard => _state.isActive;

  void _move(bool allowed, RecordingState to, String action) {
    if (!allowed) {
      throw StateError('Cannot $action while ${_state.name}');
    }
    _state = to;
  }

  void start() => _move(canStart, RecordingState.acquiring, 'start');

  /// First good fix arrived, or the user chose to start with a weak signal.
  void beginRecording() =>
      _move(canBeginRecording, RecordingState.recording, 'begin recording');

  /// Back out before any recording started (e.g. permission denied).
  void cancel() =>
      _move(canBeginRecording, RecordingState.idle, 'cancel');

  void pause() => _move(canPause, RecordingState.paused, 'pause');
  void resume() => _move(canResume, RecordingState.recording, 'resume');
  void finish() => _move(canFinish, RecordingState.finishing, 'finish');

  void markFinished() => _move(
    _state == RecordingState.finishing,
    RecordingState.finished,
    'mark finished',
  );

  /// The user confirmed discarding; the caller deletes the rows.
  void discard() => _move(canDiscard, RecordingState.discarded, 'discard');

  /// After a crash, an interrupted session is restored as paused so the user
  /// explicitly chooses to resume, finish or discard it.
  void recoverInterrupted() =>
      _move(canStart, RecordingState.paused, 'recover');
}
