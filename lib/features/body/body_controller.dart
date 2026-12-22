import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';

import '../../core/time/ojas_clock.dart';
import '../../data/db/database.dart';
import '../../data/photo_store.dart';
import '../../domain/body.dart';
import '../../domain/body_types.dart';
import '../../domain/profile_enums.dart';
import '../../domain/schedule_types.dart';
import '../../state/app_state.dart';
import 'body_repository.dart';

/// Live weigh-ins and progress photos, with the trend, weekly pace and goal
/// status worked out from them. It also keeps the profile's weight (which
/// the water, protein and calorie targets use) on the latest weigh-in.
class BodyController extends ChangeNotifier {
  BodyController(this.app, this._clock)
      : repo = BodyRepository(app.db),
        photoStore = PhotoStore(app.db) {
    _today = dayOf(_clock.minutes.value);
    _profileInputs = _inputsOf(app.profile);
    _logSub = repo.watchAll().listen(_onLogs);
    _photoSub = photoStore.watch(kind: PhotoKind.progress).listen((rows) {
      photos = rows;
      _photosLoaded = true;
      notifyListeners();
    });
    _clock.minutes.addListener(_onMinute);
    app.addListener(_onApp);
  }

  final AppState app;
  final OjasClock _clock;
  final BodyRepository repo;
  final PhotoStore photoStore;
  late final StreamSubscription<List<BodyLogRow>> _logSub;
  late final StreamSubscription<List<PhotoRow>> _photoSub;
  late DateTime _today;
  bool _logsLoaded = false;
  bool _photosLoaded = false;

  /// The latest weigh-in the profile was last brought in line with.
  String? _followed;

  /// The profile values the status, BMI and starting weight are worked out
  /// from, to tell listeners when one of them changes.
  late (Goal?, double?, double?) _profileInputs;

  static (Goal?, double?, double?) _inputsOf(ProfileRow? p) => (p?.goal, p?.heightCm, p?.weightKg);

  /// Every weigh-in, oldest first.
  List<BodyLogRow> logs = const [];

  /// One reading per day, oldest first.
  List<DayWeight> days = const [];

  /// The smoothed weight on each of those days.
  List<TrendPoint> trend = const [];

  /// Progress photos, newest first.
  List<PhotoRow> photos = const [];

  /// Each counted reading's change from the reading before it.
  Map<String, double> _changes = const {};

  bool get loaded => _logsLoaded && _photosLoaded;
  DateTime get today => _today;
  DateTime get now => _clock.now;

  /// The latest day's reading.
  DayWeight? get latest => days.lastOrNull;

  /// The trend weight now (from the latest weigh-in).
  double? get trendKg => trend.lastOrNull?.trendKg;

  /// Kilograms a week over the last three weeks, or null until it can tell.
  double? get weeklyRateKg => weeklyRate(trend, _today);

  /// How far the trend moved in the last [days] days.
  double? change(int days) => trendChange(trend, _today, days);

  /// Your pace against your goal.
  BodyStatus get status => bodyStatus(
        app.profile?.goal ?? Goal.maintain,
        weeklyRateKg,
        trendKg ?? app.profile?.weightKg ?? 70,
      );

  /// Body mass index from the trend weight, when your height is known.
  double? get bmi => bodyMassIndex(trendKg ?? app.profile?.weightKg ?? 0, app.profile?.heightCm);

  /// Whether Today should offer a weigh-in (see [shouldNudgeWeighIn]).
  bool get shouldNudge => _logsLoaded && shouldNudgeWeighIn(logs, _clock.now);

  /// Where a new weigh-in starts: your last weight.
  double get startWeight => latest?.weightKg ?? app.profile?.weightKg ?? 70;

  /// The latest weigh-in with a waist measurement.
  BodyLogRow? get lastWaist => logs.reversed.where((l) => l.waistCm != null).firstOrNull;

  /// The latest weigh-in with a body fat reading.
  BodyLogRow? get lastBodyFat => logs.reversed.where((l) => l.bodyFatPct != null).firstOrNull;

  /// Today's weigh-in that counts, if any.
  DayWeight? get todayWeight {
    final l = latest;
    return l != null && l.day == _today ? l : null;
  }

  /// The reading that counts on [day], if any.
  DayWeight? on(DateTime day) {
    final n = dayNumber(day);
    for (final d in days.reversed) {
      final m = dayNumber(d.day);
      if (m == n) return d;
      if (m < n) return null;
    }
    return null;
  }

  /// Whether [log] is the reading its day counts with.
  bool counts(BodyLogRow log) => on(parseDateKey(log.day))?.log.id == log.id;

  /// For a reading that counts, how far it is from the one before it (the
  /// last earlier day with a weigh-in); null for the first.
  double? changeFromDayBefore(String logId) => _changes[logId];

  /// The progress photos taken with the weigh-in [logId].
  List<PhotoRow> photosFor(String logId) => [for (final p in photos) if (p.refId == logId) p];

  void _onLogs(List<BodyLogRow> rows) {
    logs = rows;
    days = dailyWeights(rows);
    trend = weightTrend(days);
    _changes = {for (var i = 1; i < days.length; i++) days[i].log.id: days[i].weightKg - days[i - 1].weightKg};
    _logsLoaded = true;
    notifyListeners();
    _followLatest();
  }

