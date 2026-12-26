import 'alert_tones.dart';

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

/// What OjasTrack alerts you about, and how.
class AlertPrefs {
  const AlertPrefs({
    this.on = true,
    this.activities = true,
    this.leadMin = 5,
    this.water = true,
    this.waterEveryMin = 90,
    this.protein = true,
    this.proteinTimes = const [14 * 60, 20 * 60],
    this.revision = true,
    this.revisionAtMin = 20 * 60 + 30,
    this.timers = true,
    this.quietOn = true,
    this.snoozeMin = 10,
    this.asked = false,
    this.tones = const {},
  });

  static const keyOn = 'alerts_on';
  static const keyActivities = 'alerts_activities';
  static const keyLead = 'alerts_lead';
  static const keyWater = 'alerts_water';
  static const keyWaterEvery = 'alerts_water_every';
  static const keyProtein = 'alerts_protein';
  static const keyProteinTimes = 'alerts_protein_times';
  static const keyRevision = 'alerts_revision';
  static const keyRevisionAt = 'alerts_revision_at';
  static const keyTimers = 'alerts_timers';
  static const keyQuietOn = 'alerts_quiet_on';
  static const keySnooze = 'alerts_snooze';
  static const keyAsked = 'alerts_asked';

  /// Followed by the name of a kind of alert (an AlertChannel): its sound.
  static const keyTone = 'alerts_tone_';

  /// Choices offered in the app.
  static const leadChoices = [0, 5, 10, 15, 30];
  static const waterEveryChoices = [60, 90, 120, 180];
  static const snoozeChoices = [5, 10, 15, 30];

  /// Master switch.
  final bool on;

  /// Before each planned activity, [leadMin] minutes ahead (activities can
  /// set their own).
  final bool activities;
  final int leadMin;

  /// Every [waterEveryMin] minutes while you are behind your water pace.
  final bool water;
  final int waterEveryMin;

  /// At these minutes of the day while protein is behind.
  final bool protein;
  final List<int> proteinTimes;

  /// Once a day when lessons are due for revision.
  final bool revision;
  final int revisionAtMin;

  /// When a focus block, break or rest ends.
  final bool timers;

  /// Whether quiet hours apply: activity alerts arrive silently, check-ins wait.
  final bool quietOn;

  final int snoozeMin;

  /// Whether the app has asked for permission to notify.
  final bool asked;

  /// The sound picked for each kind of alert, by its name. Kinds not in it
  /// ring with their own default (see toneFor in alerts.dart).
  final Map<String, AlertTone> tones;

  factory AlertPrefs.fromMap(Map<String, String> m) {
    const d = AlertPrefs();
    bool flag(String key, bool fallback) => m[key] == null ? fallback : m[key] == 'true';
    int number(String key, int fallback, int min, int max) =>
        (int.tryParse(m[key] ?? '') ?? fallback).clamp(min, max);
    final times = m[keyProteinTimes];
    return AlertPrefs(
      on: flag(keyOn, d.on),
      activities: flag(keyActivities, d.activities),
      leadMin: number(keyLead, d.leadMin, 0, 120),
      water: flag(keyWater, d.water),
      waterEveryMin: number(keyWaterEvery, d.waterEveryMin, 30, 360),
      protein: flag(keyProtein, d.protein),
      proteinTimes: times == null
          ? d.proteinTimes
          : ([
              for (final t in times.split(','))
                if (int.tryParse(t) case final v? when v >= 0 && v < 1440) v,
            ]..sort()),
      revision: flag(keyRevision, d.revision),
      revisionAtMin: number(keyRevisionAt, d.revisionAtMin, 0, 1439),
      timers: flag(keyTimers, d.timers),
      quietOn: flag(keyQuietOn, d.quietOn),
      snoozeMin: number(keySnooze, d.snoozeMin, 1, 120),
      asked: flag(keyAsked, d.asked),
      tones: {
        for (final e in m.entries)
          if (e.key.startsWith(keyTone)) e.key.substring(keyTone.length): ?AlertTone.byName(e.value),
      },
    );
  }
}

