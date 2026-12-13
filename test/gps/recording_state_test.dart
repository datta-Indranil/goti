import 'package:flutter_test/flutter_test.dart';
import 'package:goti/gps/domain/recording_state.dart';

void main() {
  test('happy path: start, record, pause, resume, finish', () {
    final m = RecordingStateMachine();
    m.start();
    expect(m.state, RecordingState.acquiring);
    m.beginRecording();
    m.pause();
    expect(m.canResume, isTrue);
    m.resume();
    m.finish();
    expect(m.state, RecordingState.finishing);
    m.markFinished();
    expect(m.state, RecordingState.finished);
    expect(m.canDiscard, isFalse);
  });

  test('illegal transitions throw', () {
    final m = RecordingStateMachine();
    expect(m.pause, throwsStateError);
    expect(m.finish, throwsStateError);
    m.start();
    expect(m.resume, throwsStateError);
    m.cancel();
    expect(m.state, RecordingState.idle);
  });

  test('discard is possible from any active state, after confirmation', () {
    for (final setup in <void Function(RecordingStateMachine)>[
      (m) => m.start(),
      (m) => m
        ..start()
        ..beginRecording(),
      (m) => m
        ..start()
        ..beginRecording()
        ..pause(),
    ]) {
      final m = RecordingStateMachine();
      setup(m);
      m.discard();
      expect(m.state, RecordingState.discarded);
    }
  });

  test('an interrupted session is recovered as paused', () {
    final m = RecordingStateMachine()..recoverInterrupted();
    expect(m.state, RecordingState.paused);
    expect(m.canFinish, isTrue);
  });
}
