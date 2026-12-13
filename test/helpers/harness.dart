import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:goti/core/design/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Wraps [child] in GOTI's theme and a ProviderScope with [overrides].
Widget harness(Widget child, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: buildGotiTheme(),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: child,
    ),
  );
}

/// Uses a tall logical surface so whole forms are laid out without scrolling.
void useSurface(
  WidgetTester tester, {
  double width = 800,
  double height = 1600,
}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