/// App settings, stored as key/value rows so new settings need no migration.
class KSettings {
  const KSettings({
    required this.pack,
    required this.place,
    required this.quietStartMin,
    required this.quietEndMin,
    this.alerts = const AlertPrefs(),
    this.readerScale = 1,
    this.readerHideAnswers = false,
    this.readAt = const {},
    this.raw = const {},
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

  /// Quiet hours for alerts.
  final int quietStartMin;
  final int quietEndMin;

  final AlertPrefs alerts;

  /// Whether [minuteOfDay] falls in quiet hours (when they are on).
  bool isQuiet(int minuteOfDay) {
    if (!alerts.quietOn || quietStartMin == quietEndMin) return false;
    final m = minuteOfDay % 1440;
    return quietStartMin < quietEndMin
        ? m >= quietStartMin && m < quietEndMin
        : m >= quietStartMin || m < quietEndMin;
  }

  /// Text size in the notes reader, 1 = normal.
  final double readerScale;

  /// Quiz mode in the notes reader: answers stay hidden until tapped.
  final bool readerHideAnswers;

  /// Track id → the lesson last read in its notes.
  final Map<String, String> readAt;

  /// Every stored setting by key, for features that read their own settings
  /// (backup, app lock, Samsung Health, sync and others) without a field here.
  final Map<String, String> raw;

  /// A stored flag, or [fallback] when it was never set.
  bool flag(String key, {bool fallback = false}) => raw[key] == null ? fallback : raw[key] == 'true';

  /// A stored whole number, or [fallback]; clamped when [min] and [max] are given.
  int number(String key, int fallback, {int? min, int? max}) {
    final v = int.tryParse(raw[key] ?? '') ?? fallback;
    return min != null && max != null ? v.clamp(min, max) : v;
  }

  factory KSettings.fromMap(Map<String, String> m) {
    final d = defaults;
    return KSettings(
      pack: ThemePack.values.where((p) => p.name == m[keyPack]).firstOrNull ?? d.pack,
      place: skyPlaces.where((p) => p.name == m[keyPlace]).firstOrNull ?? d.place,
      quietStartMin: int.tryParse(m[keyQuietStart] ?? '') ?? d.quietStartMin,
      quietEndMin: int.tryParse(m[keyQuietEnd] ?? '') ?? d.quietEndMin,
      alerts: AlertPrefs.fromMap(m),
      readerScale: (double.tryParse(m[keyReaderScale] ?? '') ?? 1).clamp(0.8, 1.6),
      readerHideAnswers: m[keyReaderHideAnswers] == 'true',
      readAt: {
        for (final e in m.entries)
          if (e.key.startsWith(keyReadAt)) e.key.substring(keyReadAt.length): e.value,
      },
      raw: Map.unmodifiable(m),
    );
  }
}

/// Setting keys that start with these belong to this phone rather than to
/// you: app lock, sync, backup and Samsung Health choices. They never sync,
/// backups leave them out, and a pull or a restore keeps the phone's own.
const deviceOnlyPrefixes = ['lock_', 'sync_', 'backup_', 'health_'];

/// When cleaning up this phone's database file last failed
/// (OjasDatabase.giveSpaceBack).
const vacuumFailedKey = 'db_vacuum_failed';

/// Which opening quotes this phone has shown in the current round
/// (QuoteBag in lib/domain/quotes.dart), so none comes back before the rest.
const quoteBagKey = 'quote_bag';

/// Single setting keys that stay on this phone: whether the app has asked
/// for permission to notify is a question for each phone, and so are its
/// own database file and the quotes it has shown.
const deviceOnlyKeys = {AlertPrefs.keyAsked, vacuumFailedKey, quoteBagKey};

/// Whether the setting [key] belongs to this phone alone.
bool isDeviceOnlySetting(String key) => deviceOnlyKeys.contains(key) || deviceOnlyPrefixes.any(key.startsWith);
