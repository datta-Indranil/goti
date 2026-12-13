import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/streams.dart';

void main() {
  test(
    'switchMap follows the latest inner stream and cancels the old one',
    () async {
      final outer = StreamController<int>();
      final inners = <StreamController<String>>[];
      var cancelled = 0;
      final values = <String>[];
      final sub = switchMap(outer.stream, (int i) {
        final c = StreamController<String>(onCancel: () => cancelled++);
        inners.add(c);
        return c.stream;
      }).listen(values.add);

      outer.add(1);
      await pumpEventQueue();
      inners[0].add('a1');
      outer.add(2);
      await pumpEventQueue();
      inners[0].add('a2'); // old inner: ignored
      inners[1].add('b1');
      await pumpEventQueue();
      expect(values, ['a1', 'b1']);
      expect(cancelled, 1);
      await sub.cancel();
      expect(cancelled, 2);
    },
  );

  test('combineLatest2 waits for both, then re-emits on either', () async {
    final a = StreamController<int>();
    final b = StreamController<String>();
    final out = <String>[];
    final sub = combineLatest2(
      a.stream,
      b.stream,
      (int x, String y) => '$x$y',
    ).listen(out.add);
    a.add(1);
    await pumpEventQueue();
    expect(out, isEmpty);
    b.add('x');
    a.add(2);
    b.add('y');
    await pumpEventQueue();
    expect(out, ['1x', '2x', '2y']);
    await sub.cancel();
  });
}
