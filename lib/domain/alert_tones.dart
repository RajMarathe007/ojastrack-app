/// A sound an alert can ring with: the app's own tones (made by
/// tool/make_tones.dart), or a buzz with no sound.
enum AlertTone {
  chime('Chime', 'Two bright notes', 1600),
  drop('Water drop', 'Two drops of water', 900),
  marimba('Marimba', 'Three wooden notes', 1000),
  bell('Bell', 'A small bell, fading slowly', 2400),
  pulse('Pulse', 'Two rounds of beeps', 1350),
  rise('Rise', 'Three notes going up', 1400),
  spark('Spark', 'A quick bright run', 1200),
  vibrate('Vibrate only', 'A buzz, no sound', 720);

  const AlertTone(this.label, this.description, this.ms);

  final String label;
  final String description;

  /// About how long it plays (a buzz lasts as long as its kind's pattern:
  /// see AlertChannel.buzz).
  final int ms;

  /// Its sound file, named the same in res/raw (Android) and web/tones
  /// (the browser preview); null for vibrate.
  String? get file => this == vibrate ? null : 'ojas_tone_$name';

  /// Whether it makes a sound.
  bool get rings => this != vibrate;

  static AlertTone? byName(String? name) => values.where((t) => t.name == name).firstOrNull;
}
