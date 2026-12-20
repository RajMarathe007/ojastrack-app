import 'dart:ui' as ui;

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../time/day_phase.dart';
import 'colors.dart';
import 'tokens.dart';

final _cache = <DayPhase, ThemeData>{};

/// Outfit for display text and numbers, Inter for everything else.
ThemeData kadenceTheme(DayPhase phase) => _cache.putIfAbsent(phase, () => _build(phase));

ThemeData _build(DayPhase phase) {
  final tokens = KadenceTokens.forPhase(phase);
  final scheme = ColorScheme.fromSeed(
    seedColor: KColors.routine,
    brightness: phase.isDark ? Brightness.dark : Brightness.light,
  );
  final base = ThemeData(colorScheme: scheme);
  final body = GoogleFonts.interTextTheme(base.textTheme);
  final display = GoogleFonts.outfitTextTheme(base.textTheme);
  final text = body
      .copyWith(
        displayLarge: display.displayLarge,
        displayMedium: display.displayMedium,
        displaySmall: display.displaySmall,
        headlineLarge: display.headlineLarge,
        headlineMedium: display.headlineMedium,
        headlineSmall: display.headlineSmall,
        titleLarge: display.titleLarge,
      )
      .apply(bodyColor: tokens.ink, displayColor: tokens.ink);

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: Colors.transparent,
    extensions: [tokens],
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: tokens.ink,
      contentTextStyle: GoogleFonts.inter(
        color: phase.isDark ? const Color(0xFF0D1230) : Colors.white,
        fontWeight: FontWeight.w500,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

/// Big, even-width numbers for counters and countdowns.
TextStyle numberStyle(
  BuildContext context,
  double size, {
  FontWeight weight = FontWeight.w700,
  Color? color,
}) =>
    GoogleFonts.outfit(
      fontSize: size,
      fontWeight: weight,
      height: 1.05,
      color: color ?? context.k.ink,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