  /// Brings the profile's weight to the latest weigh-in when that weigh-in
  /// changes and differs by 0.1 kg or more. Only a change in the latest
  /// weigh-in moves it: on opening the app it follows only a weigh-in newer
  /// than the profile's last change, so a weight you set by hand stands.
  void _followLatest() {
    if (!_logsLoaded || !app.loaded) return;
    final p = app.profile;
    if (p == null) return;
    final last = latest;
    final key = last == null ? '' : '${last.log.id}:${last.weightKg}';
    if (key == _followed) return;
    final opening = _followed == null;
    _followed = key;
    if (last == null || (opening && !last.log.updatedAt.isAfter(p.updatedAt))) return;
    if ((p.weightKg - last.weightKg).abs() >= 0.1 - 1e-6) {
      unawaited(app.updateProfile(ProfilesCompanion(weightKg: Value(roundKg(last.weightKg)))));
    }
  }

  /// The profile or settings changed: a new goal, height or weight changes
  /// what the cards show, and the weight may need to follow a weigh-in.
  void _onApp() {
    final inputs = _inputsOf(app.profile);
    if (inputs != _profileInputs) {
      _profileInputs = inputs;
      notifyListeners();
    }
    _followLatest();
  }

  void _onMinute() {
    final d = dayOf(_clock.minutes.value);
    if (d == _today) return;
    _today = d; // Midnight: a new day begins.
    notifyListeners();
  }

  /// Keeps a weigh-in, now unless [at] says when. Returns its id for undo.
  Future<String> add(double weightKg, {DateTime? at, double? waistCm, double? bodyFatPct, String? note}) =>
      repo.add(
        at: at ?? _clock.now,
        weightKg: _clean(weightKg),
        waistCm: waistCm == null ? null : _clean(waistCm),
        bodyFatPct: bodyFatPct == null ? null : _clean(bodyFatPct),
        note: _note(note),
      );

  /// Changes [entry]; its day follows [at].
  Future<void> update(
    BodyLogRow entry, {
    required double weightKg,
    required DateTime at,
    double? waistCm,
    double? bodyFatPct,
    String? note,
  }) =>
      repo.update(
        entry.id,
        at: at,
        weightKg: _clean(weightKg),
        waistCm: waistCm == null ? null : _clean(waistCm),
        bodyFatPct: bodyFatPct == null ? null : _clean(bodyFatPct),
        note: _note(note),
      );

  /// Keeps a new weigh-in at [at], or changes [entry], together with the
  /// progress [photos] taken with it, in one transaction: all of it is kept
  /// or none, so trying again after a failed save never doubles a weigh-in.
  /// Returns the weigh-in's id and the new photos' ids, for undo.
  Future<(String, List<String>)> save({
    BodyLogRow? entry,
    required double weightKg,
    required DateTime at,
    double? waistCm,
    double? bodyFatPct,
    String? note,
    List<(BodyPose, PreparedPhoto)> photos = const [],
  }) =>
      app.db.transaction(() async {
        final String id;
        if (entry != null) {
          await update(entry, weightKg: weightKg, at: at, waistCm: waistCm, bodyFatPct: bodyFatPct, note: note);
          id = entry.id;
        } else {
          id = await add(weightKg, at: at, waistCm: waistCm, bodyFatPct: bodyFatPct, note: note);
        }
        final photoIds = [
          for (final (pose, photo) in photos) await addPhoto(photo, pose: pose, at: at, refId: id),
        ];
        return (id, photoIds);
      });

  Future<void> remove(String id) => repo.remove(id);

  Future<void> restore(String id) => repo.restore(id);

  /// Keeps a progress photo of [pose], taken at [at] (now) and linked to the
  /// weigh-in [refId] when there is one. Returns its id.
  Future<String> addPhoto(PreparedPhoto photo, {required BodyPose pose, DateTime? at, String? refId}) =>
      photoStore.add(photo, kind: PhotoKind.progress, at: at ?? _clock.now, refId: refId, pose: pose);

  Future<void> removePhoto(String id) => photoStore.remove(id);

  Future<void> restorePhoto(String id) => photoStore.restore(id);

  static double _clean(double v) => double.parse(v.toStringAsFixed(2));

  static String? _note(String? note) {
    final t = note?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  @override
  void dispose() {
    app.removeListener(_onApp);
    _clock.minutes.removeListener(_onMinute);
    _logSub.cancel();
    _photoSub.cancel();
    super.dispose();
  }
}

/// Puts the [BodyController] where screens, cards and sheets can reach it.
class BodyScope extends InheritedNotifier<BodyController> {
  const BodyScope({super.key, required BodyController controller, required super.child})
      : super(notifier: controller);

  /// Returns the controller without rebuilding on changes; listen explicitly.
  static BodyController of(BuildContext context) => maybeOf(context)!;

  /// Like [of], for widgets that may be shown without it.
  static BodyController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BodyScope>()?.notifier;

  /// Returns the controller and rebuilds whenever it changes.
  static BodyController watch(BuildContext context) => maybeWatch(context)!;

  /// Like [watch], for screens that may be shown without it, such as Today
  /// in a test: null then, and nothing to rebuild for.
  static BodyController? maybeWatch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BodyScope>()?.notifier;
}
