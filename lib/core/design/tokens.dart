import 'dart:ui' show Color, FontFeature;

/// GOTI design tokens. See docs/DESIGN_SYSTEM.md for rationale and contrast
/// measurements.
abstract final class GotiColors {
  static const bg = Color(0xFF101010);
  static const bgRaised = Color(0xFF191919);
  static const card = Color(0xFF222222);
  static const cardHover = Color(0xFF2A2A2A);
  static const divider = Color(0xFF303030);
  static const textPrimary = Color(0xFFFFFFFF);
  static const textSecondary = Color(0xFFA5A5A5);
  static const accent = Color(0xFFFC5A18);
  static const accentPressed = Color(0xFFE04A0D);
  static const accentMuted = Color(0x29FC5A18); // 16 % accent on dark
  /// Text on orange: white fails WCAG AA (3.2:1); near-black passes (6.0:1).
  static const onAccent = Color(0xFF101010);
  static const success = Color(0xFF43C77A);
  static const warning = Color(0xFFF5B83D);
  static const danger = Color(0xFFFF5A5F);
}

abstract final class GotiSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
  static const xxxl = 48.0;

  static const gutterMobile = 16.0;
  static const gutterDesktop = 24.0;
}

abstract final class GotiRadius {
  static const sm = 8.0;
  static const md = 14.0;
  static const lg = 20.0;
  static const pill = 999.0;
}

abstract final class GotiMotion {
  static const fast = Duration(milliseconds: 150);
  static const normal = Duration(milliseconds: 250);
}

/// Layout breakpoints (logical pixels).
abstract final class GotiBreakpoints {
  /// At or above this width the app uses the desktop sidebar layout.
  static const sidebar = 840.0;

  /// At or above this width a right-hand context panel is shown.
  static const contextPanel = 1200.0;

  /// Maximum width of single-column content (forms, settings).
  static const readableWidth = 560.0;
}

const tabularFigures = [FontFeature.tabularFigures()];
