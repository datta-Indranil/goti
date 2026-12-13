import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Text styles that sit outside Material's type scale (large numerals) plus
/// the scale itself. Every numeric style uses tabular figures.
abstract final class GotiText {
  static const _family = 'Inter';

  static const metricHero = TextStyle(
    fontFamily: _family,
    fontSize: 96,
    height: 1,
    fontWeight: FontWeight.w800,
    letterSpacing: -2,
    color: GotiColors.textPrimary,
    fontFeatures: tabularFigures,
  );

  static const metricLarge = TextStyle(
    fontFamily: _family,
    fontSize: 56,
    height: 60 / 56,
    fontWeight: FontWeight.w700,
    letterSpacing: -1,
    color: GotiColors.textPrimary,
    fontFeatures: tabularFigures,
  );

  static const metric = TextStyle(
    fontFamily: _family,
    fontSize: 22,
    height: 28 / 22,
    fontWeight: FontWeight.w600,
    color: GotiColors.textPrimary,
    fontFeatures: tabularFigures,
  );

  static const metricUnit = TextStyle(
    fontFamily: _family,
    fontSize: 14,
    height: 28 / 14,
    fontWeight: FontWeight.w500,
    color: GotiColors.textSecondary,
  );

  static const headline = TextStyle(
    fontFamily: _family,
    fontSize: 26,
    height: 32 / 26,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    color: GotiColors.textPrimary,
  );

  static const title = TextStyle(
    fontFamily: _family,
    fontSize: 18,
    height: 24 / 18,
    fontWeight: FontWeight.w600,
    color: GotiColors.textPrimary,
  );

  static const body = TextStyle(
    fontFamily: _family,
    fontSize: 15,
    height: 22 / 15,
    fontWeight: FontWeight.w400,
    color: GotiColors.textPrimary,
  );

  static const bodySecondary = TextStyle(
    fontFamily: _family,
    fontSize: 15,
    height: 22 / 15,
    fontWeight: FontWeight.w400,
    color: GotiColors.textSecondary,
  );

  static const label = TextStyle(
    fontFamily: _family,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    color: GotiColors.textSecondary,
  );

  static const overline = TextStyle(
    fontFamily: _family,
    fontSize: 11,
    height: 14 / 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.8,
    color: GotiColors.textSecondary,
  );

  static const button = TextStyle(
    fontFamily: _family,
    fontSize: 16,
    height: 20 / 16,
    fontWeight: FontWeight.w600,
  );
}

ThemeData buildGotiTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: GotiColors.accent,
    onPrimary: GotiColors.onAccent,
    secondary: GotiColors.accent,
    onSecondary: GotiColors.onAccent,
    error: GotiColors.danger,
    onError: GotiColors.bg,
    surface: GotiColors.bg,
    onSurface: GotiColors.textPrimary,
    onSurfaceVariant: GotiColors.textSecondary,
    surfaceContainerLowest: GotiColors.bg,
    surfaceContainerLow: GotiColors.bgRaised,
    surfaceContainer: GotiColors.bgRaised,
    surfaceContainerHigh: GotiColors.card,
    surfaceContainerHighest: GotiColors.card,
    surfaceTint: Colors.transparent,
    outline: GotiColors.divider,
    outlineVariant: GotiColors.divider,
  );

  const textTheme = TextTheme(
    displaySmall: GotiText.metricLarge,
    headlineMedium: GotiText.headline,
    headlineSmall: GotiText.headline,
    titleLarge: GotiText.title,
    titleMedium: GotiText.title,
    titleSmall: GotiText.label,
    bodyLarge: GotiText.body,
    bodyMedium: GotiText.body,
    bodySmall: GotiText.label,
    labelLarge: GotiText.button,
    labelMedium: GotiText.label,
    labelSmall: GotiText.overline,
  );

  final roundedMd = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(GotiRadius.md),
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(GotiRadius.sm),
    borderSide: const BorderSide(color: GotiColors.divider),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    fontFamily: 'Inter',
    textTheme: textTheme,
    scaffoldBackgroundColor: GotiColors.bg,
    canvasColor: GotiColors.bg,
    dividerColor: GotiColors.divider,
    splashFactory: InkRipple.splashFactory,
    appBarTheme: const AppBarThemeData(
      backgroundColor: GotiColors.bg,
      foregroundColor: GotiColors.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: GotiText.title,
    ),
    cardTheme: CardThemeData(
      color: GotiColors.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: roundedMd,
    ),
    dividerTheme: const DividerThemeData(
      color: GotiColors.divider,
      thickness: 1,
      space: 1,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: GotiColors.card,
      labelStyle: GotiText.bodySecondary,
      floatingLabelStyle: GotiText.label,
      hintStyle: GotiText.bodySecondary,
      errorStyle: GotiText.label.copyWith(color: GotiColors.danger),
      errorMaxLines: 3,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: GotiSpace.lg,
        vertical: GotiSpace.md + 2,
      ),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: GotiColors.accent, width: 2),
      ),
      errorBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: GotiColors.danger),
      ),
      focusedErrorBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: GotiColors.danger, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: GotiColors.accent,
        foregroundColor: GotiColors.onAccent,
        disabledBackgroundColor: GotiColors.card,
        disabledForegroundColor: GotiColors.textSecondary,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: GotiSpace.xl),
        textStyle: GotiText.button,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GotiRadius.md),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: GotiColors.textPrimary,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: GotiSpace.xl),
        textStyle: GotiText.button,
        side: const BorderSide(color: GotiColors.divider),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GotiRadius.md),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: GotiColors.accent,
        minimumSize: const Size(48, 48),
        textStyle: GotiText.button.copyWith(fontSize: 15),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      backgroundColor: GotiColors.bgRaised,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => GotiText.label.copyWith(
          fontSize: 11,
          color: states.contains(WidgetState.selected)
              ? GotiColors.accent
              : GotiColors.textSecondary,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? GotiColors.accent
              : GotiColors.textSecondary,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: GotiColors.card,
      contentTextStyle: GotiText.body,
      behavior: SnackBarBehavior.floating,
      shape: roundedMd,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? GotiColors.onAccent
            : GotiColors.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? GotiColors.accent
            : GotiColors.card,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? GotiColors.accent
            : GotiColors.divider,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        textStyle: const WidgetStatePropertyAll(GotiText.button),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        side: const WidgetStatePropertyAll(
          BorderSide(color: GotiColors.divider),
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? GotiColors.onAccent
              : GotiColors.textPrimary,
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? GotiColors.accent
              : GotiColors.card,
        ),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: GotiColors.accent,
      linearTrackColor: GotiColors.card,
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: GotiColors.textSecondary,
      textColor: GotiColors.textPrimary,
      titleTextStyle: GotiText.body,
      subtitleTextStyle: GotiText.label,
      contentPadding: EdgeInsets.symmetric(horizontal: GotiSpace.lg),
      minTileHeight: 56,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: GotiColors.card,
        borderRadius: BorderRadius.circular(GotiRadius.sm),
        border: Border.all(color: GotiColors.divider),
      ),
      textStyle: GotiText.label.copyWith(color: GotiColors.textPrimary),
    ),
  );
}
