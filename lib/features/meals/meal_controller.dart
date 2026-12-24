import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/time/ojas_clock.dart';
import '../../data/db/database.dart';
import '../../data/repositories.dart';
import '../../domain/nutrition.dart';
import '../../domain/schedule_types.dart';

/// Live meals and saved meals for today and the last few months.
class MealController extends ChangeNotifier {
  MealController(OjasDatabase db, this._clock) : repo = MealRepository(db) {
    _day = dayOf(_clock.minutes.value);
    final since = dateKey(_day.subtract(const Duration(days: historyDays)));
    _logSub = repo.watchSince(since).listen((rows) {
      logs = rows;
      _byDay = nutritionByDay(rows);
      _logsLoaded = true;
      notifyListeners();
    });
    _savedSub = repo.watchSaved().listen((rows) {
      saved = rows;
      _savedLoaded = true;
      notifyListeners();
    });
    _clock.minutes.addListener(_onMinute);
  }

  /// History kept in memory: enough for the month view, streaks and learning.
  static const historyDays = 120;

  final OjasClock _clock;
  final MealRepository repo;
  late final StreamSubscription<List<MealLogRow>> _logSub;
  late final StreamSubscription<List<SavedMealRow>> _savedSub;
  late DateTime _day;
  bool _logsLoaded = false;
  bool _savedLoaded = false;

  List<MealLogRow> logs = const [];
  List<SavedMealRow> saved = const [];
  Map<String, DayNutrition> _byDay = const {};

  bool get loaded => _logsLoaded && _savedLoaded;
  DateTime get today => _day;
  Map<String, DayNutrition> get byDay => _byDay;

  /// True once you have logged any meal: protein then counts in your Day Score.
  bool get isTracking => logs.isNotEmpty;

  DayNutrition on(DateTime day) => _byDay[dateKey(day)] ?? DayNutrition.empty;
  DayNutrition get todayTotals => on(_day);
  int get todayProteinG => todayTotals.proteinG;

  /// One day's meals, in time order.
  List<MealLogRow> logsOn(DateTime day) {
    final key = dateKey(day);
    return [for (final l in logs) if (l.day == key) l];
  }

  /// Protein logged today under a slot such as "Lunch".
  int proteinInSlot(String slot) {
    final key = dateKey(_day), s = slot.toLowerCase();
    return logs.where((l) => l.day == key && l.slot.toLowerCase() == s).fold(0, (sum, l) => sum + l.proteinG);
  }

  /// When each slot was last logged today, in minutes since midnight.
  Map<String, int> get lastLoggedToday {
    final key = dateKey(_day);
    return {
      for (final l in logs)
        if (l.day == key) l.slot: l.loggedAt.hour * 60 + l.loggedAt.minute,
    };
  }

  /// The usual slots, then names you have typed yourself.
  List<String> get slots {
    final lower = {for (final s in defaultSlots) s.toLowerCase()};
    final custom = <String>[];
    for (final l in logs.reversed) {
      if (lower.add(l.slot.toLowerCase())) custom.add(l.slot);
    }
    return [...defaultSlots, ...custom.take(4)];
  }

  List<MealSuggestion> suggestions({String? slot, String query = '', int count = 6}) =>
      learnedMeals(logs, saved, _clock.now, slot: slot, query: query, count: count);

  /// What you logged for exactly this text before, if anything.
  MealValues? known(String description) => knownMeal(description, logs, saved);

  SavedMealRow? savedFor(String description) {
    final key = normalizeMeal(description);
    return saved.where((s) => normalizeMeal(s.description) == key).firstOrNull;
  }

  void _onMinute() {
    final d = dayOf(_clock.minutes.value);
    if (d == _day) return;
    _day = d; // Midnight: a new day begins.
    notifyListeners();
  }

  /// Logs a meal now, or on [day] at [minute] when back-filling.
  /// Returns the entry id so it can be undone.
  Future<String> add(MealValues v, {DateTime? day, int? minute}) {
    final d = day == null ? _day : dayOf(day);
    final at = minute == null
        ? (d == _day ? _clock.now : d.add(const Duration(hours: 13)))
        : d.add(Duration(minutes: minute));
    return repo.add(dateKey(d), at, v);
  }

  Future<void> update(MealLogRow entry, MealValues v, {required int minute}) {
    final d = parseDateKey(entry.day);
    return repo.update(entry.id, entry.day, d.add(Duration(minutes: minute)), v);
  }

  Future<void> remove(String id) => repo.remove(id);

  Future<void> restore(String id) => repo.restore(id);

  /// Stars a meal for one-tap logging (once per description); returns its
  /// id. A meal already saved under that description stays as it is, unless
  /// [update] gives it the new numbers, as when you turn "Save to my meals"
  /// on for it. A meal made of foods keeps the numbers its foods give.
  Future<String> save(MealValues v, {bool update = false}) async {
    final had = savedFor(v.description);
    if (had == null) return repo.save(v);
    if (!update) return had.id;
    final same = had.proteinG == v.proteinG && had.carbsG == v.carbsG && had.fatG == v.fatG && had.kcal == v.kcal;
    if (!same && !await repo.isMadeOfFoods(had.id)) await repo.updateSavedNumbers(had.id, v);
    return had.id;
  }

  Future<void> unsave(String id) => repo.unsave(id);

  Future<void> resave(String id) => repo.resave(id);

  @override
  void dispose() {
    _clock.minutes.removeListener(_onMinute);
    _logSub.cancel();
    _savedSub.cancel();
    super.dispose();
  }
}

class MealScope extends InheritedNotifier<MealController> {
  const MealScope({super.key, required MealController controller, required super.child})
      : super(notifier: controller);

  /// Returns the controller without rebuilding on changes; listen explicitly.
  static MealController of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MealScope>()!.notifier!;

  /// Like [of], for screens that may be shown without meals around them.
  static MealController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MealScope>()?.notifier;
}
