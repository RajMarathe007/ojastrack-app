import 'dart:math' as math;

import '../data/db/database.dart';
import 'schedule_types.dart';

/// What a meal entry or saved meal holds, without its id and time.
class MealValues {
  const MealValues({
    required this.slot,
    required this.description,
    required this.proteinG,
    this.carbsG,
    this.fatG,
    this.kcal,
  });

  factory MealValues.ofLog(MealLogRow r) => MealValues(
        slot: r.slot,
        description: r.description,
        proteinG: r.proteinG,
        carbsG: r.carbsG,
        fatG: r.fatG,
        kcal: r.kcal,
      );

  factory MealValues.ofSaved(SavedMealRow r, {String? slot}) => MealValues(
        slot: slot ?? r.slot ?? 'Snack',
        description: r.description,
        proteinG: r.proteinG,
        carbsG: r.carbsG,
        fatG: r.fatG,
        kcal: r.kcal,
      );

  final String slot;
  final String description;
  final int proteinG;
  final int? carbsG;
  final int? fatG;
  final int? kcal;

  MealValues withSlot(String s) =>
      MealValues(slot: s, description: description, proteinG: proteinG, carbsG: carbsG, fatG: fatG, kcal: kcal);
}

/// The slots offered first; any other name you type becomes a slot too.
const defaultSlots = ['Breakfast', 'Lunch', 'Snack', 'Dinner', 'Post-workout'];

const _mainMeals = {'breakfast', 'lunch', 'dinner'};

