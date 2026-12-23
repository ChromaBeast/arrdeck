import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// Design tokens from the Figma "New Design" page.
class C {
  static const canvas = Color(0xFF101114);
  static const surface = Color(0xFF191B1F);
  static const raised = Color(0xFF24272D);
  static const line = Color(0xFF24272D);
  static const text = Color(0xFFF4F4F6);
  static const secondary = Color(0xFFA9ABB3);
  static const meta = Color(0xFFA9ABB3);
  static const accent = Color(0xFF6E9BFF);
  static const onAccent = Color(0xFF0A1226);
  static const accentSoft = Color(0xFF1C2946);
  static const success = Color(0xFF5CCB99);
  static const successSoft = Color(0xFF15302A);
  static const warning = Color(0xFFF0B75A);
  static const warningSoft = Color(0xFF33281A);
  static const error = Color(0xFFFF8D86);
  static const errorSoft = Color(0xFF371F22);

  /// The tinted background behind a status colour.
  static Color soft(Color c) => switch (c) {
    accent => accentSoft,
    success => successSoft,
    warning => warningSoft,
    error => errorSoft,
    _ => raised,
  };
}

/// Corner radii.
class R {
  static const tile = 14.0;
  static const input = 16.0;
  static const poster = 18.0;
  static const card = 22.0;
  static const hero = 28.0;
  static const sheet = 32.0;
  static const pill = 99.0;
}

const kFont = 'Schibsted Grotesk';

TextStyle _t(double size, FontWeight w, Color c) => TextStyle(
  fontFamily: kFont,
  fontSize: size,
  fontWeight: w,
  color: c,
  height: 1.3,
);

class T {
  static final title = _t(
    34,
    FontWeight.w700,
    C.text,
  ).copyWith(letterSpacing: -0.34);
  static final heading = _t(28, FontWeight.w700, C.text);
  static final section = _t(20, FontWeight.w700, C.text);
  static final row = _t(16, FontWeight.w600, C.text);
  static final body = _t(16, FontWeight.w400, C.text);
  static final sec = _t(14, FontWeight.w400, C.secondary);
  static final secText = _t(14, FontWeight.w400, C.text);
  static final label = _t(14, FontWeight.w600, C.text);
  static final meta = _t(12, FontWeight.w400, C.meta);

  /// Figures that change in place (times, speeds, sizes). This font's tabular
  /// figures also widen the decimal point ("1 . 1 GB"), so they stay off.
  static TextStyle tab(TextStyle s) => s;
  static TextStyle colored(TextStyle s, Color c) => s.copyWith(color: c);
}

const double kBreakpoint = 840;
const double kSidebar = 232;

ThemeData buildTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    fontFamily: kFont,
    scaffoldBackgroundColor: C.canvas,
    canvasColor: C.canvas,
    splashFactory: InkSparkle.splashFactory,
    highlightColor: C.raised.withValues(alpha: 0.4),
    hoverColor: C.raised.withValues(alpha: 0.5),
    focusColor: C.accent.withValues(alpha: 0.28),
    dividerColor: C.line,
    colorScheme: const ColorScheme.dark(
      primary: C.accent,
      onPrimary: C.onAccent,
      surface: C.surface,
      onSurface: C.text,
      error: C.error,
    ),
    textSelectionTheme: const TextSelectionThemeData(cursorColor: C.accent),
    dialogTheme: DialogThemeData(
      backgroundColor: C.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(R.sheet),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: C.surface,
      elevation: 0,
      showDragHandle: false,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(R.sheet)),
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      },
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      fontFamily: kFont,
      bodyColor: C.text,
      displayColor: C.text,
    ),
  );
}
