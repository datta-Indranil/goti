import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/full_app.dart';

void main() {
  testWidgets('records show the previous record and how it improved', (
    tester,
  ) async {
    await pumpFullApp(
      tester,
      location: '/profile/records',
      size: const Size(400, 2400),
    );
    expect(find.textContaining('Previous: '), findsWidgets);
    final history = find.byTooltip('How this record improved');
    expect(history, findsWidgets);

    await tester.tap(history.first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Newest first'), findsOneWidget);
    expect(find.text('First'), findsOneWidget);
    expect(find.byIcon(Icons.emoji_events), findsOneWidget);
  });

  testWidgets('improvements add up to the times shown', (tester) async {
    await pumpFullApp(
      tester,
      location: '/profile/records',
      size: const Size(400, 2400),
    );
    await tester.tap(find.byTooltip('How this record improved').first);
    await tester.pump(const Duration(milliseconds: 400));

    int secs(String t) {
      final p = t.replaceAll('−', '').split(':').map(int.parse).toList();
      return p.fold(0, (a, b) => a * 60 + b);
    }

    final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
    final times = [for (final t in tiles) secs((t.title! as Text).data!)];
    final deltas = [
      for (final t in tiles)
        if (t.trailing case Text(:final data?) when data != 'First') secs(data),
    ];
    expect(deltas, hasLength(times.length - 1));
    for (var i = 0; i < deltas.length; i++) {
      expect(deltas[i], times[i + 1] - times[i]);
    }
  });
}