/// Picks the meal slot for something eaten at [nowMin].
///
/// In order: just after a workout → "Post-workout"; a meal in your plan
/// around now → its name; otherwise by time of day. A main meal you already
/// logged more than 45 minutes ago becomes a snack.
String guessSlot(
  int nowMin, {
  int wakeMin = 390,
  Map<String, int> lastLoggedMin = const {},
  int? workoutEndMin,
  List<(String, int)> plannedMeals = const [],
}) {
  int? last(String slot) {
    for (final e in lastLoggedMin.entries) {
      if (e.key.toLowerCase() == slot.toLowerCase()) return e.value;
    }
    return null;
  }

  bool alreadyHad(String slot) {
    final m = last(slot);
    return m != null && nowMin - m > 45;
  }

  if (workoutEndMin != null && nowMin >= workoutEndMin && nowMin - workoutEndMin <= 120 && !alreadyHad('Post-workout')) {
    return 'Post-workout';
  }

  final near = [
    for (final (title, start) in plannedMeals)
      if (nowMin >= start - 60 && nowMin <= start + 90 && !alreadyHad(title)) (title, (nowMin - start).abs()),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  if (near.isNotEmpty) return near.first.$1;

  final breakfastEnd = math.max(10 * 60 + 30, wakeMin + 180);
  final byTime = nowMin < breakfastEnd
      ? (nowMin < 4 * 60 ? 'Snack' : 'Breakfast')
      : nowMin < 12 * 60
          ? 'Snack'
          : nowMin < 15 * 60 + 30
              ? 'Lunch'
              : nowMin < 18 * 60 + 30
                  ? 'Snack'
                  : nowMin < 23 * 60
                      ? 'Dinner'
                      : 'Snack';
  if (_mainMeals.contains(byTime.toLowerCase()) && alreadyHad(byTime)) return 'Snack';
  return byTime;
}

/// One day's totals. Carbs, fat and calories only count entries that have them.
class DayNutrition {
  const DayNutrition({
    this.proteinG = 0,
    this.carbsG = 0,
    this.fatG = 0,
    this.kcal = 0,
    this.entries = 0,
  });

  static const empty = DayNutrition();

  final int proteinG;
  final int carbsG;
  final int fatG;
  final int kcal;
  final int entries;

  DayNutrition add(MealLogRow r) => DayNutrition(
        proteinG: proteinG + r.proteinG,
        carbsG: carbsG + (r.carbsG ?? 0),
        fatG: fatG + (r.fatG ?? 0),
        kcal: kcal + (r.kcal ?? 0),
        entries: entries + 1,
      );
}

Map<String, DayNutrition> nutritionByDay(Iterable<MealLogRow> logs) {
  final out = <String, DayNutrition>{};
  for (final l in logs) {
    if (l.deletedAt == null) out[l.day] = (out[l.day] ?? DayNutrition.empty).add(l);
  }
  return out;
}

/// A day's meals grouped by slot, in the order they were eaten.
List<(String, List<MealLogRow>)> groupBySlot(List<MealLogRow> dayLogs) {
  final groups = <String, List<MealLogRow>>{};
  final names = <String, String>{};
  for (final l in [...dayLogs]..sort((a, b) => a.loggedAt.compareTo(b.loggedAt))) {
    final key = l.slot.toLowerCase();
    names.putIfAbsent(key, () => l.slot);
    (groups[key] ??= []).add(l);
  }
  return [for (final e in groups.entries) (names[e.key]!, e.value)];
}

/// Consecutive days [valueFor] met [targetFor], counting back from today.
/// Today only adds to the streak once it is met; it never breaks it.
int targetStreak({
  required DateTime today,
  required int Function(DateTime day) valueFor,
  required int Function(DateTime day) targetFor,
  int maxDays = 365,
}) {
  var streak = 0;
  for (var i = 0; i < maxDays; i++) {
    final day = DateTime(today.year, today.month, today.day - i);
    final target = targetFor(day);
    final hit = target > 0 && valueFor(day) >= target;
    if (hit) {
      streak++;
    } else if (i > 0) {
      break;
    }
  }
  return streak;
}

/// Totals and averages over a set of days.
class NutritionSummary {
  const NutritionSummary({
    required this.days,
    required this.loggedDays,
    required this.hitDays,
    required this.total,
    required this.bestDay,
    required this.bestProteinG,
  });

  /// Days counted (up to and including today).
  final int days;

  /// Days with at least one meal logged.
  final int loggedDays;
  final int hitDays;
  final DayNutrition total;
  final DateTime? bestDay;
  final int bestProteinG;

  int _avg(int v) => days == 0 ? 0 : (v / days).round();
  int get avgProteinG => _avg(total.proteinG);
  int get avgCarbsG => _avg(total.carbsG);
  int get avgFatG => _avg(total.fatG);
  int get avgKcal => _avg(total.kcal);
}

NutritionSummary summarizeNutrition(
  List<DateTime> days,
  Map<String, DayNutrition> byDay,
  int Function(DateTime day) proteinTargetFor,
) {
  var logged = 0, hit = 0, best = 0;
  var total = DayNutrition.empty;
  DateTime? bestDay;
  for (final d in days) {
    final n = byDay[dateKey(d)] ?? DayNutrition.empty;
    if (n.entries > 0) logged++;
    if (n.entries > 0 && n.proteinG >= proteinTargetFor(d)) hit++;
    total = DayNutrition(
      proteinG: total.proteinG + n.proteinG,
      carbsG: total.carbsG + n.carbsG,
      fatG: total.fatG + n.fatG,
      kcal: total.kcal + n.kcal,
      entries: total.entries + n.entries,
    );
    if (n.proteinG > best) {
      best = n.proteinG;
      bestDay = d;
    }
  }
  return NutritionSummary(
    days: days.length,
    loggedDays: logged,
    hitDays: hit,
    total: total,
    bestDay: bestDay,
    bestProteinG: best,
  );
}

/// A meal you can log again in one tap: a saved meal or one you eat often.
class MealSuggestion {
  const MealSuggestion({
    required this.values,
    required this.uses,
    required this.lastUsed,
    this.savedId,
  });

  final MealValues values;

  /// Times logged in the last 60 days.
  final int uses;
  final DateTime? lastUsed;

  /// Set when it is one of your saved meals.
  final String? savedId;

  bool get isSaved => savedId != null;
}

/// Lowercase with single spaces, for matching typed text.
String normalizeMeal(String text) => text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Saved meals and the meals you log most, best first for [slot] and [query].
List<MealSuggestion> learnedMeals(
  Iterable<MealLogRow> logs,
  Iterable<SavedMealRow> saved,
  DateTime now, {
  String? slot,
  String query = '',
  int count = 6,
}) {
  final since = now.subtract(const Duration(days: 60));
  final uses = <String, int>{};
  final latest = <String, MealLogRow>{};
  final slotUses = <String, Map<String, int>>{};
  for (final l in logs) {
    if (l.deletedAt != null || l.loggedAt.isBefore(since)) continue;
    final key = normalizeMeal(l.description);
    uses[key] = (uses[key] ?? 0) + 1;
    final prev = latest[key];
    if (prev == null || l.loggedAt.isAfter(prev.loggedAt)) latest[key] = l;
    final s = (slotUses[key] ??= {});
    s[l.slot] = (s[l.slot] ?? 0) + 1;
  }
  String? usualSlot(String key) {
    final s = slotUses[key];
    if (s == null || s.isEmpty) return null;
    return s.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  final out = <String, MealSuggestion>{};
  for (final s in saved) {
    if (s.deletedAt != null) continue;
    final key = normalizeMeal(s.description);
    final l = latest[key];
    out[key] = MealSuggestion(
      values: MealValues.ofSaved(s, slot: s.slot ?? usualSlot(key)),
      uses: uses[key] ?? 0,
      lastUsed: l?.loggedAt,
      savedId: s.id,
    );
  }
  for (final e in latest.entries) {
    if (out.containsKey(e.key)) continue;
    out[e.key] = MealSuggestion(
      values: MealValues.ofLog(e.value).withSlot(usualSlot(e.key) ?? e.value.slot),
      uses: uses[e.key]!,
      lastUsed: e.value.loggedAt,
    );
  }

  final words = normalizeMeal(query).split(' ').where((w) => w.isNotEmpty).toList();
  bool matches(MealSuggestion m) {
    final d = normalizeMeal(m.values.description);
    return words.every(d.contains);
  }

  double score(MealSuggestion m) {
    var v = m.uses.toDouble();
    if (m.isSaved) v += 3;
    if (slot != null && m.values.slot.toLowerCase() == slot.toLowerCase()) v += 4;
    final last = m.lastUsed;
    if (last != null && now.difference(last).inDays < 3) v += 1;
    return v;
  }

  final list = out.values.where(matches).toList()
    ..sort((a, b) {
      final byScore = score(b).compareTo(score(a));
      if (byScore != 0) return byScore;
      final la = a.lastUsed, lb = b.lastUsed;
      if (la == null || lb == null) return la == null ? (lb == null ? 0 : 1) : -1;
      return lb.compareTo(la);
    });
  return list.take(count).toList();
}

/// What you logged for exactly this text before (a saved meal wins), or null.
MealValues? knownMeal(String description, Iterable<MealLogRow> logs, Iterable<SavedMealRow> saved) {
  final key = normalizeMeal(description);
  if (key.isEmpty) return null;
  for (final s in saved) {
    if (s.deletedAt == null && normalizeMeal(s.description) == key) return MealValues.ofSaved(s);
  }
  MealLogRow? best;
  for (final l in logs) {
    if (l.deletedAt == null && normalizeMeal(l.description) == key && (best == null || l.loggedAt.isAfter(best.loggedAt))) {
      best = l;
    }
  }
  return best == null ? null : MealValues.ofLog(best);
}

/// The suggestion that best fills a protein gap of [gapG] grams: the most
/// protein that does not overshoot by more than 10 g.
MealSuggestion? bestForGap(List<MealSuggestion> options, int gapG) {
  final fitting = options.where((m) => m.values.proteinG >= 10 && m.values.proteinG <= gapG + 10).toList()
    ..sort((a, b) => b.values.proteinG.compareTo(a.values.proteinG));
  return fitting.firstOrNull;
}
