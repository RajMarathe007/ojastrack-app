import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/db/database.dart';
import '../data/repositories.dart';
import '../domain/settings.dart';
import '../domain/targets.dart';

/// Live profile and settings from the local database.
class AppState extends ChangeNotifier {
  AppState(this.db)
      : profiles = ProfileRepository(db),
        settingsRepo = SettingsRepository(db) {
    _profileSub = profiles.watch().listen((p) {
      profile = p;
      _profileLoaded = true;
      notifyListeners();
    });
    _settingsSub = settingsRepo.watch().listen((s) {
      settings = s;
      _settingsLoaded = true;
      notifyListeners();
    });
  }

  final OjasDatabase db;
  final ProfileRepository profiles;
  final SettingsRepository settingsRepo;
  late final StreamSubscription<ProfileRow?> _profileSub;
  late final StreamSubscription<KSettings> _settingsSub;
  bool _profileLoaded = false;
  bool _settingsLoaded = false;

  ProfileRow? profile;
  KSettings settings = KSettings.defaults;

  bool get loaded => _profileLoaded && _settingsLoaded;
  bool get needsOnboarding => loaded && profile == null;

  /// Today's targets; [workoutMinutes] adds the training-day water bonus.
  DailyTargets? targets({int workoutMinutes = 0}) {
    final p = profile;
    if (p == null) return null;
    return TargetCalculator.compute(
      weightKg: p.weightKg,
      heightCm: p.heightCm,
      age: p.birthYear == null ? null : DateTime.now().year - p.birthYear!,
      sex: p.sex,
      goal: p.goal,
      activity: p.activityLevel,
      proteinOverrideG: p.proteinOverrideG,
      waterOverrideMl: p.waterOverrideMl,
      caloriesOverride: p.caloriesOverride,
      carbsOverrideG: p.carbsOverrideG,
      fatOverrideG: p.fatOverrideG,
      workoutMinutes: workoutMinutes,
    );
  }

  Future<void> createProfile(ProfilesCompanion p) => profiles.create(p);

  Future<void> updateProfile(ProfilesCompanion changes) async {
    final p = profile;
    if (p != null) await profiles.update(p.id, changes);
  }

  Future<void> setThemePack(ThemePack pack) => settingsRepo.set(KSettings.keyPack, pack.name);

  Future<void> setPlace(SkyPlace place) => settingsRepo.set(KSettings.keyPlace, place.name);

  Future<void> setQuietHours(int startMin, int endMin) async {
    await settingsRepo.set(KSettings.keyQuietStart, '$startMin');
    await settingsRepo.set(KSettings.keyQuietEnd, '$endMin');
  }

  /// Saves one alert setting (keys are on [AlertPrefs]).
  Future<void> setAlertPref(String key, Object value) => settingsRepo.set(key, '$value');

  /// Saves several alert settings together.
  Future<void> setAlertPrefs(Map<String, Object> values) =>
      settingsRepo.setAll({for (final MapEntry(:key, :value) in values.entries) key: '$value'});

  /// Saves any setting; features read theirs back from [KSettings.raw].
  Future<void> setSetting(String key, Object value) => settingsRepo.set(key, '$value');

  Future<void> setProteinCheckTimes(List<int> minutes) =>
      settingsRepo.set(AlertPrefs.keyProteinTimes, ([...minutes]..sort()).join(','));

  Future<void> setReaderScale(double scale) => settingsRepo.set(KSettings.keyReaderScale, scale.toStringAsFixed(2));

  Future<void> setReaderHideAnswers(bool hide) => settingsRepo.set(KSettings.keyReaderHideAnswers, '$hide');

  /// Remembers where you are in a track's notes.
  Future<void> setReadAt(String trackId, String lessonId) {
    if (settings.readAt[trackId] == lessonId) return Future.value();
    return settingsRepo.set('${KSettings.keyReadAt}$trackId', lessonId);
  }

  Future<void> eraseEverything() => eraseAllData(db);

  @override
  void dispose() {
    _profileSub.cancel();
    _settingsSub.cancel();
    db.close();
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  /// Read without rebuilding on changes.
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Like [read], for widgets that may be shown without the app around them.
  static AppState? maybeRead(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()?.notifier;

  /// Read and rebuild whenever the profile or settings change.
  static AppState watch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
