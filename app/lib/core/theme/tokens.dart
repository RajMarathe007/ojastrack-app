import 'package:material_ui/material_ui.dart';

import '../../domain/settings.dart';
import '../time/day_phase.dart';

/// Kadence design tokens that change with the time of day. Because they
/// implement [lerp], the app blends smoothly from one phase to the next.
@immutable
class KadenceTokens extends ThemeExtension<KadenceTokens> {
  const KadenceTokens({
    required this.gradient,
    required this.ink,
    required this.inkMuted,
    required this.glassFill,
    required this.glassBorder,
    required this.glow,
    required this.track,
  });

  /// Tokens for a theme pack. Only Living Sky changes with the time of day.
  factory KadenceTokens.forPack(ThemePack pack, DayPhase phase) => switch (pack) {
        ThemePack.livingSky => KadenceTokens.forPhase(phase),
        ThemePack.aurora => KadenceTokens(
            gradient: const [Color(0xFF050A1A), Color(0xFF0A1430), Color(0xFF050816)],
            ink: const Color(0xFFEAF6FF),
            inkMuted: const Color(0xFF93A8C6),
            glassFill: Colors.white.withValues(alpha: 0.06),
            glassBorder: Colors.white.withValues(alpha: 0.12),
            glow: const Color(0xFF2EE6C5),
            track: Colors.white.withValues(alpha: 0.10),
          ),
        ThemePack.amoled => KadenceTokens(
            gradient: const [Colors.black, Colors.black, Colors.black],
            ink: const Color(0xFFF5F5F7),
            inkMuted: const Color(0xFF8E8E99),
            glassFill: Colors.white.withValues(alpha: 0.055),
            glassBorder: Colors.white.withValues(alpha: 0.10),
            glow: const Color(0xFF7C5CFF),
            track: Colors.white.withValues(alpha: 0.10),
          ),
        ThemePack.paper => KadenceTokens(
            gradient: const [Color(0xFFFBF8F3), Color(0xFFF5F0E8), Color(0xFFEFE9DF)],
            ink: const Color(0xFF23201B),
            inkMuted: const Color(0xFF7B7468),
            glassFill: Colors.white.withValues(alpha: 0.72),
            glassBorder: const Color(0xFF23201B).withValues(alpha: 0.07),
            glow: const Color(0xFFFF9F1C),
            track: const Color(0xFF23201B).withValues(alpha: 0.08),
          ),
      };

  factory KadenceTokens.forPhase(DayPhase phase) => switch (phase) {
        DayPhase.dawn => KadenceTokens(
            gradient: const [Color(0xFFFFE1D0), Color(0xFFF7D2EA), Color(0xFFD8D3FF)],
            ink: const Color(0xFF1F1B2E),
            inkMuted: const Color(0xFF6B6482),
            glassFill: Colors.white.withValues(alpha: 0.50),
            glassBorder: Colors.white.withValues(alpha: 0.75),
            glow: const Color(0xFFFF8FA3),
            track: const Color(0xFF1F1B2E).withValues(alpha: 0.10),
          ),
        DayPhase.day => KadenceTokens(
            gradient: const [Color(0xFFD6F0FF), Color(0xFFE4F7EF), Color(0xFFF3F1FF)],
            ink: const Color(0xFF132036),
            inkMuted: const Color(0xFF5A6782),
            glassFill: Colors.white.withValues(alpha: 0.58),
            glassBorder: Colors.white.withValues(alpha: 0.85),
            glow: const Color(0xFF1FB6FF),
            track: const Color(0xFF132036).withValues(alpha: 0.10),
          ),
        DayPhase.dusk => KadenceTokens(
            gradient: const [Color(0xFFE2724E), Color(0xFF953C82), Color(0xFF281A52)],
            ink: const Color(0xFFFFF5EF),
            inkMuted: const Color(0xFFF0CFE0),
            glassFill: const Color(0xFF1A0F33).withValues(alpha: 0.28),
            glassBorder: Colors.white.withValues(alpha: 0.18),
            glow: const Color(0xFFFFB067),
            track: Colors.white.withValues(alpha: 0.14),
          ),
        DayPhase.night => KadenceTokens(
            gradient: const [Color(0xFF0D1230), Color(0xFF151B42), Color(0xFF06081A)],
            ink: const Color(0xFFEEF0FF),
            inkMuted: const Color(0xFF9AA0C8),
            glassFill: Colors.white.withValues(alpha: 0.06),
            glassBorder: Colors.white.withValues(alpha: 0.12),
            glow: const Color(0xFF7C5CFF),
            track: Colors.white.withValues(alpha: 0.10),
          ),
      };

  /// Background gradient, top to bottom (3 stops).
  final List<Color> gradient;
  final Color ink;
  final Color inkMuted;
  final Color glassFill;
  final Color glassBorder;
  final Color glow;
  final Color track;

  @override
  KadenceTokens copyWith({
    List<Color>? gradient,
    Color? ink,
    Color? inkMuted,
    Color? glassFill,
    Color? glassBorder,
    Color? glow,
    Color? track,
  }) =>
      KadenceTokens(
        gradient: gradient ?? this.gradient,
        ink: ink ?? this.ink,
        inkMuted: inkMuted ?? this.inkMuted,
        glassFill: glassFill ?? this.glassFill,
        glassBorder: glassBorder ?? this.glassBorder,
        glow: glow ?? this.glow,
        track: track ?? this.track,
      );

  @override
  KadenceTokens lerp(ThemeExtension<KadenceTokens>? other, double t) {
    if (other is! KadenceTokens) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return KadenceTokens(
      gradient: [
        for (var i = 0; i < gradient.length; i++) l(gradient[i], other.gradient[i]),
      ],
      ink: l(ink, other.ink),
      inkMuted: l(inkMuted, other.inkMuted),
      glassFill: l(glassFill, other.glassFill),
      glassBorder: l(glassBorder, other.glassBorder),
      glow: l(glow, other.glow),
      track: l(track, other.track),
    );
  }
}

extension KadenceThemeX on BuildContext {
  KadenceTokens get k => Theme.of(this).extension<KadenceTokens>()!;
  TextTheme get text => Theme.of(this).textTheme;
}
