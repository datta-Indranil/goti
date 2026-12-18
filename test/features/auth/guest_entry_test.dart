import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/router/app_gate.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/full_app.dart';

void main() {
  // The whole app with the real router and database: a first-time user who
  // chooses "Use without an account" must land on Home. They used to stay
  // on Sign in (found by the emulator smoke test), because the router lets
  // guests remain on auth screens and the saved choice arrives a moment
  // after the tap.
  testWidgets('"Use without an account" opens Home', (tester) async {
    await pumpFullApp(
      tester,
      location: Routes.signIn,
      size: const Size(400, 900),
      withRides: false,
      guest: false,
    );
    expect(find.text('Use without an account'), findsOneWidget);

    await tester.ensureVisible(find.text('Use without an account'));
    await tester.tap(find.text('Use without an account'));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Back to GOTI'), findsNothing);
    expect(find.text('THIS WEEK'), findsOneWidget);
    expect(find.widgetWithText(NavigationBar, 'Home'), findsOneWidget);
  });
}
