import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// Design tokens from the Figma "Design system" page.
class C {
  static const canvas = Color(0xFF17181A);
  static const surface = Color(0xFF1F2023);
  static const raised = Color(0xFF28292D);
  static const line = Color(0xFF303135);
  static const text = Color(0xFFECECEE);
  static const secondary = Color(0xFFA3A4AA);
  static const meta = Color(0xFFA1A3AB);
  static const accent = Color(0xFF5B8DEF);
  static const onAccent = Color(0xFF0E1420);
  static const success = Color(0xFF4FB286);
  static const warning = Color(0xFFD9A23F);
  static const error = Color(0xFFF17E78);
}

const kFont = 'Schibsted Grotesk';
const _tab = [FontFeature.tabularFigures()];

TextStyle _t(double size, FontWeight w, Color c) => TextStyle(
  fontFamily: kFont,
  fontSize: size,
  fontWeight: w,
  color: c,
  height: 1.3,
);

class T {
  static final title = _t(28, FontWeight.w600, C.text);
  static final section = _t(20, FontWeight.w600, C.text);
  static final row = _t(16, FontWeight.w500, C.text);
  static final body = _t(16, FontWeight.w400, C.text);
  static final sec = _t(14, FontWeight.w400, C.secondary);
  static final secText = _t(14, FontWeight.w400, C.text);
  static final label = _t(14, FontWeight.w500, C.text);
  static final meta = _t(12, FontWeight.w400, C.meta);

  /// Tabular figures for times, speeds and sizes that line up in columns.
  static TextStyle tab(TextStyle s) => s.copyWith(fontFeatures: _tab);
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
    splashFactory: NoSplash.splashFactory,
    highlightColor: C.raised,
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
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: C.line),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: C.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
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
