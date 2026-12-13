import 'dart:async';

/// Maps each event of [source] to a stream and forwards only the latest one,
/// cancelling the previous. (`asyncExpand` would wait for the previous inner
/// stream to finish, which a database watch stream never does.)
Stream<R> switchMap<T, R>(Stream<T> source, Stream<R> Function(T) inner) {
  late StreamController<R> controller;
  StreamSubscription<T>? outer;
  StreamSubscription<R>? current;
  controller = StreamController<R>(
    onListen: () {
      outer = source.listen(
        (event) {
          current?.cancel();
          current = inner(event)
              .listen(controller.add, onError: controller.addError);
        },
        onError: controller.addError,
        onDone: () async {
          await current?.asFuture<void>().catchError((_) {});
          await controller.close();
        },
      );
    },
    onPause: () {
      outer?.pause();
      current?.pause();
    },
    onResume: () {
      outer?.resume();
      current?.resume();
    },
    onCancel: () async {
      await current?.cancel();
      await outer?.cancel();
    },
  );
  return controller.stream;
}

/// Emits [combine] of the latest values of [a] and [b] once both have
/// emitted, and again whenever either changes.
Stream<R> combineLatest2<A, B, R>(
  Stream<A> a,
  Stream<B> b,
  R Function(A, B) combine,
) {
  late StreamController<R> controller;
  StreamSubscription<A>? subA;
  StreamSubscription<B>? subB;
  A? lastA;
  B? lastB;
  var hasA = false, hasB = false;
  void emit() {
    if (hasA && hasB) controller.add(combine(lastA as A, lastB as B));
  }

  controller = StreamController<R>(
    onListen: () {
      subA = a.listen((v) {
        lastA = v;
        hasA = true;
        emit();
      }, onError: controller.addError);
      subB = b.listen((v) {
        lastB = v;
        hasB = true;
        emit();
      }, onError: controller.addError);
    },
    onPause: () {
      subA?.pause();
      subB?.pause();
    },
    onResume: () {
      subA?.resume();
      subB?.resume();
    },
    onCancel: () async {
      await subA?.cancel();
      await subB?.cancel();
    },
  );
  return controller.stream;
}
