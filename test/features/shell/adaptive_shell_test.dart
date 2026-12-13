import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:goti/core/design/theme.dart';
import 'package:goti/features/shell/adaptive_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/harness.dart';

Widget _app({required bool recordingSupported}) {
  GoRoute page(String path) => GoRoute(
    path: path,
    builder: (context, state) => Scaffold(body: Text('page $path')),
  );
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      page('/profile/settings'),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AdaptiveShell(
          navigationShell: shell,
          recordingSupported: recordingSupported,
        ),
        branches: [
          for (final p in [
            '/home',
            '/explore',
            '/record',
            '/community',
            '/profile',
          ])
            StatefulShellBranch(routes: [page(p)]),
        ],
      ),
    ],
  );
  return MaterialApp.router(
    theme: buildGotiTheme(),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    routerConfig: router,
  );
}

void main() {
  testWidgets('narrow windows use the bottom navigation bar', (tester) async {
    useSurface(tester, width: 400, height: 800);
    await tester.pumpWidget(_app(recordingSupported: true));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));
    await tester.tap(find.text('Explore'));
    await tester.pumpAndSettle();
    expect(find.text('page /explore'), findsOneWidget);
  });

  testWidgets('wide windows use the sidebar; Record hidden without GPS', (
    tester,
  ) async {
    useSurface(tester, width: 1300, height: 900);
    await tester.pumpWidget(_app(recordingSupported: false));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Record'), findsNothing);

    await tester.tap(find.text('Community'));
    await tester.pumpAndSettle();
    expect(find.text('page /community'), findsOneWidget);
  });

  testWidgets('Ctrl+2 opens the second sidebar destination', (tester) async {
    useSurface(tester, width: 1300, height: 900);
    await tester.pumpWidget(_app(recordingSupported: true));
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('page /explore'), findsOneWidget);
  });

  testWidgets('resizing keeps the selected tab', (tester) async {
    useSurface(tester, width: 1300, height: 900);
    await tester.pumpWidget(_app(recordingSupported: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('page /profile'), findsOneWidget);
  });
}
