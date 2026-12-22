enum ThemePack {
  livingSky('Living Sky', 'Follows the real sun where you are'),
  aurora('Aurora', 'Northern lights, always dark'),
  amoled('AMOLED', 'True black, saves battery'),
  paper('Paper', 'Calm and light all day');

  const ThemePack(this.label, this.description);
  final String label;
  final String description;
}

class SkyPlace {
  const SkyPlace(this.name, this.lat, this.lon);

  final String name;
  final double lat;
  final double lon;
}

/// Places for Living Sky. No GPS needed: the city is enough for sun timing.
const skyPlaces = [
  SkyPlace('Mumbai', 19.0760, 72.8777),
  SkyPlace('Pune', 18.5204, 73.8567),
  SkyPlace('Delhi', 28.6139, 77.2090),
  SkyPlace('Bengaluru', 12.9716, 77.5946),
  SkyPlace('Hyderabad', 17.3850, 78.4867),
  SkyPlace('Chennai', 13.0827, 80.2707),
  SkyPlace('Kolkata', 22.5726, 88.3639),
  SkyPlace('Ahmedabad', 23.0225, 72.5714),
  SkyPlace('Jaipur', 26.9124, 75.7873),
  SkyPlace('Lucknow', 26.8467, 80.9462),
  SkyPlace('Nagpur', 21.1458, 79.0882),
  SkyPlace('Kochi', 9.9312, 76.2673),
];

/// App settings, stored as key/value rows so new settings need no migration.
class KSettings {
  const KSettings({
    required this.pack,
    required this.place,
    required this.quietStartMin,
    required this.quietEndMin,
    this.readerScale = 1,
    this.readerHideAnswers = false,
    this.readAt = const {},
  });

  static final defaults = KSettings(
    pack: ThemePack.livingSky,
    place: skyPlaces.first,
    quietStartMin: 22 * 60 + 30,
    quietEndMin: 6 * 60 + 30,
  );

  static const keyPack = 'theme_pack';
  static const keyPlace = 'sky_place';
  static const keyQuietStart = 'quiet_start';
  static const keyQuietEnd = 'quiet_end';
  static const keyReaderScale = 'reader_scale';
  static const keyReaderHideAnswers = 'reader_hide_answers';

  /// Followed by a track id: the lesson you last read in its notes.
  static const keyReadAt = 'read_at:';

  final ThemePack pack;
  final SkyPlace place;

  /// Quiet hours for alerts (used from Phase 7).
  final int quietStartMin;
  final int quietEndMin;

  /// Text size in the notes reader, 1 = normal.
  final double readerScale;

  /// Quiz mode in the notes reader: answers stay hidden until tapped.
  final bool readerHideAnswers;

  /// Track id → the lesson last read in its notes.
  final Map<String, String> readAt;

  factory KSettings.fromMap(Map<String, String> m) {
    final d = defaults;
    return KSettings(
      pack: ThemePack.values.where((p) => p.name == m[keyPack]).firstOrNull ?? d.pack,
      place: skyPlaces.where((p) => p.name == m[keyPlace]).firstOrNull ?? d.place,
      quietStartMin: int.tryParse(m[keyQuietStart] ?? '') ?? d.quietStartMin,
      quietEndMin: int.tryParse(m[keyQuietEnd] ?? '') ?? d.quietEndMin,
      readerScale: (double.tryParse(m[keyReaderScale] ?? '') ?? 1).clamp(0.8, 1.6),
      readerHideAnswers: m[keyReaderHideAnswers] == 'true',
      readAt: {
        for (final e in m.entries)
          if (e.key.startsWith(keyReadAt)) e.key.substring(keyReadAt.length): e.value,
      },
    );
  }
}
