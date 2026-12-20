import 'package:material_ui/material_ui.dart';

/// The four moods of the day. The whole UI (colors, ordering, greeting)
/// adapts to the current phase.
enum DayPhase {
  dawn('Dawn', Icons.wb_twilight),
  day('Day', Icons.wb_sunny_rounded),
  dusk('Dusk', Icons.wb_twilight),
  night('Night', Icons.nightlight_round);

  const DayPhase(this.label, this.icon);

  final String label;
  final IconData icon;

  bool get isDark => this == dusk || this == night;

  /// Dawn 5–9, Day 9–17, Dusk 17–20, Night 20–5.
  static DayPhase at(DateTime t) {
    final h = t.hour;
    if (h >= 5 && h < 9) return dawn;
    if (h >= 9 && h < 17) return day;
    if (h >= 17 && h < 20) return dusk;
    return night;
  }
}

String greetingFor(DateTime t) {
  final h = t.hour;
  if (h >= 5 && h < 12) return 'Good morning';
  if (h >= 12 && h < 17) return 'Good afternoon';
  if (h >= 17 && h < 21) return 'Good evening';
  return 'Time to wind down';
}
