import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Farbwelt der "Arena": nächtliche Ägäis, Marmor und Gold.
class ArenaColors {
  static const night = Color(0xFF0E1630);
  static const nightHigh = Color(0xFF1B2A55);
  static const marble = Color(0xFFF3EEE3);
  static const marbleShade = Color(0xFFE2D9C6);
  static const ink = Color(0xFF2A2418);
  static const inkSoft = Color(0xFF6B5F4A);
  static const gold = Color(0xFFE2B84B);
  static const goldGlow = Color(0xFFFFD978);
  static const goldDeep = Color(0xFFB8892B);
  static const laurel = Color(0xFF7FA36B);

  static const terracotta = Color(0xFFD9734E);
  static const aegean = Color(0xFF4FA3D9);
  static const amethyst = Color(0xFF9B7BD9);
  static const olive = Color(0xFFA3A34F);
  static const forks = [terracotta, aegean, amethyst, olive];

  /// Farbe eines Branches: -1 ist der Hauptstrang (Gold), Forks rotieren durch die Palette.
  static Color branch(int index) => index < 0 ? gold : forks[index % forks.length];

  static const background = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [night, nightHigh, night],
    stops: [0, 0.55, 1],
  );
}

class ArenaText {
  static TextStyle heading({double size = 20, Color color = ArenaColors.marble, FontWeight weight = FontWeight.w700}) =>
      GoogleFonts.cinzel(fontSize: size, fontWeight: weight, color: color, letterSpacing: 1.1, height: 1.2);

  /// Kleine, weit gesperrte Versal-Beschriftung ("THE QUESTION", "ROUND IV").
  static TextStyle label({double size = 11, Color color = ArenaColors.gold}) =>
      GoogleFonts.cinzel(fontSize: size, fontWeight: FontWeight.w700, color: color, letterSpacing: 2.4);

  static TextStyle body({double size = 14, Color color = ArenaColors.ink, FontWeight weight = FontWeight.w400}) =>
      GoogleFonts.inter(fontSize: size, color: color, height: 1.4, fontWeight: weight);
}

ThemeData arenaTheme() {
  final base = ThemeData(useMaterial3: true, brightness: Brightness.dark);
  final scheme = ColorScheme.fromSeed(
    seedColor: ArenaColors.gold,
    brightness: Brightness.dark,
    primary: ArenaColors.gold,
    onPrimary: ArenaColors.ink,
    secondary: ArenaColors.laurel,
    error: ArenaColors.terracotta,
    surface: ArenaColors.night,
    onSurface: ArenaColors.marble,
  );
  final buttonText = ArenaText.label(size: 13, color: ArenaColors.ink);
  OutlineInputBorder border(Color c, [double w = 1.2]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: w));

  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: ArenaColors.night,
    textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(
      bodyColor: ArenaColors.marble,
      displayColor: ArenaColors.marble,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: ArenaColors.marble,
      titleTextStyle: ArenaText.heading(size: 18),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ArenaColors.gold,
        foregroundColor: ArenaColors.ink,
        textStyle: buttonText,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ArenaColors.gold,
        side: const BorderSide(color: ArenaColors.gold, width: 1.5),
        textStyle: buttonText,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: ArenaColors.gold, textStyle: buttonText),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: ArenaColors.marble.withValues(alpha: 0.06),
      labelStyle: ArenaText.body(color: ArenaColors.marble.withValues(alpha: 0.7)),
      hintStyle: ArenaText.body(color: ArenaColors.marble.withValues(alpha: 0.4)),
      floatingLabelStyle: ArenaText.label(size: 12),
      counterStyle: ArenaText.body(size: 11, color: ArenaColors.marble.withValues(alpha: 0.5)),
      border: border(ArenaColors.marble.withValues(alpha: 0.25)),
      enabledBorder: border(ArenaColors.marble.withValues(alpha: 0.25)),
      focusedBorder: border(ArenaColors.gold, 2),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: ArenaColors.gold,
      selectionColor: Color(0x66E2B84B),
      selectionHandleColor: ArenaColors.gold,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: ArenaColors.gold,
      inactiveTrackColor: ArenaColors.marble.withValues(alpha: 0.15),
      thumbColor: ArenaColors.goldGlow,
      overlayColor: ArenaColors.gold.withValues(alpha: 0.15),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? ArenaColors.ink : ArenaColors.marble.withValues(alpha: 0.7)),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? ArenaColors.gold : ArenaColors.marble.withValues(alpha: 0.12)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: ArenaColors.nightHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: ArenaColors.gold.withValues(alpha: 0.4)),
      ),
      titleTextStyle: ArenaText.heading(size: 20),
      contentTextStyle: ArenaText.body(color: ArenaColors.marble),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: ArenaColors.nightHigh,
      contentTextStyle: ArenaText.body(color: ArenaColors.marble),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: ArenaColors.gold.withValues(alpha: 0.5)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: ArenaColors.nightHigh,
      textStyle: ArenaText.body(color: ArenaColors.marble),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: ArenaColors.gold.withValues(alpha: 0.3)),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: ArenaColors.gold),
    iconTheme: const IconThemeData(color: ArenaColors.marble),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: ArenaColors.nightHigh,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
  );
}
