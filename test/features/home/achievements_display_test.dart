import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/full_app.dart';

void main() {
  testWidgets('Home shows the latest achievements', (tester) async {
    await pumpFullApp(tester, location: '/home', size: const Size(400, 2000));
    expect(find.text('ACHIEVEMENTS'), findsOneWidget);
    expect(find.text('First ride'), findsOneWidget);
  });

  testWidgets('the ride that earned an achievement says so', (tester) async {
    // ride-4 is the oldest seeded ride.
    await pumpFullApp(
      tester,
      location: '/activity/ride-4',
      size: const Size(400, 3000),
    );
    expect(find.text('New on this ride'), findsOneWidget);
    expect(find.text('First ride'), findsOneWidget);
  });

  testWidgets('a later ride does not repeat it', (tester) async {
    await pumpFullApp(
      tester,
      location: '/activity/ride-0',
      size: const Size(400, 3000),
    );
    expect(find.text('First ride'), findsNothing);
  });
}
