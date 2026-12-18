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
}
