/// Understands what you say (or type) to log your day: water, meals,
/// workouts, study, a weigh-in and activities you finished.
///
/// It is plain Dart, so every rule can be tested without a phone. Speech
/// arrives as lower-case words without punctuation, often with numbers as
/// words ("two glasses") and the odd slip ("drank to glasses"), so the text
/// is tidied first, then split into clauses ("and", "then", commas), and
/// each clause becomes one thing to log. A clause without a verb of its own
/// carries on from the one before: "had 2 eggs and a roti" is one meal.
///
/// The phone mishears ("prank two glasses of walter"), so a clause that
/// makes no sense gets a second reading with its unknown words put right
/// ("Second readings" below); Hindi and Marathi words for numbers and doing
/// things are understood too ("maine 2 ande khaye").
///
/// Something to do later ("remind me to call mom at 7") is a plan: the
/// plan reader (voice_schedule.dart) finds those parts first, on the words
/// as said, and the rest is read as logs, in the order said.
library;

import '../core/format.dart';
import 'exercise_book.dart';
import 'exercise_library.dart';
import 'food_book.dart';
import 'food_estimate.dart';
import 'prep_types.dart';
import 'schedule_types.dart';
import 'training_types.dart';
import 'voice_schedule.dart';
import 'water_sizes.dart';

export 'voice_schedule.dart' show PlanRepeat, planDate;

// ---- Amounts people say ----
//
// A water size is what the water sizes say it is ("a mug" is your Mug);
// these are for the words no size goes by, and match the built-in sizes.

/// A glass of water, in ml.
const glassMl = 250;

/// A small glass, in ml.
const smallGlassMl = 150;

/// A bottle of water (the usual one-litre bottle), in ml.
const bottleMl = 1000;

/// A small bottle of water, in ml.
const smallBottleMl = 500;

/// A cup, in ml.
const cupMl = 200;

/// A mug, in ml.
const mugMl = 300;

/// A sip, in ml.
const sipMl = 50;

/// Study time assumed when you don't say how long.
const defaultStudyMin = 30;

// ---- What the phone knows about your day ----

/// A meal you saved, so saying its name logs it with your own numbers.
class KnownMeal {
  const KnownMeal(this.name, {required this.proteinG, this.carbsG, this.fatG, this.kcal});

  final String name;

  /// Per serving.
  final int proteinG;
  final int? carbsG;
  final int? fatG;
  final int? kcal;
}

/// One of today's activities with what kind of thing it is, so "workout
/// done" finds "Strength training" and "went for a stroll" your walk.
class VoicePlanItem {
  const VoicePlanItem(this.title, {this.iconKey, this.category});

  final String title;

  /// Its icon's key ("gym", "walk", "meditate"…), when it has one.
  final String? iconKey;
  final KCategory? category;
}

/// Names from the app that spoken words are matched against: today's
/// activities, your study tracks, the exercises in your workouts, your
/// saved meals and your foods; and the time, for plans.
class VoiceContext {
  const VoiceContext({
    this.activities = const [],
    this.plan = const [],
    this.tracks = const [],
    this.exercises = const [],
    this.meals = const [],
    this.usualWaterMl = glassMl,
    this.foods,
    this.exerciseBook,
    this.waterSizes,
    this.now,
  });

  static const empty = VoiceContext();

  /// The same names, with the time [now].
  VoiceContext withNow(DateTime? now) => VoiceContext(
        activities: activities,
        plan: plan,
        tracks: tracks,
        exercises: exercises,
        meals: meals,
        usualWaterMl: usualWaterMl,
        foods: foods,
        exerciseBook: exerciseBook,
        waterSizes: waterSizes,
        now: now,
      );

  /// When it was said, to work out the times of plans ("remind me at 7").
  /// Without it nothing is read as a plan, as its time can't be known.
  final DateTime? now;

  /// Titles of today's activities, for "done with gym".
  final List<String> activities;

  /// Today's activities with their icons and categories, for "done" said
  /// in other words than the title's. Their titles count as [activities].
  final List<VoicePlanItem> plan;

  /// Your study tracks, for "studied Go backend for an hour".
  final List<String> tracks;

  /// Exercises in your workouts, so your own names win over the library's.
  final List<String> exercises;

  /// Your saved meals.
  final List<KnownMeal> meals;

  /// What "drank water" means without an amount: your one-tap water size.
  final int usualWaterMl;

  /// The foods to listen for: your own first, then the built-in list with
  /// your changes. Null means the built-in list as the app has it.
  final FoodBook? foods;

  /// The exercises to listen for: yours by their names and other names
  /// (hidden ones too) and the other names you gave built-in ones, before
  /// the library. Null means the library as the app has it.
  final ExerciseBook? exerciseBook;

  /// Your water sizes: a size said by its name or a word you gave it ("a
  /// mug", "my steel bottle", "a flask") is its amount there, hidden sizes
  /// too, as the Log water sheet has it. Null means the built-in sizes as
  /// the app has them. Words no size goes by keep their usual amounts ("a
  /// cup" is 200 ml).
  final WaterSizeBook? waterSizes;
}

// ---- What was understood ----

/// One thing to log, understood from what you said.
sealed class VoiceIntent {
  const VoiceIntent();

  /// A short line for a chip or a snack, such as "+500 ml water".
  String get summary;
}

/// Water you drank.
final class WaterIntent extends VoiceIntent {
  const WaterIntent(this.ml);

  final int ml;

  WaterIntent withMl(int ml) => WaterIntent(ml);

  @override
  String get summary => '+${fmtMl(ml)} water';

  @override
  String toString() => 'WaterIntent($ml)';
}

/// Container words, so a label reads "2 glasses of milk".
const _containers = {'glass', 'cup', 'bowl', 'katori', 'plate', 'serving', 'handful', 'packet'};

/// One thing eaten or drunk: a food from the food list, one of your saved
/// meals, or words the food list doesn't know (kept without an estimate).
final class MealItem {
  const MealItem({
    required this.name,
    this.food,
    this.meal,
    this.amount,
    this.unit,
    this.grams,
    this.proteinG = 0,
    this.carbsG,
    this.fatG,
    this.kcal,
  });

  /// An item of [food] from an amount, with its grams and nutrients worked
  /// out; a value the food leaves unknown stays null.
  factory MealItem.ofFood(Food food, String name, {double? amount, String? unit}) {
    final g = gramsOf(food, amount, unit);
    final m = food.per100 * (g / 100);
    return MealItem(
      name: name,
      food: food,
      amount: amount,
      unit: unit,
      grams: g,
      proteinG: m.protein,
      carbsG: food.knowsCarbs ? m.carbs : null,
      fatG: food.knowsFat ? m.fat : null,
      kcal: food.knowsKcal ? m.kcal : null,
    );
  }

  /// [amount] servings of a saved meal (one when not said).
  factory MealItem.ofMeal(KnownMeal meal, {double? amount}) {
    final n = amount ?? 1;
    return MealItem(
      name: meal.name,
      meal: meal,
      amount: amount,
      proteinG: meal.proteinG * n,
      carbsG: meal.carbsG == null ? null : meal.carbsG! * n,
      fatG: meal.fatG == null ? null : meal.fatG! * n,
      kcal: meal.kcal == null ? null : meal.kcal! * n,
    );
  }

  /// What it's called, as said ("chapati", "masala dosa", "green tea").
  final String name;

  /// The food list's entry, when it knows the food.
  final Food? food;

  /// The saved meal, when you named one.
  final KnownMeal? meal;

  /// How much: a count, or a number of [unit]s. Null means a usual serving.
  final double? amount;

  /// "g", "ml", "kg", "litre", "glass", "bowl", "slice"…; null for a count.
  final String? unit;

  /// Weight (or ml for drinks) the estimate is based on.
  final double? grams;

  final double proteinG;
  final double? carbsG;
  final double? fatG;
  final double? kcal;

  /// Whether the numbers come from the food list or a saved meal.
  bool get estimated => food != null || meal != null;

  /// Counted in pieces ("2 eggs", "3 idlis").
  bool get countable => food?.pieceG != null || (food == null && meal == null);

  /// The same item with another amount, its numbers worked out again.
  MealItem withAmount(double amount) {
    final f = food, m = meal;
    if (f != null) return MealItem.ofFood(f, name, amount: amount, unit: unit);
    if (m != null) return MealItem.ofMeal(m, amount: amount);
    return MealItem(name: name, amount: amount, unit: unit, proteinG: proteinG);
  }

  /// An item the food list doesn't know, with protein you set yourself.
  MealItem withProtein(double g) => MealItem(
        name: name,
        food: food,
        meal: meal,
        amount: amount,
        unit: unit,
        grams: grams,
        proteinG: g < 0 ? 0 : g,
        carbsG: carbsG,
        fatG: fatG,
        kcal: kcal,
      );

  /// "2 eggs", "200 g paneer", "1 bowl of dal", "poha".
  String get label {
    final a = amount;
    if (a == null) return name;
    final q = fmtAmount(a);
    final many = a > 1;
    switch (unit) {
      case null:
        if (meal != null) return a == 1 ? name : '$q × $name';
        if (!countable) return '$q ${many ? 'servings' : 'serving'} of $name';
        return '$q ${many ? pluralOf(name) : _one}';
      case 'g' || 'ml':
        return '$q $unit $name';
      case 'kg':
        return '${fmtAmount(a * 1000)} g $name';
      case 'litre':
        return a < 1 ? '${(a * 1000).round()} ml $name' : '$q ${many ? 'litres' : 'litre'} of $name';
      default:
        final u = unit!;
        final units = many ? (u == 'glass' ? 'glasses' : u == 'tbsp' || u == 'tsp' ? u : '${u}s') : u;
        final what = _containers.contains(u) && countable && food != null ? pluralOf(name) : name;
        return '$q $units of $what';
    }
  }

  /// One of it, in words: one of a food the list calls by its plural
  /// ("dates", "almonds") is a "date", an "almond".
  String get _one {
    final f = food;
    if (f == null || name != f.name.toLowerCase()) return name;
    final piece = builtInPieceWord(f);
    return pluralOf(piece) == name ? piece : name;
  }

  @override
  String toString() => 'MealItem($label, ${proteinG.toStringAsFixed(1)} g)';
}

/// Grams (or ml) of [food] in [amount] [unit]s; a usual serving without an amount.
double gramsOf(Food food, double? amount, String? unit) {
  if (amount == null) return food.servingG;
  return switch (unit) {
    'g' || 'ml' => amount,
    'kg' || 'litre' => amount * 1000,
    'glass' || 'cup' || 'bowl' || 'katori' || 'plate' || 'serving' || 'packet' => amount * food.servingG,
    'tbsp' => amount * 15,
    'tsp' => amount * 5,
    'handful' => amount * 30,
    'piece' => amount * (food.pieceG ?? _cutPieceG[food.name] ?? food.servingG),
    _ => amount * (food.pieceG ?? food.servingG),
  };
}

/// A piece of a food the list weighs by the serving, said as "pieces":
/// a cube of chicken tikka or paneer tikka, a curry piece, a slice of fried
/// fish, a prawn. Typical cooked weights, so "4 pieces of chicken tikka" is
/// about 100 g rather than four servings.
const _cutPieceG = {
  'chicken breast': 25.0, 'chicken': 30.0, 'chicken curry': 30.0, 'paneer': 25.0, 'tofu': 25.0, 'fish': 60.0,
  'mutton': 35.0, 'beef': 30.0, 'prawns': 12.0,
};

/// Something you ate or drank, with one or more items.
final class MealIntent extends VoiceIntent {
  const MealIntent(this.items, {this.slot});

  final List<MealItem> items;

  /// "Breakfast", "Lunch", "Snack", "Dinner" or "Post-workout" when you
  /// said it; otherwise the app picks one by the time.
  final String? slot;

  int get proteinG => items.fold(0.0, (s, i) => s + i.proteinG).round();

  /// The sum of one value over the items. A food or saved meal that leaves
  /// it unknown leaves the sum unknown too, rather than too low; words the
  /// food list doesn't know carry no numbers and are left out of it.
  int? _sum(double? Function(MealItem) of) {
    if (items.any((i) => i.estimated && of(i) == null)) return null;
    final values = [for (final i in items) if (of(i) != null) of(i)!];
    return values.isEmpty ? null : values.fold(0.0, (s, v) => s + v).round();
  }

  int? get carbsG => _sum((i) => i.carbsG);
  int? get fatG => _sum((i) => i.fatG);
  int? get kcal => _sum((i) => i.kcal);

  /// What goes in the meal log: "2 eggs, 1 roti".
  String get description {
    final text = items.map((i) => i.label).join(', ');
    return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
  }

  MealIntent withItems(List<MealItem> items) => MealIntent(items, slot: slot);

  MealIntent withSlot(String? slot) => MealIntent(items, slot: slot);

  @override
  String get summary => proteinG > 0 ? '$description · $proteinG g protein' : description;

  @override
  String toString() => 'MealIntent($items, slot: $slot)';
}

/// An exercise you did: sets and reps (with a weight), or time and distance.
final class WorkoutIntent extends VoiceIntent {
  const WorkoutIntent({
    required this.exercise,
    required this.kind,
    this.sets,
    this.reps,
    this.kg,
    this.km,
    this.seconds,
  });

  /// The exercise's name: yours, the library's, or "Workout".
  final String exercise;
  final ExerciseKind kind;
  final int? sets;
  final int? reps;

  /// Weight lifted per rep.
  final double? kg;

  /// Distance, for a run, walk or ride.
  final double? km;

  /// Time per set (a plank), or the whole time for cardio.
  final int? seconds;

  /// The time in whole minutes, when there is one.
  int? get minutes => seconds == null ? null : (seconds! / 60).round();

  WorkoutIntent copyWith({int? sets, int? reps, double? kg, double? km, int? seconds, bool clearKg = false}) =>
      WorkoutIntent(
        exercise: exercise,
        kind: kind,
        sets: sets ?? this.sets,
        reps: reps ?? this.reps,
        kg: clearKg ? null : kg ?? this.kg,
        km: km ?? this.km,
        seconds: seconds ?? this.seconds,
      );

  /// "3 × 12", "45 s", "5 km · 30 min".
  String get detail {
    final s = sets ?? 1;
    String time(int sec) => sec < 60 ? '$sec s' : sec % 60 == 0 ? '${sec ~/ 60} min' : '${sec ~/ 60} min ${sec % 60} s';
    if (kind == ExerciseKind.timed) {
      final parts = [
        if (km != null) '${_kg(km!)} km',
        if (seconds != null) s > 1 ? '$s × ${time(seconds!)}' : time(seconds!),
      ];
      return parts.join(' · ');
    }
    final r = reps ?? 0;
    final base = s > 1 ? '$s × $r' : '$r reps';
    return kg == null ? base : '$base · ${_kg(kg!)} kg';
  }

  @override
  String get summary => detail.isEmpty ? exercise : '$exercise $detail';

  @override
  String toString() => 'WorkoutIntent($summary)';
}

/// Study time, on a track or a topic.
final class StudyIntent extends VoiceIntent {
  const StudyIntent({required this.minutes, this.track, this.topic, this.mode = FocusMode.learn});

  final int minutes;

  /// One of your tracks, when you named it.
  final String? track;

  /// Other words about what you studied ("channels").
  final String? topic;
  final FocusMode mode;

  StudyIntent copyWith({int? minutes, FocusMode? mode}) =>
      StudyIntent(minutes: minutes ?? this.minutes, track: track, topic: topic, mode: mode ?? this.mode);

  /// "Go backend · channels".
  String? get about {
    final parts = [?track, ?topic];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  String get summary {
    final what = switch (mode) {
      FocusMode.learn => 'study',
      FocusMode.practise => 'practice',
      FocusMode.revise => 'revision',
    };
    final a = about;
    return '$minutes min $what${a == null ? '' : ' · $a'}';
  }

  @override
  String toString() => 'StudyIntent($summary)';
}

/// A weigh-in.
final class WeightIntent extends VoiceIntent {
  const WeightIntent(this.kg);

  final double kg;

  WeightIntent withKg(double kg) => WeightIntent(kg);

  @override
  String get summary => 'Weight ${_kg(kg)} kg';

  @override
  String toString() => 'WeightIntent($kg)';
}

/// Something you did: one of today's activities, ticked off, or, when your
/// plan has nothing like it, a new item for today that is done already.
final class DoneIntent extends VoiceIntent {
  const DoneIntent(this.activity, {this.planned = true, this.minutes});

  /// The activity's title, as it is in your plan (or as it will be added).
  final String activity;

  /// Whether it is in today's plan; otherwise it is added to today, done.
  final bool planned;

  /// How long it took, when you said ("meditated for 15 minutes") or
  /// the app filled it in for something added to today.
  final int? minutes;

  DoneIntent copyWith({String? activity, int? minutes}) =>
      DoneIntent(activity ?? this.activity, planned: planned, minutes: minutes ?? this.minutes);

  @override
  String get summary => planned
      ? '$activity done'
      : ['$activity done', if (minutes != null) '$minutes min', 'added to today'].join(' · ');

  @override
  String toString() =>
      planned ? 'DoneIntent($activity)' : 'DoneIntent($activity, new${minutes == null ? '' : ', $minutes min'})';
}

/// Something to do later: a one-off or a repeat for your plan, with an
/// alert on time ("remind me to call mom at 7", "gym at 6 every weekday").
final class ScheduleIntent extends VoiceIntent {
  const ScheduleIntent({
    required this.title,
    required this.start,
    required this.saidAt,
    this.minutes,
    this.repeat = const PlanRepeat.once(),
    this.alertBefore = 0,
    this.timeSaid = true,
  });

  /// [plan], as read from words said at [now].
  factory ScheduleIntent.of(SpokenPlan plan, DateTime now) => ScheduleIntent(
        title: plan.title,
        start: plan.start,
        saidAt: now,
        minutes: plan.minutes,
        repeat: plan.repeat,
        alertBefore: plan.alertBefore,
        timeSaid: plan.timeSaid,
      );

  /// What to do: "Call mom", "Meeting with the team", or "Reminder".
  final String title;

  /// When it starts, to the minute; for a repeat, the first time it comes.
  final DateTime start;

  /// When it was said, so [summary] can say "today" or "tomorrow".
  final DateTime saidAt;

  /// How long it lasts; null leaves it to what it is (a call, a meeting…).
  final int? minutes;

  /// Once, or the weekdays it repeats on.
  final PlanRepeat repeat;

  /// Minutes before the start to alert: 0 alerts on time, -1 not at all.
  final int alertBefore;

  /// Whether a time of day was said or picked. A plan without one asks for
  /// its time before it is added; until then [start]'s time is only a
  /// placeholder.
  final bool timeSaid;

  /// Minutes since midnight, as the plan keeps a start.
  int get startMin => start.hour * 60 + start.minute;

  /// The start's day, as the plan keeps a one-off: "2026-12-21".
  String get onceDay => dateKey(start);

  ScheduleIntent copyWith({
    String? title,
    DateTime? start,
    int? minutes,
    PlanRepeat? repeat,
    int? alertBefore,
    bool? timeSaid,
  }) =>
      ScheduleIntent(
        title: title ?? this.title,
        start: start ?? this.start,
        saidAt: saidAt,
        minutes: minutes ?? this.minutes,
        repeat: repeat ?? this.repeat,
        alertBefore: alertBefore ?? this.alertBefore,
        timeSaid: timeSaid ?? this.timeSaid,
      );

  /// The same plan once, on [day] at its time.
  ScheduleIntent onDay(DateTime day) => copyWith(
        start: DateTime(day.year, day.month, day.day, start.hour, start.minute),
        repeat: const PlanRepeat.once(),
      );

  /// The same plan at [minute] of the day, a time now chosen: on its day
  /// for a one-off, or tomorrow when that time today has passed at [now];
  /// from the first time it comes after [now] for a repeat.
  ScheduleIntent atMinute(int minute, DateTime now) {
    if (!repeat.isOnce) return copyWith(start: _firstOn(repeat.mask, minute, now), timeSaid: true);
    var at = DateTime(start.year, start.month, start.day, minute ~/ 60, minute % 60);
    if (dayOf(at) == dayOf(now) && !at.isAfter(now)) at = DateTime(at.year, at.month, at.day + 1, at.hour, at.minute);
    return copyWith(start: at, timeSaid: true);
  }

  /// The same plan repeating as [r], from the first time it comes after
  /// [now]; once, it stays on the day it starts.
  ScheduleIntent repeating(PlanRepeat r, DateTime now) =>
      r.isOnce ? copyWith(repeat: r) : copyWith(repeat: r, start: _firstOn(r.mask, startMin, now));

  /// Whether it is a one-off whose time has already passed at [now]; one
  /// with no time yet hasn't.
  bool passedAt(DateTime now) => repeat.isOnce && timeSaid && !start.isAfter(now);

  /// When, in a few words, seen from when it was said: "today 7:00 PM",
  /// "tomorrow 9:00 AM", "Fri 25 Dec 4:00 PM", "weekdays 6:00 PM", and the
  /// year for a day a year or more away ("Wed 1 Mar 2028 9:00 AM"). With no
  /// time yet, only the day: "tomorrow", "weekdays".
  String get when {
    final String day;
    if (!repeat.isOnce) {
      day = repeat.short;
    } else {
      final days = (dayOf(start).difference(dayOf(saidAt)).inHours / 24).round();
      day = switch (days) {
        0 => 'today',
        1 => 'tomorrow',
        _ => planDate(start, saidAt),
      };
    }
    return timeSaid ? '$day ${fmtTime(start)}' : day;
  }

  @override
  String get summary => '$title · $when';

  @override
  String toString() =>
      'ScheduleIntent($title, $start, ${minutes ?? '-'} min, ${repeat.phrase}, alert $alertBefore)';
}

/// The first time at [minute] of the day, on one of [mask]'s weekdays,
/// after [now]; today at that time when the mask has no days.
DateTime _firstOn(int mask, int minute, DateTime now) {
  DateTime at(int days) => DateTime(now.year, now.month, now.day + days, minute ~/ 60, minute % 60);
  for (var i = 0; i < 8; i++) {
    if (DayMask.has(mask, at(i).weekday) && at(i).isAfter(now)) return at(i);
  }
  return at(0);
}

/// Words that weren't understood; nothing is logged for them.
final class UnknownIntent extends VoiceIntent {
  const UnknownIntent(this.text);

  final String text;

  @override
  String get summary => 'Not sure about “$text”';

  @override
  String toString() => 'UnknownIntent($text)';
}

// ---- Small formatting helpers ----

String _kg(double v) {
  final s = v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// 0.5 → "½", 1.5 → "1½", 2 → "2", 2.4 → "2.4".
String fmtAmount(double v) {
  final whole = v.floor();
  final frac = v - whole;
  const parts = [(0.25, '¼'), (0.5, '½'), (0.75, '¾')];
  for (final (at, sign) in parts) {
    if ((frac - at).abs() < 0.01) return whole == 0 ? sign : '$whole$sign';
  }
  if ((v - v.roundToDouble()).abs() < 0.01) return '${v.round()}';
  return _kg(v);
}

/// "egg" → "eggs", "masala dosa" → "masala dosas", "sandwich" → "sandwiches",
/// "potato" → "potatoes" but "momo" → "momos" (see [esAfterO]).
String pluralOf(String name) {
  if (name.endsWith('s')) return name;
  if (RegExp(r'(?:ch|sh|x)$').hasMatch(name)) return '${name}es';
  if (name.endsWith('o')) return esAfterO.contains(name.split(' ').last) ? '${name}es' : '${name}s';
  if (RegExp(r'[^aeiou]y$').hasMatch(name)) return '${name.substring(0, name.length - 1)}ies';
  return '${name}s';
}

String _num(double v) {
  if ((v - v.roundToDouble()).abs() < 1e-9) return '${v.round()}';
  var s = v.toStringAsFixed(3);
  while (s.endsWith('0')) {
    s = s.substring(0, s.length - 1);
  }
  return s.endsWith('.') ? s.substring(0, s.length - 1) : s;
}

// ---- Tidying the words ----

const _ones = {
  'zero': 0, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9,
  'ten': 10, 'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14, 'fifteen': 15, 'sixteen': 16,
  'seventeen': 17, 'eighteen': 18, 'nineteen': 19,
};
const _tens = {
  'twenty': 20, 'thirty': 30, 'forty': 40, 'fourty': 40, 'fifty': 50, 'sixty': 60, 'seventy': 70, 'eighty': 80,
  'ninety': 90,
};

final _digits = RegExp(r'^\d+(?:\.\d+)?$');
final _wholeDigits = RegExp(r'^\d+$');

/// Reads a spoken number from word [start]: "seventy two point four",
/// "a hundred and fifty", "2 point 5". Returns it and the word after it.
(double, int)? _readNumber(List<String> w, int start) {
  var j = start;
  var total = 0.0, group = 0.0;
  // 0 nothing yet, 1 ones, 2 tens, 3 hundred, 4 thousand, 5 digits.
  var last = 0;
  if ((w[j] == 'a' || w[j] == 'an') && j + 1 < w.length && (w[j + 1] == 'hundred' || w[j + 1] == 'thousand')) {
    group = 1;
    last = 1;
    j++;
  }
  while (j < w.length) {
    final x = w[j];
    final one = _ones[x], ten = _tens[x];
    if (last == 0 && _digits.hasMatch(x)) {
      group = double.parse(x);
      last = 5;
    } else if (one != null && (last == 0 || last == 3 || last == 4 || (last == 2 && one < 10))) {
      group += one;
      last = 1;
    } else if (ten != null && (last == 0 || last == 3 || last == 4)) {
      group += ten;
      last = 2;
    } else if (x == 'hundred' && (last == 1 || last == 5) && group < 100) {
      group *= 100;
      last = 3;
    } else if (x == 'thousand' && (last == 1 || last == 2 || last == 3 || last == 5)) {
      total += group * 1000;
      group = 0;
      last = 4;
    } else if (x == 'and' &&
        (last == 3 || last == 4) &&
        j + 1 < w.length &&
        (_ones.containsKey(w[j + 1]) || _tens.containsKey(w[j + 1]))) {
      // "a hundred and fifty"
    } else if (x == 'point' && last != 4 && j + 1 < w.length) {
      // "Point five" on its own is half.
      final decimals = StringBuffer();
      var k = j + 1;
      if (_wholeDigits.hasMatch(w[k])) {
        decimals.write(w[k]);
        k++;
      } else {
        while (k < w.length && (_ones[w[k]] ?? 10) < 10) {
          decimals.write(_ones[w[k]]);
          k++;
        }
      }
      if (decimals.isEmpty) break;
      return (total + group.truncateToDouble() + double.parse('0.$decimals'), k);
    } else {
      break;
    }
    j++;
  }
  if (last == 0) return null;
  return (total + group, j);
}

String _wordsToNumbers(String s) {
  final w = s.split(' ');
  final out = <String>[];
  var i = 0;
  while (i < w.length) {
    final r = _readNumber(w, i);
    if (r == null) {
      out.add(w[i]);
      i++;
    } else {
      out.add(_num(r.$1));
      i = r.$2;
    }
  }
  return out.join(' ');
}

const _measures = r'litres?|liters?|ltrs?|hours?|hrs?|kgs?|kilos?|glass(?:es)?|bottles?|cups?|plates?|bowls?|'
    r'km|kilomet(?:er|re)s?|minutes?|mins?|scoops?';

String _fractions(String s) {
  String r(String pattern, String Function(Match m) to) => s = s.replaceAllMapped(RegExp(pattern), to);
  double n(Match m, [int g = 1]) => double.tryParse(m[g]!) ?? 1;
  r(r'\bhalf (?:a )?dozen\b', (_) => '6');
  r(r'\b(\d+(?:\.\d+)?) dozens?\b', (m) => _num(n(m) * 12));
  r(r'\b(?:a )?dozen\b', (_) => '12');
  r(r'\b(?:a )?couple(?: of)?\b', (_) => '2');
  r(r'\ba few\b', (_) => '3');
  r(r'\b(\d+(?:\.\d+)?) and (?:a )?half\b', (m) => _num(n(m) + 0.5));
  r(r'\b(\d+(?:\.\d+)?) and (?:a )?quarter\b', (m) => _num(n(m) + 0.25));
  r('\\b(a|an|\\d+(?:\\.\\d+)?) ($_measures) and (?:a )?half\\b', (m) => '${_num(n(m) + 0.5)} ${m[2]}');
  r(r'\b(\d+(?:\.\d+)?) quarters?(?: of)?(?: an?)?\b', (m) => _num(n(m) * 0.25));
  r(r'\b(?:a )?quarter(?: of)?(?: an?)?\b', (_) => '0.25');
  r(r'\b(?:a )?half(?: of)?(?: an?)?\b', (_) => '0.5');
  r(r'\bdedh\b', (_) => '1.5');
  return s;
}

/// Units said after "a" or "an", which then mean one.
const _afterA = r'glass|bottle|cup|mug|sip|tumbler|litre|liter|kg|kilo|hour|minute|min|second|bowl|katori|plate|'
    r'scoop|slice|piece|handful|serving|portion|helping|set|tablespoon|teaspoon|spoon|km|kilometre|kilometer|packet';

String _units(String s) {
  String r(String pattern, String Function(Match m) to) => s = s.replaceAllMapped(RegExp(pattern), to);
  r(r'(\d+) ?k steps\b', (m) => '${m[1]}000 steps');
  r('\\b(?:a|an) ((?:small|big|large|full|tall|medium) )?($_afterA)\\b', (m) => '1 ${m[1] ?? ''}${m[2]}');
  r(r'\b(\d+(?:\.\d+)?) ?(?:kilo ?grams?|kgs?|kilos?|kilo)\b', (m) => '${m[1]} kg');
  r(r'\b(\d+(?:\.\d+)?) ?(?:grams?|grammes?|gms?|gm|g)\b', (m) => '${m[1]} g');
  r(r'\b(\d+(?:\.\d+)?) ?(?:milli ?lit(?:er|re)s?|mls?)\b', (m) => '${m[1]} ml');
  r(r'\b(\d+(?:\.\d+)?) ?(?:lit(?:er|re)s?|ltrs?|l)\b', (m) => '${m[1]} litre');
  r(r'\b(\d+(?:\.\d+)?) ?(?:kilo ?met(?:er|re)s?|kms?|k)\b', (m) => '${m[1]} km');
  r(r'\b(\d+(?:\.\d+)?) ?(?:minutes?|mins?)\b', (m) => '${m[1]} min');
  r(r'\b(\d+(?:\.\d+)?) ?(?:hours?|hrs?|hr|ghante|ghanta)\b', (m) => '${m[1]} hour');
  r(r'\b(\d+(?:\.\d+)?) ?(?:seconds?|secs?)\b', (m) => '${m[1]} sec');
  r(r'\b(\d+(?:\.\d+)?) ?(?:pounds?|lbs?)\b', (m) => '${_num((double.parse(m[1]!) * 0.4536 * 10).round() / 10)} kg');
  r(r'\b(\d+(?:\.\d+)?) ?miles?\b', (m) => '${_num((double.parse(m[1]!) * 1.609 * 10).round() / 10)} km');
  r(r'\b(\d+(?:\.\d+)?) hour (?:and )?(\d+) min\b', (m) => '${_num(double.parse(m[1]!) * 60 + int.parse(m[2]!))} min');
  return s;
}

/// Words speech recognition tends to get wrong for Indian food, and other
/// spellings, in the food list's spelling.
const _wordFixes = {
  'doll': 'dal', 'dolls': 'dal', 'dahl': 'dal', 'lassie': 'lassi', 'lassies': 'lassi', 'panir': 'paneer',
  'paner': 'paneer', 'chapathi': 'chapati', 'chapathis': 'chapatis', 'chappati': 'chapati', 'chappatis': 'chapatis',
  'chapaati': 'chapati', 'parantha': 'paratha', 'paranthas': 'parathas', 'channa': 'chana', 'chhole': 'chole',
  'cholay': 'chole', 'chholay': 'chole', 'cholle': 'chole', 'kichdi': 'khichdi', 'khichadi': 'khichdi',
  'rajmah': 'rajma', 'rajmaa': 'rajma', 'rotti': 'roti', 'rottis': 'rotis', 'roties': 'rotis', 'rooti': 'roti',
  'subji': 'sabzi', 'curds': 'curd', 'dhahi': 'dahi', 'paani': 'water', 'pani': 'water', 'idly': 'idli',
  'iddli': 'idli', 'dosha': 'dosa', 'doshas': 'dosas', 'upama': 'upma', 'pohaa': 'poha', 'sambhar': 'sambar',
  'panner': 'paneer', 'paneers': 'paneer', 'chamach': 'spoon', 'chammach': 'spoon', 'chamche': 'spoons',
  // Hindi and Marathi: eggs, chapatis, "and", "then".
  'ande': 'eggs', 'anday': 'eggs', 'andey': 'eggs', 'andi': 'eggs', 'poli': 'chapati', 'polya': 'chapatis',
  'aur': 'and', 'ani': 'and', 'aani': 'and', 'phir': 'then',
};

/// Hindi and Marathi numbers, read as numbers only before an amount or a
/// food ("do glass paani", "don poli"), so the English "do" stays a verb.
const _hindiNumbers = {
  'ek': 1, 'do': 2, 'don': 2, 'teen': 3, 'char': 4, 'chaar': 4, 'paanch': 5, 'panch': 5, 'paach': 5,
};

/// What may follow a Hindi or Marathi number for it to be one.
const _hindiCounted = {
  'glass', 'glasses', 'bottle', 'bottles', 'cup', 'cups', 'mug', 'mugs', 'katori', 'katoris', 'plate', 'plates',
  'bowl', 'bowls', 'litre', 'litres', 'liter', 'liters', 'ml', 'kg', 'km', 'g', 'scoop', 'scoops', 'spoon', 'spoons',
  'slice', 'slices', 'piece', 'pieces', 'minute', 'minutes', 'min', 'hour', 'hours', 'sets', 'set', 'reps',
  'ghante', 'ghanta',
};

/// Hindi and Marathi verbs, said last ("paani piya"), in English.
const _hindiVerbs = {
  'piya': 'drank', 'piye': 'drank', 'piyi': 'drank', 'pi': 'drank', 'pila': 'drank', 'pyalo': 'drank',
  'pyaylo': 'drank', 'pyayla': 'drank', 'pyayli': 'drank', 'pyayle': 'drank',
  'khaya': 'ate', 'khaye': 'ate', 'khayi': 'ate', 'khaayi': 'ate', 'khalla': 'ate', 'khalle': 'ate', 'khalli': 'ate',
  'kiya': 'did', 'kiye': 'did', 'kiyi': 'did', 'keli': 'did', 'kela': 'did',
  'khela': 'played', 'khele': 'played', 'kheli': 'played', 'khelalo': 'played',
  // Slept, which is soya chunks too (see [_sleptAt]).
  'soya': 'slept', 'soye': 'slept', 'soyi': 'slept',
};

/// "Soya" (slept) as a word, which is a food too.
const _hindiSleepVerbs = {'soya', 'soye', 'soyi'};

/// "I" in Hindi and Marathi.
const _hindiI = {'maine', 'mene', 'mainne', 'humne', 'hamne', 'mi'};

/// Hindi and Marathi words that say nothing to log: "today", "just now".
const _hindiQuiet = {'aaj', 'abhi'};

/// Where one part of a sentence ends and the next begins.
const _partBreaks = {',', 'and', 'then', 'also', 'plus'};

/// Hindi and Marathi said among English words, in the parser's English:
/// "maine 2 ande khaye" is "i ate 2 eggs", "do glass paani piya" is "drank
/// 2 glass water". A verb said last goes first in its part of the sentence.
/// "Kela" is "did" only where a verb goes ("yoga kela"); elsewhere it is a
/// banana ("ek kela khaya", "had a kela"). [isFood] adds your own foods to
/// what a number can count.
String _hindi(String s, bool Function(String word)? isFood) {
  s = s
      .replaceAll(RegExp(r'\b(?:pee|pi) (?:liya|liye|li)\b'), 'piya')
      .replaceAll(RegExp(r'\b(?:kha|khaa) (?:liya|liye|li)\b'), 'khaya')
      .replaceAll(RegExp(r'\bkar (?:liya|liye|li)\b'), 'kiya');
  final w = [for (final x in s.split(' ')) if (!_hindiQuiet.contains(x)) x];
  for (var i = 0; i + 1 < w.length; i++) {
    final n = _hindiNumbers[w[i]];
    if (n == null) continue;
    final next = w[i + 1];
    if (_hindiCounted.contains(next) || _anyFood.hasMatch(next) || (isFood?.call(next) ?? false)) w[i] = '$n';
  }
  final out = <String>[];
  var part = 0, partStart = 0;
  for (var i = 0; i < w.length; i++) {
    final x = w[i];
    if (_partBreaks.contains(x)) {
      out.add(x);
      part = out.length;
      partStart = i + 1;
      continue;
    }
    if (_hindiI.contains(x)) {
      out.add('i');
      continue;
    }
    final verb = _hindiVerbs[x];
    if (verb == null || !_hindiVerbAt(w, partStart, i, isFood)) {
      out.add(x);
      continue;
    }
    var at = part;
    while (at < out.length && out[at] == 'i') {
      at++;
    }
    out.insert(at, verb);
  }
  return out.join(' ');
}

/// Verbs of drinking, which are a name too: "Piya called".
const _hindiDrinkVerbs = {'piya', 'piye', 'piyi', 'pi', 'pila', 'pyalo', 'pyaylo', 'pyayla', 'pyayli', 'pyayle'};

/// Whether the Hindi or Marathi verb at [i] in [w] (its part starting at
/// [partStart]) is one: never first in its part ("Piya called"). "Kela" is
/// "did" only where a verb goes (see [_kelaDid]). A verb of drinking is one
/// only last in its part, right after what was drunk or how much ("paani
/// piya", "chai pi", "2 glass piya"), so "called Piya" keeps the name.
bool _hindiVerbAt(List<String> w, int partStart, int i, bool Function(String word)? isFood) {
  final x = w[i];
  if (i == partStart) return false;
  if (x == 'kela') return _kelaDid(w, partStart, i);
  if (_hindiSleepVerbs.contains(x)) return _sleptAt(w, partStart, i);
  if (!_hindiDrinkVerbs.contains(x)) return true;
  if (i + 1 < w.length && !_partBreaks.contains(w[i + 1]) && w[i + 1] != 'hai') return false;
  final before = w[i - 1];
  return _waterWords.contains(before) ||
      _digits.hasMatch(before) ||
      _hindiCounted.contains(before) ||
      _anyFood.hasMatch(before) ||
      (isFood?.call(before) ?? false);
}

/// Whether "kela" at [i] in [w] (its part starting at [partStart]) is the
/// Marathi "did", as in "yoga kela": last in its part, after something
/// done rather than a count, with nothing eaten in the part. Otherwise it
/// is a banana: "kela", "ek kela", "had a kela".
bool _kelaDid(List<String> w, int partStart, int i) {
  if (i == partStart || (i + 1 < w.length && !_partBreaks.contains(w[i + 1]))) return false;
  final before = w[i - 1];
  if (_digits.hasMatch(before) || const {'a', 'an', 'one', 'the'}.contains(before)) return false;
  return !w.sublist(partStart, i).any((x) => _eatingWords.contains(x) || _hindiVerbs[x] == 'ate');
}

/// Whether "soya" at [i] in [w] (its part starting at [partStart]) is the
/// Hindi "slept", as in "8 ghante soya" or "raat ko late soya": last in its
/// part, after how long or when rather than a count or an amount, with
/// nothing eaten in the part. Otherwise it is soya chunks: "100 g soya",
/// "had soya", "soya khaya".
bool _sleptAt(List<String> w, int partStart, int i) {
  if (i + 1 < w.length && !_partBreaks.contains(w[i + 1]) && w[i + 1] != 'hai' && w[i + 1] != 'tha') return false;
  final before = w[i - 1];
  if (_digits.hasMatch(before) || (_hindiCounted.contains(before) && !before.startsWith('ghant'))) return false;
  if (const {'a', 'an', 'one', 'the', 'some', 'of', 'with', 'and'}.contains(before)) return false;
  return !w.sublist(partStart, i).any((x) => _eatingWords.contains(x) || _hindiVerbs[x] == 'ate');
}

final _paani = RegExp(r'^paa?ni$');
final _puri = RegExp(r'^(?:puris?|pooris?)$');

/// Water by other names.
const _waterNames = r'water|waters';

/// Countable words a number can be heard as ("to glasses" is "2 glasses").
const _pluralUnits = {
  'glasses', 'bottles', 'cups', 'mugs', 'sips', 'tumblers', 'bowls', 'katoris', 'plates', 'scoops', 'slices',
  'pieces', 'sets', 'reps', 'servings', 'litres', 'liters', 'spoons', 'handfuls', 'rounds',
};

final _anyFood = RegExp('^(?:${foods.map((f) => f.pattern).join('|')})\$');

/// [isFood] tells whether a word is one of your own foods, as the built-in
/// ones are known here.
String _slips(String s, bool Function(String word)? isFood) {
  final w = s.split(' ');
  for (var i = 0; i + 1 < w.length; i++) {
    final n = switch (w[i]) {
      'to' || 'too' => 2,
      'for' || 'fore' => 4,
      'tree' || 'free' => 3,
      _ => null,
    };
    if (n == null) continue;
    final next = w[i + 1];
    final food = next.endsWith('s') && (_anyFood.hasMatch(next) || (isFood?.call(next) ?? false));
    // "Drank to glass of water": two, as "two glass" is said too; "drank
    // for glass" is four.
    final counted = i > 0 && _slipVerbs.contains(w[i - 1]) && _singleUnits.contains(next);
    // "Studied for too hours", "walked to kilometres": two. "For hours"
    // stays as said, and so does "listened to hours of music".
    final long = n == 2 && i > 0 && _longUnits.contains(next) && (w[i - 1] == 'for' || _longVerbs.contains(w[i - 1]));
    if (_pluralUnits.contains(next) || food || counted || long) w[i] = '$n';
  }
  return w.join(' ');
}

/// "Eight a banana" or "eight poha" is "ate": a count comes before what is
/// counted, so "eight" before "a", "the", or a food never counted in pieces
/// is the verb. "Eight idlis" and "at eight a m" stay numbers.
String _eight(String s) {
  if (!s.contains('eight')) return s;
  final w = s.split(' ');
  for (var i = 0; i + 1 < w.length; i++) {
    if (w[i] != 'eight' || (i > 0 && _timeWordSet.contains(w[i - 1]))) continue;
    final next = w[i + 1];
    final after = i + 2 < w.length ? w[i + 2] : '';
    final article = const {'a', 'an', 'the', 'my', 'some', 'half'}.contains(next) && after != 'm' && after != ',';
    final food = !next.endsWith('s') && foods.any((f) => f.pieceG == null && RegExp('^(?:${f.pattern})\$').hasMatch(next));
    if (article || food) w[i] = 'ate';
  }
  return w.join(' ');
}

/// [_timeWords], one by one.
const _timeWordSet = {'at', 'around', 'about', 'by', 'from', 'till', 'until', 'since', 'before', 'after', 'to'};

/// Verbs a count of something drunk or eaten comes right after.
const _slipVerbs = {'drank', 'drunk', 'drink', 'had', 'ate', 'sipped'};

/// How long or how far, which "to" or "too" can be heard before.
const _longUnits = {'hours', 'minutes', 'mins', 'kilometres', 'kilometers', 'kms'};

/// Verbs a "to" heard for "two" comes right after: "walked to kilometres".
const _longVerbs = {'walked', 'ran', 'jogged', 'cycled', 'swam', 'studied', 'meditated', 'practised', 'practiced'};

/// What a count comes before when said in the singular ("two glass").
const _singleUnits = {'glass', 'bottle', 'cup', 'mug', 'tumbler', 'litre', 'liter', 'bowl', 'katori', 'plate', 'scoop'};

final _filler = RegExp(r'\b(?:um+|uh+|hmm+|er|erm|okay|ok|please|actually|basically|yeah|you know|i mean|just now|'
    r'right now|this morning|this afternoon|this evening|tonight|today|in the morning|in the evening|'
    r'in the afternoon|at night)\b');

/// Words that put a time of day before a number: "at 7:30", "by 9 pm".
const _timeWords = r'(?:at|around|about|by|from|till|until|since|before|after)';

/// Units a decimal can be in, so "at 12.50 kg" is a weight, not a time.
const _decimalUnits = r'(?:kgs?|kilos?|kilograms?|g|gms?|grams?|ml|l|litres?|liters?|ltrs?|km|kms|miles?|lbs?|'
    r'pounds?|mins?|minutes?|hours?|hrs?|secs?|seconds?)';

/// A time of day ("at 7:30", "at 7.30", "5 pm", "7 o'clock", "6 baje"):
/// when something happened, not how much of it, so it goes before amounts are read.
final _clockTime = RegExp('(?:\\b$_timeWords\\s+)?\\b\\d{1,2}(?:[:.\\s]\\d{2})?\\s*'
    "(?:[ap]\\.?\\s?m\\b\\.?|o'?\\s?clock\\b|baje\\b|vajta\\b|vajata\\b)"
    '|\\b$_timeWords\\s+\\d{1,2}:\\d{2}\\b'
    '|\\b(?:at|by|from|till|until|since|before|after)\\s+(?:[01]?\\d|2[0-3])\\.[0-5]\\d\\b(?!\\s*$_decimalUnits\\b)');

/// Less of what goes into a dish: "kam oil wala", "kam cheeni wali", "less
/// sugar".
final _lessOfRe = RegExp(r'\b(?:kam|less) (?:cheeni|chini|sugar|tel|oil|namak|salt|mirchi|masala|ghee|spicy|meetha)'
    r'(?: (?:wala|wali|wale|vala|vali|vale|ki|ka|ke))?\b');

/// Tidies spoken or typed text: lower case, numbers as digits, units in one
/// spelling, common slips fixed ("Drank to glasses" → "drank 2 glasses").
/// [isFood] adds your own foods to the words a slip can come before ("ate
/// to protein bars").
String normalizeSpeech(String text, {bool Function(String word)? isFood}) {
  var s = text.toLowerCase();
  s = s.replaceAll(RegExp('[’‘`´]'), "'");
  s = s.replaceAll(_clockTime, ' ');
  // ".5 litre" is half a litre, not a sentence ending before "5 litre".
  s = s.replaceAllMapped(RegExp(r'(^|\s)\.(\d)'), (m) => '${m[1]}0.${m[2]}');
  s = s.replaceAll('h2o', 'water');
  s = s.replaceAll('½', ' 0.5 ').replaceAll('¼', ' 0.25 ').replaceAll('¾', ' 0.75 ');
  for (var i = 0; i < 2; i++) {
    s = s.replaceAllMapped(RegExp(r'(\d),(\d{3})\b'), (m) => '${m[1]}${m[2]}');
  }
  s = s.replaceAllMapped(RegExp(r'\b(\d+)/(\d+)\b'), (m) {
    final d = int.parse(m[2]!);
    return d == 0 ? ' ' : _num(int.parse(m[1]!) / d);
  });
  s = s.replaceAll('&', ' and ').replaceAll('+', ' plus ');
  s = s.replaceAllMapped(RegExp(r'(\d)\s*[x×*]\s*(\d)'), (m) => '${m[1]} x ${m[2]}');
  // Sentence ends become commas; a dot between digits stays a decimal point.
  s = s.replaceAll(RegExp(r'(?<!\d)\.|\.(?!\d)'), ',');
  s = s.replaceAll(RegExp(r'[!?;:\n\r\t]'), ',');
  s = s.replaceAllMapped(RegExp(r"\b(i|you|we|they)'(m|ve|ll|d|re)\b"), (m) {
    final rest = switch (m[2]) { 'm' => 'am', 've' => 'have', 'll' => 'will', 'd' => 'had', _ => 'are' };
    return '${m[1]} $rest';
  });
  s = s.replaceAll(RegExp(r"'s\b"), '').replaceAll("'", '');
  s = s.replaceAll(RegExp(r'[^a-z0-9., ]'), ' ');
  s = s.replaceAllMapped(RegExp(r'(\d)([a-z])'), (m) => '${m[1]} ${m[2]}');
  s = s.replaceAll(RegExp(r'\s*,\s*'), ' , ');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  s = _eight(s);
  s = _wordsToNumbers(s);
  // Times said in words ("at seven pm") are digits by now.
  s = s.replaceAll(_clockTime, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  // "Kam oil wala paratha" is a paratha made with less oil: the oil is not
  // a food of its own.
  s = s.replaceAll(_lessOfRe, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final words = s.split(' ');
  s = [
    for (var i = 0; i < words.length; i++)
      // Pani is water, but pani puri is a snack.
      _paani.hasMatch(words[i]) && i + 1 < words.length && _puri.hasMatch(words[i + 1])
          ? words[i]
          : _wordFixes[words[i]] ?? words[i],
  ].join(' ');
  s = s.replaceAll(RegExp(r'\bway protein\b'), 'whey protein');
  // Go is often called golang ("studied golang"; see [_Parser._matchTrack]).
  s = s.replaceAll(RegExp(r'\bgo lang\b'), 'golang');
  s = _hindi(s, isFood);
  // "Aloo ki sabzi", "methi chi bhaji": one dish, as "aloo sabzi" is.
  s = s.replaceAllMapped(RegExp(r'\b([a-z]+) (?:ki|ka|ke|wali|wala|wale|chi|cha|che|chya) (sabzi|sabji|subzi|bhaji)\b'),
      (m) => _foodWords.contains(m[1]) ? '${m[1]} ${m[2]}' : m[0]!);
  s = _fractions(s);
  // Slips first, so "to litres" is "2 litres" before litres are one unit.
  s = _slips(s, isFood);
  s = _units(s);
  // "Was a banana okay before gym" asks: "okay" goes with the other filler
  // words, so a question keeps it as "fine".
  s = s.replaceAllMapped(RegExp(r'^((?:is|was|are|were) (?:\S+ ){0,6}?)(?:okay|ok)\b'), (m) => '${m[1]}fine');
  s = s.replaceAll(_filler, ' ').replaceFirst(_greeting, '');
  // "Completed my workout too": "too" or "as well" at the end adds nothing.
  s = s.replaceAll(RegExp(r'\s+(?:too|as well)(?=\s*(?:[,.!?]|$))'), '');
  // "Ate too much, 3 samosas and 2 jalebis": what was eaten, said after;
  // "ate too much, had 4 rotis", "ate too much, felt heavy".
  s = s.replaceFirstMapped(
      RegExp(r"^((?:i |we )?(?:ate|had|eaten|drank)) too (?:much|many|little|less|few)(?: (?:today|tonight|again))?\s*,\s*"
          r"(?=([a-z0-9']+))"),
      (m) => const {'had', 'ate', 'eaten', 'drank', 'took', 'i', 'we', 'felt', 'feel', 'feeling', 'was', 'am', 'it',
            'so', 'and', 'then', 'but', 'my', 'stomach'}.contains(m[2])
          ? ''
          : '${m[1]} ');
  // "Had 2 rotis, ate too much": how much, said after, is no food.
  s = s.replaceAll(
      RegExp(r'\s*(?:,|\band\b)\s*(?:i |we )?(?:ate|had|eaten|drank) too (?:much|many|little|less|few)(?=\s*(?:[,.!?]|$))'),
      '');
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// A greeting said before something else: "good morning, woke up at 6…".
/// Said alone, it stays, to be shown as not understood.
final _greeting = RegExp(r'^\s*(?:hi|hello|hey|good (?:morning|afternoon|evening|night))\b\s*,?(?=\s*[a-z0-9])');

// ---- Splitting into clauses ----

final _separators = RegExp(r'\s*,\s*|\s+(?:and then|and also|and after that|after that|afterwards|then|also|plus|and)\s+');

/// A new action starts at these verbs, even without "and" before them.
/// "Finished" and "completed" start one only after something done: before
/// what was finished ("studied for 2 hours completed my evening walk", "gym
/// done finished yoga"), or before a count of an exercise ("walked 3 km
/// finished 20 pushups"). "Pushups finished 3 sets of 20", "meditation
/// completed 20 minutes", "gym completed at 7" and "studied DSA completed 2
/// chapters" are one.
final _actionStart = RegExp(r'\s+(?=(?:ate|had|drank|did|ran|walked|jogged|cycled|swam|studied|revised|practised|'
    r'practiced|learned|learnt|weighed|meditated|played)\b)|'
    r'(?<=\b(?:ate|had|drank|did|done|ran|walked|jogged|cycled|swam|studied|revised|practised|practiced|learned|learnt|'
    r'meditated|played)\b.*)\s+(?=(?:finished|completed)\s+(?!\d)'
    r'(?!(?:for|in|at|by|around|within|before|after|now|today|it|that|this|them|with|off|up|too)\b)\S)|'
    r'(?<=(?:\b(?:ate|had|drank|did|done|ran|walked|jogged|cycled|swam|studied|revised|practised|practiced|learned|'
    r'learnt|meditated|played)\b|\d).*)\s+(?=(?:finished|completed)\s+\d+(?:\.\d+)?\s+(?:[a-z]+\s+){0,2}?'
    r'(?:push ?ups?|pushups?|squats?|sit ?ups?|situps?|crunches|lunges|burpees|pull ?ups?|pullups?|planks?|surya|'
    r'namaskars?|jumping jacks|reps?|sets? of|km|laps?|rounds?|(?:min|minutes?|hours?|hrs?) of)\b)');

/// A question ("how much water did I drink", "is 3 litres of water
/// enough", "do 2 eggs have enough protein") is not something to log.
final _question = RegExp(r'^(?:how|what|whats|when|where|why|which|who|whose|is there|are there|is it|do i|did i|'
    r'does|have i|can you|could you|can i|should i|would you|will you|tell me|show me|'
    r'(?:is|was) (?:the|my|your|our|that|this)|(?:are|were) (?:the|my|your|our|you)|'
    r'(?:is|are|can|could|should|would|will) (?:an?\b|\d+(?:\.\d+)? (?!kg\b))|'
    r'(?:was|were) (?:an?\b|\d+(?:\.\d+)? (?!kg\b))[^,]*\b(?:enough|sufficient|adequate|'
    r'too (?:much|many|little|few|less)|okay|ok|fine|healthy|alright|normal|(?:the )?right (?:amount|quantity|portion|'
    r'choice|size|time)|right(?=\s*$)|correct|safe(?! to\b)|good for|bad for|necessary)\b|'
    r'do \d+(?:\.\d+)? .*\b(?:have|give|contain)\b)');

/// Plans, wishes and things that didn't happen: "I need to drink more
/// water", "didn't go to the gym", "study tomorrow", "no water since
/// morning", "paani nahi piya". "Kal" and "parso" are yesterday or
/// tomorrow, and the day before or after: never today. A remark or less
/// than usual is not an amount either: "the water was too cold", "paani
/// kam piya" (but "kam se kam" is "at least"), "had 1 roti less". "Before
/// going to bed" says when, not a plan. Nor is food given to others ("gave
/// the kids 2 glasses of milk"; but "ate the laddoos Asha gave me" and "dosa
/// served with sambar" are eaten), or how late or early one was ("was 30
/// minutes late for gym"; not "a 30 minute early morning walk").
final _notALog = RegExp(r'\b(?:need|needs|want|wants|wanna|gonna|(?<!\bbefore )(?<!\bafter )going to|have to|has to|'
    r'got to|gotta|should|'
    r'must|remind|reminder|will|shall|would|could|dont|didnt|doesnt|havent|hasnt|wont|cant|cannot|never|not|'
    r'forgot|forget|forgotten|remember|missed|plan to|planning to|try to|trying to|hope to|hoping to|about to|'
    r'yet to|goal|goals|target|targets|'
    r'tomorrow|yesterday|kal|parso|parson|buy|bought|buying|ran out|run out|out of|shopping|groceries|recipe|'
    r'nothing(?! else\b)|(?:ate|had|eaten|drank|drunk|eat|have|having) nothing else'
    r'(?! (?:but|except|other than|apart from|besides|than)\b)|nahi|nahin|nhi|'
    r'(?:no|0) (?:water|food|breakfast|lunch|dinner|meals?|snacks?|chai|tea|coffee)|'
    r'(?<!\b(?:ate|had|eaten|drank|drunk|eat|have|having)\b.*)(?:gave(?! up\b)|give(?! up\b)|giving|given|'
    r'served(?! with\b)|fed(?! up\b)|feed|feeding|offered)|'
    r'(?:was|were|am|is|are|reached|arrived|came|got|went to|left|joined|showed up|started|woke up|woke)\b[^,]*?\b'
    r'\d+ (?:min|hours?|hrs?) (?:late|early)(?! (?:morning|evening|night|afternoon|in the|at night|into)\b)|'
    r'(?:had|have|ate|eaten|drank|drunk) no|'
    r'(?:ate|had|eaten|drank|drunk) too (?:much|many|little|less|few)(?=\s*$)|'
    r'(?:the|this|that) water (?:was|is|tastes|tasted|smells|smelled|smelt)|'
    r'(?<!\bse )kam(?! se\b)(?! (?:cheeni|chini|sugar|tel|oil|namak|salt|mirchi|masala|ghee|spicy|meetha)\b)|'
    r'less(?= than\b| *$))\b');

/// Advice or a habit, not something done now: "drink 3 litres of water
/// daily", "eat 2 bananas every day", "have 2 to 3 eggs every morning",
/// "eat 3 to 4 rotis at night".
final _habitSaid = RegExp(r'^(?:(?:i|we|you|always|usually|just|also) )*(?:eat|drink|have|take|walk|run|jog)\b.*'
    r'(?:\b(?:daily|everyday|every (?:day|morning|evening|night|week)|each day|per day|a day|regularly)\b|'
    r'\b\d+ to \d+\b)');

/// Errands, said as a task or as done: "pick up 2 litres of milk", "order
/// biryani", "pay 200 for the milk", "paid the milk bill", "take the dal to
/// Asha". What they name was never eaten or drunk, whatever food or amount
/// it is. Coming back from a workout is the workout: "returned from my 5 km
/// morning run".
final _errandSaid = RegExp(r'^(?:(?:i|we|lets|let us|let|so|then|also|just|already|have|has|had|will|to|need to|'
    r'have to) )*(?:pick(?:ed|ing)? up|pick|picked|collect(?:ed|ing)?|order(?:ed|ing)?|pay|paid|paying|'
    r'return(?:ed|ing)?(?! from\b.*(?:\b\d+(?:\.\d+)? (?:km|min|hours?)\b|\b(?:run|walk|jog|ride|gym|swim\w*|trek|hike|'
    r'cycl\w*|practice|match|game|class|yoga|workout|training|session|badminton|tennis|cricket|football|basketball|'
    r'volleyball|hockey|kabaddi|cardio)s?\b))|send|sent|sending|courier(?:ed)?|get|getting|bring|brought|bringing|'
    r'(?:take|takes|taking|took) (?!\d+ (?:min|hours?|hrs?|sec)\b)(?:\S+ ){1,5}?to (?!(?:eat|have|drink|finish|complete|'
    r'do)\b)|buy|cook|cooked|'
    r'cooking|fetch(?:ed)?|deliver(?:ed)?|call|phone|text|email|message|whatsapp|visit|fix|repair)\b');

/// Words that begin a sentence about something already done:
/// "meditated", "walked the dog", "took my vitamins".
final _pastStart = RegExp(r'^(?:i )?(?:(?:have|just|already|also) )*(?:[a-z]{3,}ed|did|went|took|read|wrote|slept|'
    r'woke|sat|ran)\b');

/// Saying that was all: "had 2 eggs, nothing else", "that's it".
final _saidAll = RegExp(r"^(?:(?:and|so|that's|thats|that is|is) )*(?:nothing (?:else|more)|that'?s (?:it|all)|that (?:it|all)|"
    r"that is (?:it|all)|that'?s about it|bas|bas itna|bas itna hi|itna hi|aur kuch nahi|aur kuch nahin)$");

/// Words that say nothing on their own.
const _quiet = {
  'and', 'then', 'also', 'so', 'well', 'just', 'like', 'i', 'have', 'we', 'um', 'uh', 'okay', 'ok', 'right', 'now',
  'yes', 'no', 'the', 'a', 'an', 'after', 'before', 'that', 'it', 'is', 'was', 'am',
};

// ---- Recognising things ----

final _exerciseRes = [for (final e in exerciseLibrary) RegExp(e.pattern)];

/// Library words that mean something else too ("clean the room", "mood
/// swings"): they count only with sets, reps or a weight.
const _ambiguous = {'clean', 'swing', 'carry', 'twist', 'spin', 'mountain'};

/// What may follow a library word and still be the same word ("cycl" +
/// "ing", "walk" + "ed").
const _okTails = {'', 's', 'es', 'e', 'ed', 'er', 'ers', 'ing', 'ings', 'ning', 'ming', 'ging', 'ling', 'ping'};

/// Verbs that say a workout happened. "Running late" and "walking to the
/// shop" are not workouts, so the present tense counts only with numbers.
final _workoutVerb = RegExp(r'\b(?:did|done|ran|jogged|walked|cycled|swam|rode|lifted|benched|pressed|squatted|'
    r'trained|completed|finished|went for|went on)\b');
final _stepsRe = RegExp(r'\b(\d+) steps?\b');

/// Metres in one walking step, to turn steps into a distance.
const _stepM = 0.762;
final _metric = RegExp(r'\b\d+(?:\.\d+)? (?:sets?|reps?|x|by|into|kg|km|min|hour|sec|rounds?|times)\b');
final _strongMetric = RegExp(r'\b\d+(?:\.\d+)? (?:sets?|reps?|x|by|into|kg|rounds?)\b');
final _genericWorkout = RegExp(r'\b(workout|work out|worked out|working out|exercise|exercised|exercising|gym|'
    r'training|weights|weight training|cardio|session)\b');

final _setsOfReps = RegExp(r'\b(\d+) (?:sets?|rounds?) (?:of )?(\d+)\b(?! ?(?:kg|km|min|hour|sec|g|ml)\b)');
final _times = RegExp(r'\b(\d+) (?:x|by|into|cross|times) (\d+)\b(?! ?(?:kg|km|min|hour|sec|g|ml)\b)');
final _repsForSets = RegExp(r'\b(\d+) reps? (?:(?:for|x|by|into|of|in|and) )?(\d+) (?:sets?|rounds?)\b');
final _setsOnly = RegExp(r'\b(\d+) (?:sets?|rounds?)\b');
final _repsOnly = RegExp(r'\b(\d+) (?:reps?|repetitions?|times)\b');
final _kgRe = RegExp(r'\b(\d+(?:\.\d+)?) kg\b');
final _kmRe = RegExp(r'\b(\d+(?:\.\d+)?) km\b');
final _durationRe = RegExp(r'\b(\d+(?:\.\d+)?) (hour|min|sec)\b');

final _weighWord = RegExp(r'\b(?:weigh|weighs|weighed|weighing|weight|weigh in|weighin|weighted in)\b');
final _weightNot = RegExp(r'\b(?:goal|target|lose|lost|losing|gain|gained|gaining|want|wanna|should|lift|lifted|'
    r'lifting|sets?|reps?|dumbbells?|barbell|kettlebell|plates?|training|bodyweight|vest)\b');

final _waterWord = RegExp('\\b(?:$_waterNames)\\b');

/// Watering plants is not drinking: "water the plants", "give water to the
/// tulsi", "paudhon ko paani diya", "paudhon mein paani daala", "zadanna
/// paani ghatla". "Tulsi water" and "zaada paani" are drunk.
final _wateringRe = RegExp(r'\bwater (?:to )?(?:the |my |our |all (?:the |my |of the )?|some |these |those |both )?'
    r'(?:plants?|garden|lawn|grass|flowers?|trees?|tulsi|pots?|saplings?|seedlings?|crops?|fields?|herbs?|roses?|'
    r'bonsai|veggies|vegetables|money plant|balcony|terrace|kitchen garden)\b|'
    r'\b(?:(?:plants?|paudh\w*|podh\w*|ped|pedon|phool\w*|tulsi|gamle|gamlon|kyari\w*) '
    r'(?:ko|la|na|nna|mein|me|main|madhe|madhye|var|pe|par)|(?:garden|bagich\w*|baag|baug) (?:ko|la|na|nna)|'
    r'(?:z|jh|zh)aa?d(?:anna|ana|ala|aala|aana|aanna)) water\b');

/// Water that is not a drink: "water aerobics", "the water park", "the water
/// purifier".
final _waterThingRe = RegExp(r'\bwater (?:aerobics|polo|sports?|skiing|park|purifier|heater|geyser|tank|filter|pipes?|'
    r'supply|pump|motor|bill|level|tap|leak|leakage)\b');
final _drinkVerb = RegExp(r'\b(?:drank|drink|drinking|drunk|had|sipped|gulped|finished)\b');
final _waterAmount = RegExp(r'\b(\d+(?:\.\d+)?) (?:(small|big|large|full|tall|medium) )?'
    r'(ml|litre|glass(?:es)?|bottles?|cups?|mugs?|sips?|tumblers?)\b');

/// A count of glasses, bottles, cups or mugs that ends the text, before
/// what each holds: the "2 glasses of " in "2 glasses of 250 ml", or "2
/// steel bottles of ".
final _waterCount = RegExp(r'\b(\d+(?:\.\d+)?) (?:[a-z]+ )?(?:glass(?:es)?|bottles?|cups?|mugs?|tumblers?) of $');
final _waterNoise = RegExp(r'\b(?:\d+(?:\.\d+)?|drank|drink|drinking|drunk|had|have|sipped|gulped|finished|of|a|an|'
    r'my|i|some|more|another|small|big|large|full|tall|medium|ml|litre|glass|glasses|bottle|bottles|cup|cups|mug|'
    r'mugs|sip|sips|tumbler|tumblers|cold|warm|hot|plain|fresh|full|whole)\b');

final _studyVerb = RegExp(r'\b(studied|study|studying|learned|learnt|learning|learn|revised|revise|revising|'
    r'revision|practised|practiced|practise|practice|practising|practicing|prepped|prep|prepared|preparing|'
    r'coded|coding|solved)\b');
final _readVerb = RegExp(r'\b(?:read|reading)\b');
final _studyNoise = RegExp(r'\b(?:\d+(?:\.\d+)?|hour|min|sec|i|have|had|did|do|done|for|on|about|of|the|a|an|some|'
    r'my|bit|little|more|session|sessions|time|read|reading|after|before|with|in|and|to|was|is|am|been|went|'
    r'through|over|again|lesson|lessons|topic|topics|at|from|till|until|since|around)\b');

final _eatVerb = RegExp(r'\b(?:ate|eaten|eat|eating|drank|drink|drinking|consumed|snacked|munched)\b');
final _eatNoise = RegExp(r'\b(?:ate|eaten|eat|eating|drank|drink|drinking|drunk|consumed|snacked|munched|had|have|'
    r'having|i|my|some|the|also|just|more|another|little|bit|for|of|with|and)\b');

final _slotRe = RegExp(r'\b(?:for|at|in|as|with|during|after|before)?\s*(?:my |a |the )?(breakfast|brekkie|lunch|'
    r'dinner|supper|evening snacks?|snacks?|post workout|after (?:my |the )?(?:workout|gym|training)|pre workout|'
    r'before (?:my |the )?(?:workout|gym))\b');

const _unitAlt = r'g|kg|ml|litres?|glass(?:es)?|cups?|bowls?|katoris?|plates?|slices?|pieces?|pcs?|pc|scoops?|'
    r'tbsps?|tablespoons?|tsps?|teaspoons?|spoons?|handfuls?|servings?|portions?|helpings?|packets?|nos?';
// A number after "at" or "by" is a time: "met Kabir at 4 for coffee" is one coffee.
final _qtyBefore = RegExp('(?:^|\\s)(?<!\\b(?:at|by|till|until|since)\\s)(\\d+(?:\\.\\d+)?|a|an)\\s+'
    '(?:(?:small|big|large|medium|full|heaped|level|extra)\\s+)?'
    '(?:($_unitAlt)\\s+)?(?:of\\s+)?(?:(?!\\d)[a-z]+\\s+){0,2}\$');
final _qtyAfter = RegExp('^\\s*(?:[a-z]+\\s+)?(\\d+(?:\\.\\d+)?)\\s*($_unitAlt)\\b');
final _unknownFood = RegExp('^(?:(\\d+(?:\\.\\d+)?|a|an) )?(?:($_unitAlt) (?:of )?)?(.+)\$');

/// "glasses" → "glass", "tablespoons" → "tbsp"; null stays null.
String? _unitOf(String? raw) {
  if (raw == null) return null;
  return switch (raw) {
    'g' || 'kg' || 'ml' => raw,
    'litre' || 'litres' => 'litre',
    'glass' || 'glasses' => 'glass',
    'tbsp' || 'tbsps' || 'tablespoon' || 'tablespoons' || 'spoon' || 'spoons' => 'tbsp',
    'tsp' || 'tsps' || 'teaspoon' || 'teaspoons' => 'tsp',
    'piece' || 'pieces' || 'pc' || 'pcs' || 'no' || 'nos' => 'piece',
    'serving' || 'servings' || 'portion' || 'portions' || 'helping' || 'helpings' => 'serving',
    _ => raw.endsWith('s') ? raw.substring(0, raw.length - 1) : raw,
  };
}

double? _qty(String? raw) => raw == null
    ? null
    : raw == 'a' || raw == 'an'
        ? 1
        : double.tryParse(raw);

String _collapse(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Words that matter in a name, in one form: "meditation" and "Meditate"
/// both become "meditate", "gym" and "workout" both "workout".
const _synonyms = {
  'gym': 'workout', 'workouts': 'workout', 'exercise': 'workout', 'exercises': 'workout', 'training': 'workout',
  'train': 'workout', 'lifting': 'workout', 'weights': 'workout', 'meditation': 'meditate', 'meditat': 'meditate',
  'walking': 'walk', 'walk': 'walk', 'running': 'run', 'ran': 'run', 'jog': 'run', 'jogging': 'run',
  'reading': 'read', 'studying': 'study', 'studied': 'study', 'journaling': 'journal', 'journalling': 'journal',
  'diary': 'journal', 'stretching': 'stretch', 'stretches': 'stretch', 'medicine': 'meds', 'medicines': 'meds',
  'tablets': 'meds', 'pills': 'meds', 'bath': 'shower', 'bed': 'sleep', 'bedtime': 'sleep', 'sleeping': 'sleep',
  'slept': 'sleep', 'woke': 'wake', 'wrote': 'write', 'writing': 'write', 'supper': 'dinner',
};

const _nameStop = {
  'my', 'the', 'a', 'an', 'with', 'of', 'to', 'for', 'today', 'todays', 'this', 'and', 'at', 'in', 'on', 'is', 'was',
  'i', 'time', 'done', 'finished', 'completed', 'all', 'am', 'it', 'have', 'just', 'already', 'also', 'did', 'went',
  'took', 'taken', 'min', 'hour', 'sec', 'kg', 'km', 'ml', 'litre',
};

String _canon(String w) {
  final direct = _synonyms[w];
  if (direct != null) return direct;
  var s = w;
  if (s.length > 5 && s.endsWith('ing')) {
    s = s.substring(0, s.length - 3);
  } else if (s.length > 4 && s.endsWith('ed')) {
    s = s.substring(0, s.length - 2);
  } else if (s.length > 3 && s.endsWith('s') && !s.endsWith('ss')) {
    s = s.substring(0, s.length - 1);
  }
  return _synonyms[s] ?? s;
}

/// A kind of activity said in other words than its title: "gym", "workout"
/// and "training" all find a plan item with the gym icon.
class _DoneKind {
  _DoneKind(String words, this.icons,
      {this.title, this.category, this.workout = false, String? things, String? doing, String? said})
      : words = RegExp('\\b(?:$words${said == null ? '' : '|$said'})\\b'),
        titleWords = RegExp('\\b(?:$words)\\b'),
        things = things == null ? null : RegExp('^(?:$things)\$'),
        doing = doing == null ? null : RegExp('\\b(?:$doing)\\b');

  /// What it is called, spoken.
  final RegExp words;

  /// Its words that find a plan item by its title. Words only said of it
  /// ("chest", "legs") are left out: "Legs up the wall" is a stretch.
  final RegExp titleWords;

  /// Its words that name a thing rather than the doing ("book"): they
  /// count only with [doing] said too, so "finished the book" is reading
  /// and "took my books" is not.
  final RegExp? things;
  final RegExp? doing;

  /// Icons that plan items of this kind have.
  final Set<String> icons;

  /// Its name as a new item for today; null when it is only ever ticked
  /// off in the plan ("slept").
  final String? title;

  /// The category its items have, which settles a tie.
  final KCategory? category;

  /// Said with numbers, it is a workout ("walked 5 km", "did yoga for 30 minutes").
  final bool workout;
}

/// Muscles trained, said of a gym session: "chest and triceps done".
const _bodyParts = r'chest|triceps|biceps|shoulders|legs|abs|upper body|lower body';

/// Two or more of [_bodyParts] said together are one session: "chest and
/// triceps done" is "chest triceps done".
final _bodyPartsJoined = RegExp('\\b($_bodyParts)(?: and| ,)? (?=(?:$_bodyParts)\\b)');

final _doneKinds = [
  _DoneKind(
    r'gym|workouts?|work out|worked out|working out|exercise|exercised|exercising|training|trained|strength|'
    r'weight training|weights|lifting|lifted|leg day|chest day|back day|arm day|push day|pull day',
    {'gym'},
    title: 'Workout',
    category: KCategory.workout,
    workout: true,
    said: _bodyParts,
  ),
  _DoneKind(r'walk|walks|walked|walking|stroll|strolled|strolling', {'walk'}, title: 'Walk', workout: true),
  _DoneKind(r'run|runs|ran|running|jog|jogged|jogging', {'run'}, title: 'Run', workout: true),
  _DoneKind(r'yoga|stretch|stretches|stretched|stretching|mobility', {'stretch', 'yoga'},
      title: 'Stretching', workout: true),
  _DoneKind(r'meditate|meditated|meditating|meditation|pranayam|pranayama|breathing', {'meditate'},
      title: 'Meditation'),
  _DoneKind(r'read|reading|book|books|pages', {'read'},
      title: 'Reading', things: 'book|books|pages', doing: 'read|reading|finished|completed'),
  _DoneKind(r'deep work|focus|focused|study session', {'focus'}, title: 'Deep work', category: KCategory.focus),
  _DoneKind(r'slept|sleep|sleeping|bed|bedtime|lights out', {'sleep'}),
  _DoneKind(r'woke up|wake up|woke|got up', {'wake'}),
  _DoneKind(r'wind down|winding down|wound down|relax|relaxed|relaxing|unwind|unwound', {'winddown'}),
  // Meals, found by the words of their titles: every meal has the same icon.
  _DoneKind(r'breakfast|brekkie', const <String>{}, title: 'Breakfast', category: KCategory.meal),
  _DoneKind(r'lunch', const <String>{}, title: 'Lunch', category: KCategory.meal),
  _DoneKind(r'dinner|supper', const <String>{}, title: 'Dinner', category: KCategory.meal),
  _DoneKind(r'snacks?', const <String>{}, title: 'Snack', category: KCategory.meal),
];

/// Words that may come with a kind of activity and change nothing: "my
/// morning gym session", "meditated for 10 minutes".
final _kindNoise = RegExp(r'\b(?:\d+(?:\.\d+)?|min|hour|sec|i|my|the|a|an|for|of|to|at|in|on|some|bit|little|quick|'
    r'short|long|good|nice|deep|session|sessions|class|routine|practice|today|todays|morning|evening|afternoon|night|'
    r'daily|just|also|have|had|did|done|do|finished|completed|complete|went|go|got|been|was|is|am|all|over|with)\b');

/// "Complete my workout" and "finish reading" ask for something to be done;
/// they don't say it was.
final _asksDone = RegExp(r'^(?:complete|finish)\b');

Set<String> _keys(String text) => {
      for (final w in text.replaceAll(RegExp(r'\b(?:worked|working|work) out\b'), 'workout').split(' '))
        if (w.length > 1 && !_nameStop.contains(w) && !RegExp(r'^\d').hasMatch(w)) _canon(w),
    };

/// Which kind of thing a clause was, so the next one can carry on from it.
/// [ignored] is a plan or a wish ("buy milk and eggs"): the words after it
/// belong to it until a new verb starts something else. [errand] is the
/// same, but what is never fetched ([_notFetched]) is read after it.
enum _Kind { water, meal, workout, study, weight, done, ignored, errand }

/// What is never fetched on an errand, so it is logged even right after
/// one: "paid the bill, 30 minutes of yoga", "picked up Kabir, then 2
/// glasses of water".
final _notFetched = RegExp(r'\b\d+(?:\.\d+)? (?:min|mins|minutes?|hours?|hrs?)\b|\bglass(?:es)? of\b|\b\d+(?:\.\d+)? km\b');

/// Verbs that start something new rather than carry on from the clause before.
final _ownVerb = RegExp(r'\b(?:ate|eaten|had|drank|drunk|did|done|ran|walked|jogged|cycled|swam|studied|revised|'
    r'practised|practiced|learned|learnt|weighed|weigh|weight|finished|completed|went|took|log|add|meditated|played)\b');

/// What the clause before left behind.
class _Prev {
  const _Prev(this.kind, {this.eat = false, this.workout, this.study});

  final _Kind kind;

  /// It used a verb of eating ("ate"), so unknown words are food too.
  final bool eat;
  final WorkoutIntent? workout;
  final StudyIntent? study;
}

// ---- Second readings ----
//
// The phone mishears: "prank two glasses of walter" for "drank two glasses
// of water". A clause that makes no sense is read again with each word the
// app doesn't know swapped for the nearest word it does. The new reading is
// kept only when it then makes sense, and something said still stands as
// heard, so "thank you" or "the waiter was rude" never log anything.

/// Sounds a recogniser swaps at the start of a word: "prank" for "drank",
/// "classes" for "glasses", "fulka" for "phulka".
const _alikeStarts = [
  {'p', 'b', 'd', 't'},
  {'f', 'v', 'w', 'ph'},
  {'g', 'k', 'c', 'q'},
  {'s', 'z', 'c'},
  {'j', 'z'},
];

/// The first sound of [w], and the rest of it.
(String, String) _firstSound(String w) =>
    w.startsWith('ph') ? ('ph', w.substring(2)) : (w.substring(0, 1), w.substring(1));

/// How many edits [a] is from [b] (a letter added, dropped or changed, or
/// two side by side swapped), where a first sound swapped for one that
/// sounds alike costs nothing. More than [limit] comes back as limit + 1.
int _misheardDistance(String a, String b, int limit) {
  var d = _edits(a, b, limit);
  if (d == 0) return 0;
  final (fa, ra) = _firstSound(a);
  final (fb, rb) = _firstSound(b);
  if (fa != fb && _alikeStarts.any((g) => g.contains(fa) && g.contains(fb))) {
    final rest = _edits(ra, rb, limit);
    if (rest < d) d = rest;
  }
  return d;
}

/// Whether [heard] is [meant] a letter off, as typed or heard: a letter
/// more or less, or two side by side swapped, in a word of six letters or
/// more with its first letter right ("chiken", "sandwhich"). A letter
/// changed is not enough: "kheema" is not kheera.
bool _letterOff(String heard, String meant) {
  if (heard.length < 6 || meant.isEmpty || heard[0] != meant[0]) return false;
  final d = heard.length - meant.length;
  if (d == 0) {
    var i = 0;
    while (i < heard.length && heard[i] == meant[i]) {
      i++;
    }
    return i + 1 < heard.length &&
        heard[i] == meant[i + 1] &&
        heard[i + 1] == meant[i] &&
        heard.substring(i + 2) == meant.substring(i + 2);
  }
  if (d.abs() != 1) return false;
  final (long, short) = d > 0 ? (heard, meant) : (meant, heard);
  var i = 0;
  while (i < short.length && long[i] == short[i]) {
    i++;
  }
  return long.substring(i + 1) == short.substring(i);
}

/// Edits from [a] to [b] (optimal string alignment), capped at [limit] + 1.
int _edits(String a, String b, int limit) {
  if ((a.length - b.length).abs() > limit) return limit + 1;
  final n = a.length, m = b.length;
  var before = List<int>.filled(m + 1, 0);
  var last = List<int>.generate(m + 1, (j) => j);
  for (var i = 1; i <= n; i++) {
    final row = List<int>.filled(m + 1, 0)..[0] = i;
    var least = i;
    for (var j = 1; j <= m; j++) {
      final same = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1);
      var v = last[j - 1] + (same ? 0 : 1);
      if (last[j] + 1 < v) v = last[j] + 1;
      if (row[j - 1] + 1 < v) v = row[j - 1] + 1;
      if (i > 1 &&
          j > 1 &&
          a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
          a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1) &&
          before[j - 2] + 1 < v) {
        v = before[j - 2] + 1;
      }
      row[j] = v;
      if (v < least) least = v;
    }
    if (least > limit) return limit + 1;
    before = last;
    last = row;
  }
  return last[m] > limit ? limit + 1 : last[m];
}

/// The words a food's or an exercise's pattern matches, as far as they can
/// be listed: "rotis?|chapatt?is?" gives roti, rotis, chapati, chapatti…
/// What must come before or after a word is left out.
Iterable<String> _patternWords(String pattern) sync* {
  for (final s in _spellings(pattern, 0).$1) {
    for (final w in s.split(RegExp('[^a-z]+'))) {
      if (w.length >= 4) yield w;
    }
  }
}

/// The spellings [p] matches from [i] to the end of its group, a few dozen
/// at most, and where the group ends.
(List<String>, int) _spellings(String p, int i) {
  const most = 64;
  final alternatives = <String>[];
  var seq = [''];
  while (i < p.length && p[i] != ')') {
    final ch = p[i];
    if (ch == '|') {
      alternatives.addAll(seq);
      seq = [''];
      i++;
      continue;
    }
    List<String> atom;
    if (ch == '(') {
      if (p.startsWith('(?=', i) || p.startsWith('(?!', i) || p.startsWith('(?<=', i) || p.startsWith('(?<!', i)) {
        i = _groupEnd(p, i) + 1;
        continue;
      }
      final (inner, end) = _spellings(p, p.startsWith('(?:', i) ? i + 3 : i + 1);
      atom = inner;
      i = end + 1;
    } else if (ch == '[') {
      final end = p.indexOf(']', i);
      final body = p.substring(i + 1, end);
      atom = body.startsWith('^') ? [''] : [for (final c in body.split('')) c == '-' ? ' ' : c];
      i = end + 1;
    } else if (ch == r'\') {
      atom = switch (p[i + 1]) { 'b' || 'B' => [''], 's' => [' '], 'd' => ['1'], final e => [e] };
      i += 2;
    } else {
      atom = ch == '.' ? ['', ' '] : ch == '^' || ch == r'$' ? [''] : [ch];
      i++;
    }
    if (i < p.length) {
      switch (p[i]) {
        case '?' || '*':
          atom = ['', ...atom];
          i++;
        case '+':
          atom = [...atom, for (final a in atom) '$a$a'];
          i++;
        case '{':
          atom = ['', ...atom];
          i = p.indexOf('}', i) + 1;
      }
      if (i < p.length && p[i] == '?') i++;
    }
    seq = [for (final s in seq) for (final a in atom) '$s$a'];
    if (seq.length > most) seq = seq.sublist(0, most);
  }
  alternatives.addAll(seq);
  return (alternatives, i);
}

/// Where the group that opens at [i] in [p] closes.
int _groupEnd(String p, int i) {
  var depth = 0;
  for (var k = i; k < p.length; k++) {
    final c = p[k];
    if (c == r'\') {
      k++;
    } else if (c == '[') {
      k = p.indexOf(']', k);
    } else if (c == '(') {
      depth++;
    } else if (c == ')' && --depth == 0) {
      return k;
    }
  }
  return p.length - 1;
}

/// The app's own words a misheard word may become: verbs, amounts, water,
/// and what you do.
const _spokenWords = [
  'drank', 'drink', 'drinking', 'drunk', 'sipped', 'gulped', 'eaten', 'eating', 'consumed', 'snacked', 'munched',
  'having', 'done', 'jogged', 'walked', 'cycled', 'lifted', 'benched', 'pressed', 'squatted', 'trained', 'completed',
  'finished', 'went', 'took', 'studied', 'learned', 'learnt', 'revised', 'practised', 'practiced', 'weighed',
  'weight', 'meditated', 'stretched',
  'glass', 'glasses', 'bottle', 'bottles', 'cups', 'mugs', 'sips', 'tumbler', 'tumblers', 'litre', 'litres',
  'scoop', 'scoops', 'plate', 'plates', 'bowl', 'bowls', 'katori', 'katoris', 'slice', 'slices', 'piece', 'pieces',
  'serving', 'servings', 'spoon', 'spoons', 'handful', 'packet', 'packets', 'sets', 'reps', 'steps', 'rounds',
  'water', 'waters', 'paani',
  'workout', 'exercise', 'training', 'session', 'breakfast', 'lunch', 'dinner', 'snack', 'snacks', 'meditation',
  'reading', 'yoga', 'stretching', 'walking', 'running',
];

/// Verbs that say a drink, and nothing else: "had" is a meal or a class too.
const _drinkWords = {'drank', 'drink', 'drinking', 'drunk', 'sipped', 'gulped'};

/// What water comes in, said.
const _containerWords = {'glass', 'glasses', 'bottle', 'bottles', 'cups', 'mugs', 'sips', 'tumbler', 'tumblers'};

/// Water, said.
const _waterWords = {'water', 'waters', 'paani', 'pani'};

/// Verbs said of anything, which alone show nothing was heard right.
const _anyVerbs = {'had', 'have', 'having', 'did', 'done', 'went', 'took', 'finished', 'completed'};

/// Words that say something was eaten or drunk, or which meal it was.
const _eatingWords = {
  'ate', 'eat', 'eaten', 'eating', 'eats', 'had', 'have', 'having', 'has', 'drank', 'drink', 'drinking', 'drunk',
  'sipped', 'gulped', 'snacked', 'munched', 'breakfast', 'brekkie', 'brunch', 'lunch', 'dinner', 'supper', 'snack',
  'snacks',
};

/// Words that say something is finished.
const _doneWords = {'done', 'finished', 'completed', 'complete', 'over'};

/// Whether [w] names a kind of activity: "gym", "meditated", "reading".
bool _kindWord(String w) => _doneKinds.any((k) => k.words.hasMatch(w));

/// Words never swapped for another: they mean what they say, and some say
/// a clause is not something done ("want", "tomorrow").
const _keepAsSaid = {
  'this', 'that', 'these', 'those', 'with', 'from', 'have', 'been', 'were', 'they', 'them', 'then', 'than', 'what',
  'when', 'where', 'which', 'while', 'some', 'more', 'much', 'very', 'just', 'also', 'about', 'after', 'before',
  'again', 'still', 'here', 'there', 'their', 'your', 'yours', 'into', 'over', 'under', 'only', 'even', 'ever',
  'like', 'well', 'okay', 'yeah', 'sure', 'thanks', 'please', 'today', 'tonight', 'morning', 'evening', 'afternoon',
  'night', 'week', 'weekend', 'time', 'hour', 'hours', 'minute', 'minutes', 'second', 'seconds', 'need', 'needs',
  'want', 'wants', 'wanna', 'gonna', 'going', 'should', 'must', 'remind', 'reminder', 'will', 'shall', 'would',
  'could', 'dont', 'didnt', 'doesnt', 'havent', 'hasnt', 'wont', 'cant', 'cannot', 'never', 'forgot', 'forget',
  'forgotten', 'remember', 'missed', 'plan', 'planning', 'trying', 'hope', 'hoping', 'tomorrow', 'yesterday',
  'bought', 'buying', 'shopping', 'groceries', 'recipe', 'goal', 'goals', 'target', 'lose', 'lost', 'losing', 'gain',
  'gained', 'gaining', 'late', 'later', 'early',
  // Words of plans: "call Vikram" is never calf raises.
  'call', 'calls', 'called', 'calling', 'meet', 'meeting', 'meetings', 'schedule', 'scheduled', 'appointment', 'alarm',
  // Everyday words a letter or two from a food or an exercise: "a nice
  // lunch" is not rice, "talked for 20 minutes" is not a walk.
  'nice', 'tasty', 'past', 'break', 'sofa', 'idle', 'dear', 'chat', 'ride', 'roast', 'chinese', 'talk', 'talks',
  'talked', 'talking', 'work', 'works', 'worked', 'working', 'wait', 'waited', 'waiting', 'park', 'parked', 'parking',
  'beach', 'hike', 'hiked', 'hiking', 'mowing', 'sketch', 'sketched', 'sketching', 'burning', 'tips',
  // Asking, not saying it was done: "complete my workout" is not "completed".
  'complete', 'finish',
};

/// Words of the built-in foods.
final _foodWords = <String>{
  for (final f in foods) ...[..._patternWords(f.pattern), ...f.name.toLowerCase().split(RegExp('[^a-z]+'))],
}..removeWhere((w) => w.length < 4);

/// Every word the app knows of itself, its own words first, then the
/// foods, then the exercises.
final _builtInVocabulary = <String>{
  ..._spokenWords,
  ..._foodWords,
  for (final e in exerciseLibrary) ...[..._patternWords(e.pattern), ...e.name.toLowerCase().split(RegExp('[^a-z]+'))],
}.where((w) => w.length >= 4).toList();

/// Whether [w] is said of an exercise the library knows: "squats", "cycling".
bool _exerciseWord(String w) {
  for (final re in _exerciseRes) {
    final m = re.matchAsPrefix(w);
    if (m != null && m.end > 0 && _okTails.contains(w.substring(m.end))) return true;
  }
  return false;
}

/// Reads [text] and returns what to log, and what to plan, in the order
/// said. Words that aren't understood come back as [UnknownIntent]s; empty
/// text gives nothing. Plans ([ScheduleIntent]) are read only when the
/// context knows the time ([VoiceContext.now]).
List<VoiceIntent> parseUtterance(String text, {VoiceContext context = VoiceContext.empty}) =>
    _Parser(context).parse(text);

class _Parser {
  _Parser(this.ctx)
      : _foods = (ctx.foods ?? FoodBook.builtIn).matchers(normalizeSpeech),
        _yourFoods = (ctx.foods ?? FoodBook.builtIn).yourMatchers(normalizeSpeech),
        // A name with nothing left once tidied (one written in another
        // script) would be found in every clause, so it is left out.
        _acts = [
          for (final a in {...ctx.activities, for (final p in ctx.plan) p.title})
            if (normalizeSpeech(a) case final key when key.isNotEmpty) (a, key),
        ],
        _plan = [
          for (final p in ctx.plan)
            if (normalizeSpeech(p.title) case final key when key.isNotEmpty) (p, key),
          for (final a in ctx.activities)
            if (!ctx.plan.any((p) => p.title == a))
              if (normalizeSpeech(a) case final key when key.isNotEmpty) (VoicePlanItem(a), key),
        ],
        _tracks = [
          for (final t in ctx.tracks)
            if (normalizeSpeech(t) case final key when key.isNotEmpty) (t, key),
        ],
        _book = ctx.exerciseBook ?? ExerciseBook.builtIn,
        _exs = [
          for (final e in ctx.exercises)
            if (normalizeSpeech(e) case final key when key.isNotEmpty) (e, key),
          // Your exercises and the other names you gave any exercise.
          for (final (name, words) in ctx.exerciseBook?.spokenNames ?? const <(String, String)>[])
            if (normalizeSpeech(words) case final key when key.isNotEmpty) (name, key),
        ]..sort((a, b) => b.$2.length.compareTo(a.$2.length)),
        _meals = [
          for (final m in ctx.meals)
            if (normalizeSpeech(m.name) case final key when key.isNotEmpty) (m, key),
        ]..sort((a, b) => b.$2.length.compareTo(a.$2.length)),
        _sizes = _sizesOf(ctx.waterSizes ?? WaterSizeBook.builtIn) {
    final book = ctx.foods ?? FoodBook.builtIn;
    _names = [
      for (final (_, n) in _acts) n,
      for (final (_, n) in _tracks) n,
      for (final (_, n) in _exs) n,
      for (final (_, n) in _meals) n,
      // Your foods' names, so "rajma and rice" stays one food.
      for (final e in book.entries)
        if (e.isYours)
          for (final w in [e.name, ...e.aliases]) normalizeSpeech(w)
        else if (e.isChanged)
          for (final w in e.aliases) normalizeSpeech(w),
    ].where((n) => n.isNotEmpty).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
  }

  final VoiceContext ctx;

  /// Every food to listen for, in the order they claim words: yours first.
  final List<(RegExp, Food)> _foods;

  /// Your own foods alone.
  final List<(RegExp, Food)> _yourFoods;
  final List<(String, String)> _acts;

  /// Today's activities with what they are, in the plan's order.
  final List<(VoicePlanItem, String)> _plan;
  final List<(String, String)> _tracks;

  /// Your exercises first, then the library with your changes.
  final ExerciseBook _book;
  final List<(String, String)> _exs;
  final List<(KnownMeal, String)> _meals;

  /// The water sizes by what you might say, longest first, with their
  /// amounts and how to find them in a clause.
  final List<(String, int, RegExp)> _sizes;

  /// What [sizes] go by, said, each once: the first size to go by it.
  static List<(String, int, RegExp)> _sizesOf(WaterSizeBook sizes) {
    final heard = <String>{};
    return [
      for (final (words, ml) in sizes.spoken)
        if (normalizeSpeech(words) case final key when key.isNotEmpty && ml > 0 && heard.add(key))
          (
            key,
            ml,
            // A count may come first ("2 steel bottles"); a size word just
            // before it ("a big flask") makes it another drink.
            RegExp('(?:\\b(\\d+(?:\\.\\d+)?) )?(?<!\\b(?:small|big|large|tall|medium) )'
                '\\b${RegExp.escape(key)}(?:e?s)?\\b'),
          ),
    ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
  }

  /// Every name from your day, longest first.
  late final List<String> _names;

  /// Set by a clause that changes the exercise said just before it ("…, 80
  /// kg") rather than adding a new thing.
  bool _amends = false;

  /// A weight on its own: "80 kg", "with 12.5 kg dumbbells".
  static final _liftedKg =
      RegExp(r'^(?:at |with |using |of )?(\d+(?:\.\d+)?) kg(?: each(?: side| hand)?| per side| dumbbells?| barbell)?$');

  /// Whether [word] is one of your own foods, as a whole.
  bool _isYourFood(String word) => _yourFoods.any((f) => f.$1.firstMatch(word)?.group(0) == word);

  /// What [text] says, plans and logs in the order said. With the time
  /// known, the plan reader finds the plans first, on the words as heard
  /// (it needs the times and names that tidying takes out), and the words
  /// around them are read as logs. So "drank 2 glasses of water and remind
  /// me to call Asha at 6" is water and a plan, and "remind" never makes the
  /// water a wish. One thing done said twice ("went to the gym and worked
  /// out") is kept once.
  List<VoiceIntent> parse(String text) => _doneOnce(_read(text));

  /// [intents] with each thing done kept once, with the minutes said.
  static List<VoiceIntent> _doneOnce(List<VoiceIntent> intents) {
    final out = <VoiceIntent>[];
    for (final i in intents) {
      if (i is DoneIntent) {
        final k = out.indexWhere((o) => o is DoneIntent && _sameDone(o, i));
        if (k >= 0) {
          final o = out[k] as DoneIntent;
          out[k] = o.copyWith(minutes: o.minutes ?? i.minutes);
          continue;
        }
      }
      out.add(i);
    }
    return out;
  }

  /// Whether [a] and [b] are one thing done: the same item in the plan, or
  /// new ones of one kind ("Gym" and "Workout").
  static bool _sameDone(DoneIntent a, DoneIntent b) {
    if (a.planned != b.planned) return false;
    if (a.activity == b.activity) return true;
    if (a.planned) return false;
    final kind = _kindOf(a.activity.toLowerCase())?.$1;
    return kind != null && kind == _kindOf(b.activity.toLowerCase())?.$1;
  }

  /// A meal being had: "having lunch at 2".
  static final _havingRe = RegExp(r'\bhaving (?:my |the |a |an |our )?(?:breakfast|brunch|lunch|dinner|supper|snacks?)\b');

  /// [title] without "Having": "Having lunch with Meera" and "Am having
  /// lunch with Meera" are "Lunch with Meera".
  static String _withoutHaving(String title) {
    final t = title.replaceFirst(
        RegExp(r"^(?:(?:i|we) ?(?:am|are|'m|'re) |(?:am|are) )?having (?:my |the |a |an |our )?", caseSensitive: false),
        '');
    return t.isEmpty ? title : t[0].toUpperCase() + t.substring(1);
  }

  List<VoiceIntent> _read(String text) {
    final now = ctx.now;
    if (now == null) return _logs(text);
    final out = <VoiceIntent>[];
    var from = 0;
    for (final (start, end) in planParts(text)) {
      if (start < from) continue;
      final said = text.substring(start, end);
      final plan = readSpokenPlan(said, now: now);
      if (plan == null) continue;
      // Not asked for, and not said to be ahead ("read 20 pages today",
      // "lunch at 2" at 3), it may be something done: then its words are
      // read with the logs around them.
      // "Having dinner at 8" with no day said, said in the three hours after
      // 8, is the dinner being had. Said before 8 or long after, it is a
      // plan: "having breakfast with Asha at 8", said in the evening, is
      // tomorrow's.
      final having = _havingRe.hasMatch(said.toLowerCase());
      if (having && !plan.daySaid && plan.timeSaid) {
        var last = DateTime(now.year, now.month, now.day, plan.start.hour, plan.start.minute);
        if (last.isAfter(now)) last = DateTime(now.year, now.month, now.day - 1, plan.start.hour, plan.start.minute);
        if (now.difference(last).inMinutes <= 180) continue;
      }
      if (!plan.asked && !plan.ahead && (!plan.start.isAfter(now) || _logs(said).any((i) => i is! UnknownIntent))) {
        continue;
      }
      var intent = ScheduleIntent.of(plan, now);
      if (having) intent = intent.copyWith(title: _withoutHaving(intent.title));
      // "On Saturday and Sunday": the same plan on each day said, once.
      out
        ..addAll(_logs(_unjoined(text.substring(from, start))))
        ..add(intent)
        ..addAll([for (final d in plan.alsoOn) intent.copyWith(start: d)]);
      from = end;
    }
    if (from == 0) return _logs(text);
    return out..addAll(_logs(_unjoined(text.substring(from))));
  }

  /// Why something was eaten or done: "to hit my protein target".
  static final _forTargetRe =
      RegExp(r'\bto (?:hit|reach|meet|complete|cross|achieve|finish|make) (?:my |the )?(?:[a-z]+ ){0,2}(?:target|goal)s?\b');

  /// A target reached by what follows: "reached my step goal with a 5 km walk".
  static final _reachedTargetRe =
      RegExp(r'^(?:i )?(?:reached|hit|met|crossed|completed|achieved) (?:my |the )?(?:[a-z]+ ){0,2}(?:target|goal)s? (?:with|by)\b');

  /// A target's amount said after a log, which logs nothing: "my target
  /// was 4" in "drank 3 litres of water today my target was 4".
  static final _targetSaidAfterRe = RegExp(r'(?<=\S)\s+(?:my|the|our) (?:[a-z]+ ){0,2}(?:target|goal)s? '
      r'(?:is|was|are|were|of) \d+(?:\.\d+)?(?: [a-z]+){0,3}(?=\s*(?:,|$))');

  /// Where a target said after a log begins.
  static final _targetAfterRe = RegExp(r'(?<=\S)\s+(?=(?:my|the|our) (?:[a-z]+ ){0,2}(?:target|goal)s?\b)');

  /// Two times said after something done: "studied DSA from 9 to 11",
  /// "practised Go from 7 to 8:30 pm". Without "from", only at the end
  /// ("studied 7 to 9 tonight"), so "read 2 to 3 chapters" is a count, and
  /// never after what is counted ("solved questions 1 to 10", "questions
  /// from 1 to 10") unless am or pm or a part of the day is said with them
  /// ("studied 2 chapters 7 to 9 tonight").
  static final _spanTimesRe = RegExp(r'\b(from )?(\d{1,2})(?:[:.](\d{2}))?(?:\s?([ap])\.?\s?m\b\.?)? (?:to|till|until) '
      r'(\d{1,2})(?:[:.](\d{2}))?(?:\s?([ap])\.?\s?m\b\.?)?(?![\w:])', caseSensitive: false);
  static final _spanVerbRe = RegExp(r'\b(?:studied|study|studying|practised|practiced|practising|practicing|revised|'
      r'revising|learnt|learned|coded|solved|was|were|played|trained)\b', caseSensitive: false);
  static final _spanEndRe = RegExp(r'^\s*(?:$|[,.!?]|(?:and|then|tonight|today|this|in the|at night|yesterday|too|as well)\b)',
      caseSensitive: false);

  /// Words that count what comes after them: "questions 1 to 10".
  static final _spanCountRe = RegExp(r'\b(?:pages?|chapters?|episodes?|questions?|qs|problems?|sums?|exercises?|'
      r'topics?|songs?|videos?|rounds?|sets?|reps?|units?|modules?|levels?|slides?|verses?|poems?|tables?|sections?|'
      r'parts?|numbers?|lessons?|lectures?|lines?|shlokas?)\s*$', caseSensitive: false);

  /// A part of the day said right after two times: "7 to 9 tonight".
  static final _partAfterRe = RegExp(
      r'^\s*(?:tonight|at night|(?:in|during) the (?:morning|afternoon|evening|night)|this (?:morning|afternoon|evening)|'
      r'(?:today |yesterday )?(?:morning|afternoon|evening|night)'
      r'(?=\s*(?:$|[,.!?]|(?:and|then|mein|me|mai|ko|time|only|before|after|at|in)\b))|subah|sham|shaam|raat|'
      r'dopahar|sakali|sandhyakali|'
      r'ratri)\b',
      caseSensitive: false);

  /// Whether the hours [from] to [to] can both be in [part], a part of the
  /// day said after them: "7 to 9 tonight" and "11 to 1 in the afternoon"
  /// can be times, "topics 1 to 4 tonight" and "questions 1 to 10 in the
  /// afternoon" can't.
  static bool _inPart(int from, int to, String? part) {
    if (part == null) return false;
    final p = part.toLowerCase();
    if (p.contains('afternoon') || p.contains('dopahar')) {
      return const [11, 12, 1, 2, 3, 4, 5].contains(from) && const [12, 1, 2, 3, 4, 5, 6].contains(to);
    }
    if (p.contains('morning') || p.contains('subah') || p.contains('sakali')) {
      return (from >= 4 && from <= 11 && ((to >= 5 && to <= 12) || to == 1)) || (from == 12 && to >= 1 && to <= 5);
    }
    if (p.contains('evening') || p.contains('sham') || p.contains('shaam') || p.contains('sandhya')) {
      return from >= 4 && from <= 10 && to >= 5 && to <= 12;
    }
    return from >= 6 && from <= 12 && ((to >= 7 && to <= 12) || (to >= 1 && to <= 5));
  }

  /// [text] with two times after something done said as how long it took:
  /// "studied DSA from 9 to 11" is "studied DSA for 120 minutes".
  static String _spanSaid(String text) => text.replaceAllMapped(_spanTimesRe, (m) {
        final before = text.substring(0, m.start);
        if (!_spanVerbRe.hasMatch(before)) return m[0]!;
        if (m[1] == null && !_spanEndRe.hasMatch(text.substring(m.end))) return m[0]!;
        final h1 = int.parse(m[2]!), h2 = int.parse(m[5]!);
        // A count is never said with minutes ("questions from 9:30 to 11"),
        // but questions are numbered with a point: "questions 2.10 to 2.15".
        final numbered = h1 == h2 && m[3] != null && m[6] != null && !m[0]!.contains(':');
        if (((m[3] == null && m[6] == null) || numbered) &&
            m[4] == null &&
            m[7] == null &&
            _spanCountRe.hasMatch(before) &&
            !_inPart(h1, h2, _partAfterRe.firstMatch(text.substring(m.end))?[0])) {
          return m[0]!;
        }
        if (h1 > 23 || h2 > 23) return m[0]!;
        // Without am or pm, an hour past 12 with one before it is no time:
        // "11 to 20 at night" counts questions.
        if (m[4] == null && m[7] == null && (h1 > 12) != (h2 > 12)) return m[0]!;
        final ap1 = m[4]?.toLowerCase() ?? m[7]?.toLowerCase(), ap2 = m[7]?.toLowerCase() ?? m[4]?.toLowerCase();
        int at(int h, String? min, String? ap) =>
            (ap == null ? h : (h % 12) + (ap == 'p' ? 12 : 0)) * 60 + int.parse(min ?? '0');
        var span = at(h2, m[6], ap2) - at(h1, m[3], ap1);
        // With no am or pm said, the hours are within one half of the day.
        if (ap1 == null) span %= 720;
        if (span <= 0) span += 1440;
        // Am or pm said at one end only ("10 to 1 pm", "9 am to 12"): the
        // other end may be in the other half of the day.
        if (span > 720 && (m[4] == null) != (m[7] == null)) {
          String other(String ap) => ap == 'p' ? 'a' : 'p';
          final o1 = m[4] == null ? other(ap1!) : ap1, o2 = m[7] == null ? other(ap2!) : ap2;
          span = at(h2, m[6], o2) - at(h1, m[3], o1);
          if (span <= 0) span += 1440;
        }
        if (span <= 0 || span > 720) return m[0]!;
        return 'for $span minutes';
      });

  /// How long, said alone: "45 min", "for 1 hour".
  static final _bareTimeRe = RegExp(r'^(?:for |in )?(\d+(?:\.\d+)?) (min|hour)$');

  /// Words and marks that joined a log to a plan, at either end of it.
  static final _joins = RegExp(r'^(?:[\s,.;:!?]|\b(?:and|then|also|plus|but|so)\b)+|'
      r'(?:[\s,.;:!?]|\b(?:and|then|also|plus|but|so)\b)+$', caseSensitive: false);

  /// [s] without what joined it to a plan: "drank water and " is "drank water".
  static String _unjoined(String s) => s.replaceAll(_joins, '');

  /// What [text] says to log, in the order said.
  List<VoiceIntent> _logs(String text) {
    _raw = text;
    var s = normalizeSpeech(_spanSaid(text), isFood: _yourFoods.isEmpty ? null : _isYourFood);
    if (s.isEmpty) return const [];
    if (_question.hasMatch(s)) return [UnknownIntent(s)];
    // "Chest and triceps done" is one session; "to hit my protein target"
    // says why; a target's amount said after a log ("drank 3 litres my
    // target was 4") logs nothing, and other words of a target are a
    // clause of their own.
    s = _collapse(s
        .replaceAllMapped(_bodyPartsJoined, (m) => '${m[1]} ')
        .replaceAll(_forTargetRe, ' ')
        .replaceFirst(_reachedTargetRe, '')
        .replaceAll(_targetSaidAfterRe, '')
        .replaceAll(_targetAfterRe, ' , '));
    if (s.isEmpty) return const [];

    // Names from your day that contain "and" or a comma stay whole.
    final kept = <String>[];
    for (final n in _names) {
      if (!n.contains(' ') || !(_separators.hasMatch(n) || _actionStart.hasMatch(' $n'))) continue;
      final re = RegExp('\\b${RegExp.escape(n)}\\b');
      if (!re.hasMatch(s)) continue;
      s = s.replaceAll(re, ' §${kept.length}§ ');
      kept.add(n);
    }
    String restore(String c) => c.replaceAllMapped(RegExp(r'§(\d+)§'), (m) => kept[int.parse(m[1]!)]);

    final clauses = <String>[
      for (final part in s.split(_separators))
        for (final c in part.split(_actionStart))
          if (_collapse(restore(c)) case final t when t.isNotEmpty) t,
    ];

    final out = <VoiceIntent>[];
    final guessedMinutes = <StudyIntent>{};

    /// Adds [intent] (said in clause [c]), joining what belongs together:
    /// items of one meal, a topic and its time, words not understood.
    void add(VoiceIntent intent, String c) {
      final last = out.isEmpty ? null : out.last;
      if (intent is MealIntent && last is MealIntent && (intent.slot == null || last.slot == null || intent.slot == last.slot)) {
        out[out.length - 1] = MealIntent([...last.items, ...intent.items], slot: last.slot ?? intent.slot);
        return;
      }
      if (intent is StudyIntent && last is StudyIntent && guessedMinutes.contains(last)) {
        final topic = [?last.topic, ?intent.topic].join(' and ');
        final joined = StudyIntent(
          minutes: intent.minutes,
          track: last.track ?? intent.track,
          topic: topic.isEmpty ? null : topic,
          mode: last.mode,
        );
        out[out.length - 1] = joined;
        if (guessedMinutes.contains(intent)) guessedMinutes.add(joined);
        return;
      }
      // "Workout completed, 45 minutes": how long, said after something done.
      if (intent is UnknownIntent && last is DoneIntent && last.minutes == null) {
        if (_bareTimeRe.firstMatch(intent.text) case final m?) {
          final n = double.parse(m[1]!) * (m[2] == 'hour' ? 60 : 1);
          if (n > 0 && n <= 720) {
            out[out.length - 1] = last.copyWith(minutes: n.round());
            return;
          }
        }
      }
      if (intent is UnknownIntent && last is UnknownIntent) {
        out[out.length - 1] = UnknownIntent('${last.text}, ${intent.text}');
        return;
      }
      if (intent is StudyIntent && !_durationRe.hasMatch(c)) guessedMinutes.add(intent);
      out.add(intent);
    }

    _Prev? prev;
    // A mealtime said on its own ("for lunch i"), for the meal said next.
    ({String text, String slot})? slotAhead;
    // A mealtime held for a meal that never came is read as it was said,
    // after [before]: "breakfast" in "breakfast and lunch done" is done too.
    void readHeld(_Prev? before) {
      final held = slotAhead;
      if (held == null) return;
      slotAhead = null;
      final amends = _amends;
      final (intent, _) = _clause(held.text, before);
      _amends = amends;
      add(intent ?? UnknownIntent(held.text), held.text);
    }

    for (final raw in clauses) {
      var c = _collapse(raw.replaceFirst(RegExp(r'^(?:(?:and|then|also|plus|so|well|just|like)\s+)+'), ''));
      if (c.isEmpty || c.split(' ').every(_quiet.contains) || _saidAll.hasMatch(c)) continue;
      if (_slotAlone(c) case final slot?) {
        // After "had breakfast", "and lunch" alone is done too.
        if (prev?.kind == _Kind.done && _bareSlotRe.hasMatch(c)) {
          final (intent, next) = _clause(c, prev);
          if (intent is DoneIntent) {
            readHeld(prev);
            prev = next;
            add(intent, c);
            continue;
          }
        }
        readHeld(prev);
        slotAhead = (text: c, slot: slot);
        continue;
      }
      _amends = false;
      var (intent, next) = _clause(c, prev);
      // Words the phone may have misheard get a second reading.
      if (_weak(intent, c) && !_blocked(c, prev)) {
        if (_secondChance(c, intent, prev) case (final better, final after, final fixed)) {
          (intent, next, c) = (better, after, fixed);
        }
      }
      prev = next;
      if (intent == null) continue;
      if (slotAhead case final held?) {
        // The meal said next gets the mealtime. Before words not understood
        // it stays with them, to fix together; before something done it is
        // read as done too; before a drink or a workout it adds nothing.
        if (intent case final MealIntent m when m.slot == null) {
          intent = m.withSlot(held.slot);
        } else if (intent is UnknownIntent) {
          add(UnknownIntent(held.text), held.text);
        } else if (intent is DoneIntent) {
          readHeld(const _Prev(_Kind.done));
        }
        slotAhead = null;
      }
      if (_amends && out.isNotEmpty && out.last is WorkoutIntent) {
        out[out.length - 1] = intent;
        continue;
      }
      add(intent, c);
    }
    readHeld(prev);
    return out;
  }

  /// A mealtime said on its own, before the meal: "for lunch" in "for lunch
  /// I had rice and dal", "at dinner I had 2 rotis", "for lunch I've had…",
  /// "after my workout I had…".
  static final _slotAloneRe = RegExp(r'^(?:(?:for|at|in|during|with)\s+)?(?:(?:my|the|a)\s+)?(breakfast|brekkie|lunch|'
      r'dinner|supper|evening snacks?|snacks?|post workout|pre workout|after (?:my |the )?(?:workout|gym|training)|'
      r'before (?:my |the )?(?:workout|gym))(?:\s+(?:i|we|me)(?:\s+(?:have|just|already|also|then))*)?$');

  /// A mealtime said bare, with nothing before or after it: "lunch" in
  /// "had breakfast and lunch".
  static final _bareSlotRe = RegExp(r'^(?:(?:my|the)\s+)?(?:breakfast|brekkie|lunch|dinner|supper|evening snacks?|'
      r'snacks?)$');

  /// The slot [c] names when it says nothing but a mealtime, else null.
  static String? _slotAlone(String c) {
    final m = _slotAloneRe.firstMatch(c);
    return m == null ? null : _slotName(m[1]!);
  }

  /// A plan or a wish ("need to drink more water"), or the words after one
  /// or after an errand ("pick up milk and eggs"): never logged, nor read
  /// again.
  bool _blocked(String c, _Prev? prev) =>
      _notALog.hasMatch(_masked(c)) ||
      _habitSaid.hasMatch(_masked(c).trim()) ||
      (prev?.kind == _Kind.ignored && !_ownVerb.hasMatch(c)) ||
      (prev?.kind == _Kind.errand && !_ownVerb.hasMatch(c) && !_notFetched.hasMatch(c));

  /// One clause: what it says, and what the next clause may carry on from.
  (VoiceIntent?, _Prev?) _clause(String c, _Prev? prev) {
    const ignored = _Prev(_Kind.ignored);
    if (_blocked(c, prev)) return (UnknownIntent(c), ignored);

    // "Done with gym", "meditation done", "went for my walk".
    final target = _doneTarget(c);
    if (target != null) {
      final title = _matchActivity(target) ?? _matchKind(target, c);
      if (title != null) return (DoneIntent(title), const _Prev(_Kind.done));
      final added = _unplanned(target, c);
      if (added != null) return (added, const _Prev(_Kind.done));
      if (RegExp(r'\d').hasMatch(target)) c = target;
    }

    // An errand ("pick up milk", "paid the milk bill") is never something
    // eaten or drunk, nor are the words after it; done, it may still tick
    // off one of today's activities ("returned the books").
    if (_errandSaid.hasMatch(_masked(c).trim())) {
      final title = _pastStart.hasMatch(c) ? _matchActivity(c, whole: true) : null;
      if (title != null) return (DoneIntent(title), const _Prev(_Kind.done));
      return (UnknownIntent(c), const _Prev(_Kind.errand));
    }

    // "Did 3 sets of squats, 80 kg": a weight said right after an exercise
    // is what was lifted, not a weigh-in.
    final lifted = prev?.kind == _Kind.workout ? _liftedKg.firstMatch(c) : null;
    if (lifted != null && prev!.workout!.kind != ExerciseKind.timed) {
      final w = prev.workout!;
      final kg = WorkoutIntent(
        exercise: w.exercise,
        kind: ExerciseKind.weighted,
        sets: w.sets,
        reps: w.reps,
        kg: double.parse(lifted[1]!),
      );
      _amends = true;
      return (kg, _Prev(_Kind.workout, workout: kg));
    }

    final weight = _weight(c);
    if (weight != null) return (WeightIntent(weight), const _Prev(_Kind.weight));

    final water = _water(c);
    if (water != null) return (WaterIntent(water), const _Prev(_Kind.water));
    // Water, but more than one drink: not understood, and never a meal.
    if (_waterWord.hasMatch(c.replaceAll(_waterThingRe, ' ')) && !_foodsIn(c) && !_knownIn(c)) {
      return (UnknownIntent(c), null);
    }

    final study = _study(c);
    if (study != null) return (study, _Prev(_Kind.study, study: study));

    final workout = _workout(c);
    if (workout != null) return (workout, _Prev(_Kind.workout, workout: workout));

    final eat = _eatVerb.hasMatch(c);
    // "Ate an apple and meditated for 15 minutes", "ate 2 eggs and called
    // Asha": something done after a meal is not more of it.
    final carries = prev?.kind == _Kind.meal && prev!.eat && !_pastStart.hasMatch(c);
    final meal = _meal(c, eat: eat || carries);
    if (meal != null) return (meal, _Prev(_Kind.meal, eat: eat || (prev?.eat ?? false)));

    // Nothing of its own: carry on from the clause before.
    switch (prev?.kind) {
      case _Kind.water:
        final ml = _waterMl(c);
        if (ml != null) return (WaterIntent(ml), prev);
      case _Kind.workout:
        final w = _workoutNumbers(c, prev!.workout!);
        if (w != null) return (w, _Prev(_Kind.workout, workout: w));
      case _Kind.study:
        if (_durationRe.hasMatch(c)) {
          final s = _studyOf(c, prev!.study!.mode);
          return (s, _Prev(_Kind.study, study: s));
        }
      case _Kind.done:
        final title = _matchActivity(c) ?? _matchKind(c);
        if (title != null) return (DoneIntent(title), prev);
        final added = _unplanned(c, c);
        if (added != null) return (added, prev);
      default:
        break;
    }

    // "Meditated for 10 minutes", "walked the dog": something done that
    // names one of today's activities, or is like one ("did my yoga" for
    // "Mobility & stretch"), or is new today ("meditated" with no such plan).
    if (_pastStart.hasMatch(c)) {
      final title = _matchActivity(c, whole: true) ?? _matchKind(c);
      if (title != null) return (DoneIntent(title), const _Prev(_Kind.done));
      final added = _unplanned(c, c);
      if (added != null) return (added, const _Prev(_Kind.done));
    }
    return (UnknownIntent(c), null);
  }

  /// [c] without the names from your day, so an activity called "Plan
  /// tomorrow" isn't taken for a plan.
  String _masked(String c) {
    var s = ' $c ';
    for (final n in _names) {
      if (s.contains(' $n ')) s = s.replaceAll(' $n ', ' ');
    }
    return s;
  }

  // ---- Second readings ----

  /// Every word a misheard one may become: the app's own, then the words of
  /// your day and your lists (and the water sizes' names).
  late final List<String> _vocabulary = <String>{
    ..._builtInVocabulary,
    for (final n in [..._names, for (final (key, _, _) in _sizes) key])
      for (final w in n.split(' '))
        if (w.length >= 4 && !_digits.hasMatch(w)) w,
  }.toList();

  late final Set<String> _vocabularySet = _vocabulary.toSet();

  /// The words of the names from your day, short ones too ("dsa", "gym").
  late final Set<String> _nameWords = {
    for (final n in _names)
      for (final w in n.split(' ')) w,
  };

  /// Whether [i] from clause [c] may come from words the phone misheard:
  /// nothing understood, a meal of nothing the food list knows ("2 glasses
  /// of waiter"), or water with no amount found ("a bottel of water").
  bool _weak(VoiceIntent? i, String c) => switch (i) {
        UnknownIntent() || null => true,
        MealIntent(:final items) => !items.any((x) => x.estimated),
        WaterIntent() => _waterMl(c) == null,
        _ => false,
      };

  /// [c] read again with misheard words put right, when that makes sense of
  /// it where [first] did not: what it says then, what the next clause may
  /// carry on from, and the clause as read. Null keeps [first].
  (VoiceIntent, _Prev?, String)? _secondChance(String c, VoiceIntent? first, _Prev? prev) {
    // Water said without an amount only has its amount put right.
    final amountOnly = first is WaterIntent;
    final fixed =
        _misheardFixed(c, amountOnly: amountOnly, meal: first is MealIntent, afterMeal: prev?.kind == _Kind.meal);
    if (fixed == null || fixed.text == c) return null;
    _amends = false;
    final (intent, next) = _clause(fixed.text, prev);
    // What it becomes must come from a word put right: "drank" or "water"
    // for water, a food for a meal, an exercise for a workout.
    final to = fixed.swapped;
    final ok = switch (intent) {
      WaterIntent() =>
        to.any((w) => _drinkWords.contains(w) || _containerWords.contains(w) || _waterWords.contains(w)) &&
            (!amountOnly || _waterMl(fixed.text) != null),
      _ when amountOnly => false,
      // A meal of words the food list doesn't know becomes water, or a meal
      // it knows when a food's own name was said a little wrong ("chiken")
      // and every other word of it is a food too: "fafda jalebi" stays as
      // said. Anything else becomes a meal only when eating was said.
      MealIntent(:final items) => items.any((i) => i.estimated) &&
          (first is MealIntent ? fixed.foodsOnly && _allFood(fixed.text) : fixed.eating),
      // A workout needs a verb of one or sets, reps or km said as heard: "was
      // working for 2 hours" is not a walk.
      WorkoutIntent() =>
        first is! MealIntent && to.any(_exerciseWord) && (_workoutVerb.hasMatch(c) || _counted(c)),
      DoneIntent() => first is! MealIntent && to.any((w) => _doneWords.contains(w) || _kindWord(w)),
      // A weigh-in or study hangs on numbers and words said plainly.
      _ => false,
    };
    return ok ? (intent!, next, fixed.text) : null;
  }

  /// Whether [c] says sets, reps, rounds, a weight or km.
  static bool _counted(String c) => _strongMetric.hasMatch(c) || _kmRe.hasMatch(c);

  /// Whether [c] says nothing but foods, how much, eating and a mealtime.
  bool _allFood(String c) {
    var t = ' $c ';
    if (_slotRe.firstMatch(t) case final m?) t = t.replaceRange(m.start, m.end, ' ');
    return _onlyFood(t);
  }

  /// [c] with each word the app doesn't know swapped for the nearest one it
  /// does, as said ("prank 2 glasses of walter" → "drank 2 glasses of
  /// water"); null when nothing is swapped, or too much would be. With
  /// [amountOnly], only what water comes in is put right; [meal] tells that
  /// [c] was read as a meal, and [afterMeal] that the clause before it was.
  /// [swapped] lists the words put in; [foodsOnly] tells whether every swap
  /// was a food's name said a little wrong, and [eating] whether a word left
  /// as heard says eating or drinking ("had", "lunch").
  ({String text, List<String> swapped, bool foodsOnly, bool eating})? _misheardFixed(String c,
      {bool amountOnly = false, bool meal = false, bool afterMeal = false}) {
    final words = c.split(' ');
    if (words.length > 12) return null;
    final fixes = <int, String>{};
    for (final (i, w) in words.indexed) {
      if (w.length < 4 || _digits.hasMatch(w) || _knownWord(w)) continue;
      final to = _nearest(w);
      if (to == null || (amountOnly && !_containerWords.contains(to))) continue;
      fixes[i] = to;
    }
    // What a swap needs around it is checked on the words as swapped, and
    // dropping one swap can take away what another needed.
    final counted = _counted(c);
    for (var round = 0; round < 3 && fixes.isNotEmpty; round++) {
      final now = [for (final (i, w) in words.indexed) fixes[i] ?? w];
      final misfits = [
        for (final MapEntry(key: i, value: to) in fixes.entries)
          if (!_fits(words[i], to, i, now, counted: counted, afterMeal: afterMeal)) i,
      ];
      if (misfits.isEmpty) break;
      misfits.forEach(fixes.remove);
    }
    if (fixes.isEmpty || fixes.length > 3) return null;
    final foodsOnly = fixes.entries.every((e) => words[e.key].length >= 5 && _isFoodWord(e.value));
    final eating = words.indexed.any((e) => !fixes.containsKey(e.$1) && _eatingWords.contains(e.$2));
    // Something said must stand as heard: a number, or a word the app knows,
    // or for a meal, the eating ("ate a sandwhich").
    final anchored = words.indexed.any((e) => !fixes.containsKey(e.$1) && _content(e.$2));
    if (!anchored && !(meal && foodsOnly && eating)) return null;
    final text = [for (final (i, w) in words.indexed) fixes[i] ?? w].join(' ');
    return (
      text: normalizeSpeech(text, isFood: _yourFoods.isEmpty ? null : _isYourFood),
      swapped: fixes.values.toList(),
      foodsOnly: foodsOnly,
      eating: eating,
    );
  }

  /// The word [w] was most likely meant to be, or null: one edit away for a
  /// word of up to six letters, two for a longer one, a sound-alike first
  /// sound free. The nearest wins; then one with the same first letter;
  /// then the closest in length; then the app's own words before others.
  String? _nearest(String w) {
    final limit = w.length >= 7 ? 2 : 1;
    String? best;
    var bestRank = 1 << 40;
    for (final (k, t) in _vocabulary.indexed) {
      if ((t.length - w.length).abs() > limit) continue;
      final d = _misheardDistance(w, t, limit);
      if (d > limit) continue;
      final rank = ((d * 2 + (t[0] == w[0] ? 0 : 1)) * 4 + (t.length - w.length).abs()) * 1000000 + k;
      if (rank < bestRank) {
        best = t;
        bestRank = rank;
      }
    }
    return best;
  }

  /// Whether [heard] may become [to] at [i] in [words], as swapped. Water
  /// only after a drink or "a glass of"; a glass only near water or a drink,
  /// so "had 2 classes" stays classes. A food only where a food goes, and
  /// only for a long word a letter off ("chiken", "sandwhich"), so "a nice
  /// lunch" never becomes rice. An exercise or a kind of activity only with
  /// the same first letter ("squads", "medicated"), or with sets, reps or
  /// km said ("valked 5 km"), so "talked" never becomes walked. [counted]
  /// tells that sets, reps or km were said; [afterMeal] that the clause
  /// before was a meal.
  bool _fits(String heard, String to, int i, List<String> words, {bool counted = false, bool afterMeal = false}) {
    if (_waterWords.contains(to)) {
      return words.any(_drinkWords.contains) ||
          (i >= 2 && words[i - 1] == 'of' && _containerWords.contains(words[i - 2]));
    }
    if (_containerWords.contains(to)) {
      return words.any((w) => _drinkWords.contains(w) || _waterWords.contains(w));
    }
    if (_drinkWords.contains(to)) return true;
    if (_isFoodWord(to)) return _letterOff(heard, to) && _foodGoes(i, words, afterMeal: afterMeal);
    if (_exerciseWord(to) || _kindWord(to)) return heard[0] == to[0] || counted;
    return true;
  }

  /// Words a food comes right after: "ate", "had", "of".
  static const _foodLeads = {
    'ate', 'eat', 'eaten', 'eating', 'eats', 'had', 'have', 'having', 'has', 'drank', 'drink', 'drinking', 'drunk',
    'sipped', 'gulped', 'snacked', 'munched', 'consumed', 'of',
  };

  /// Words that may stand between those and the food: "ate a big …".
  static const _foodFills = {'a', 'an', 'some', 'more', 'another', 'my', 'the', 'extra', 'little', 'small', 'big'};

  /// Whether a food goes at [i] in [words]: after a verb of eating, a
  /// number or "of" ("ate chiken", "2 chapatis", "a plate of rice"), with up
  /// to two words such as "a" or "some" between ("ate a sandwhich"), or
  /// after another food ("rice with chiken"). First in a clause only when
  /// the clause before was a meal ([afterMeal]).
  bool _foodGoes(int i, List<String> words, {bool afterMeal = false}) {
    var j = i - 1;
    while (j >= 0 && j >= i - 2 && _foodFills.contains(words[j])) {
      j--;
    }
    if (j < 0) return afterMeal;
    final lead = words[j];
    if (_foodLeads.contains(lead) || _digits.hasMatch(lead)) return true;
    if (j < i - 1) return false;
    if (const {'and', 'with', 'plus', 'or'}.contains(lead)) return j > 0 && _isFoodWord(words[j - 1]);
    return _isFoodWord(lead);
  }

  /// A word the app knows, which is never swapped for another.
  bool _knownWord(String w) =>
      _keepAsSaid.contains(w) ||
      _quiet.contains(w) ||
      _nameStop.contains(w) ||
      _vocabularySet.contains(w) ||
      _nameWords.contains(w) ||
      _anyFood.hasMatch(w) ||
      _isYourFood(w) ||
      _exerciseWord(w);

  /// Whether [w] is a food, built in or yours.
  bool _isFoodWord(String w) => _foodWords.contains(w) || _anyFood.hasMatch(w) || _isYourFood(w);

  /// A word that says something on its own: a number or an amount, a food,
  /// an exercise, water, one of your names. "Had" or "did" alone does not.
  bool _content(String w) =>
      _digits.hasMatch(w) ||
      const {'ml', 'kg', 'km', 'min', 'sec', 'hour', 'litre', 'g'}.contains(w) ||
      (!_anyVerbs.contains(w) && (_vocabularySet.contains(w) || _nameWords.contains(w))) ||
      _isFoodWord(w) ||
      _exerciseWord(w) ||
      _kindWord(w);

  // ---- Done ----

  static final _donePatterns = [
    RegExp(r'^(?:i )?(?:(?:am|have|just|already|all) )*(?:done|finished|completed|complete|through) (?:with )?(.+)$'),
    RegExp(r'^(?:mark|tick|check|cross)(?: off)? (.+?)(?: as)?(?: (?:done|complete|completed|finished))?(?: off)?$'),
    // "Gym ho gaya" (Hindi) and "gym zala" (Marathi) say it is done too, and
    // so does "gym done for today", "meditation completed 20 minutes",
    // "workout finished in 45 minutes" or "lunch done at 2".
    RegExp(r'^(.+?) (?:(?:is|was|has been|got|all) )?(?:done|finished|completed|complete|over|ho gaya|ho gayi|'
        r'ho gaye|ho gya|ho gyi|zala|jhala)(?: for(?: the day)?| (?:for |in )?\d+(?:\.\d+)? (?:min|hour|sec)|'
        r' (?:at|around|by) \d+(?:\.\d+)?)?$'),
    RegExp(r'^(?:i )?(?:did|have done) (?:my|the) (.+)$'),
    RegExp(r'^(?:i )?went (?:to|for) (?:my |the |a )?(.+)$'),
    RegExp(r'^(?:i )?(?:(?:have|just|already) )*(?:took|taken) (.+)$'),
    RegExp(r'^(?:i )?(?:(?:have|just|already) )*had (?:my|the) (.+)$'),
  ];

  /// A meal eaten, with how it was or when, where and with whom: "had
  /// lunch", "had a late lunch", "had lunch at 2", "ate dinner with Asha",
  /// "had lunch in office". Food named after it ("had lunch with dal") makes
  /// it a meal to log instead.
  static final _mealDoneRe = RegExp(r'^(?:i |we )?(?:(?:have|just|already|also) )*(?:had|ate|eaten|having) '
      r'(?:(?:my|the|a|an|our|heavy|late|early|light|quick|big|small|proper|full|simple|healthy) )*'
      r'(breakfast|lunch|dinner|supper|snacks?)((?: \S+){0,6})$');

  /// What may come after a meal eaten (see [_mealDoneRe]): when, where,
  /// with whom, or how.
  static final _mealTailRe = RegExp(r'^(?:at|around|by|before|after|in|with|late|early|outside|out|together|alone|now|'
      r'already|on time|properly|today)\b');

  /// A clock time after a meal: "at 2", "by 1:30".
  static final _mealTimeRe = RegExp(r'\b(?:at|around|by|after)\s+(\d{1,2})(?:[:.](\d{2}))?\b');

  /// The same in the words as said, where "at 8:30 pm" is still whole: the
  /// meal, the hour, the minutes and am or pm.
  static final _saidMealTimeRe = RegExp(
      r'\b(breakfast|brunch|lunch|dinner|supper|snacks?)\b[^,.;!?]*?\b(?:at|around|by|after)\s+(\d{1,2})'
      r'(?:[:.](\d{2}))?(?:\s*([ap])\.?\s?m\b)?',
      caseSensitive: false);

  /// The words being read for logs, as said.
  String _raw = '';

  /// Whether [meal], at the clock time said with it, is not being had now:
  /// still to come ("having lunch at 2", said at 10) or long gone ("having
  /// breakfast at 8", said at 10 PM). Breakfast is in the morning, lunch at
  /// 12 to 5 in the afternoon, dinner in the evening, unless am or pm is
  /// said.
  bool _mealNotNow(String meal, String tail) {
    int? h, min;
    String? ap;
    if (_mealTimeRe.firstMatch(tail) case final t?) {
      h = int.parse(t[1]!);
      min = int.parse(t[2] ?? '0');
    } else {
      for (final t in _saidMealTimeRe.allMatches(_raw)) {
        if (t[1]!.toLowerCase().substring(0, 4) != meal.substring(0, 4)) continue;
        h = int.parse(t[2]!);
        min = int.parse(t[3] ?? '0');
        ap = t[4]?.toLowerCase();
        break;
      }
    }
    if (h == null || min == null) return false;
    final now = ctx.now;
    if (now == null) return true;
    final h12 = h % 12;
    final pm = ap != null
        ? ap == 'p'
        : switch (meal) {
            'breakfast' => false,
            'lunch' => h12 <= 5,
            'dinner' || 'supper' => true,
            _ => h12 <= 8,
          };
    final hour = ap == null && h12 == 0 && !pm ? 12 : h12 + (pm ? 12 : 0);
    final ago = now.hour * 60 + now.minute - (hour * 60 + min);
    return ago < 0 || ago > 180;
  }

  String? _doneTarget(String c) {
    if (_mealDoneRe.firstMatch(c) case final m?) {
      final tail = m[2]!.trim();
      // "Having lunch at 2", said before 2 or long after, is not being had:
      // not done.
      final ahead = c.contains('having') && _mealNotNow(m[1]!, tail);
      if (!ahead &&
          (tail.isEmpty ||
              (_mealTailRe.hasMatch(tail) && !_foodsIn(tail) && !_knownIn(tail) && !_ownVerb.hasMatch(tail)))) {
        return m[1]!;
      }
    }
    for (final re in _donePatterns) {
      final m = re.firstMatch(c);
      if (m == null) continue;
      final t = _collapse(m[1]!.replaceFirst(RegExp(r'^(?:(?:my|the|a|an|todays?)\s+)+'), ''));
      if (t.isNotEmpty) return t;
    }
    return null;
  }

  /// The activity today that [spoken] names, or null. One side's words must
  /// all be in the other: "walk" finds "Morning walk", "gym session" finds
  /// "Gym". With [whole], every word said must be in the title, for a
  /// sentence that has no "done" in it ("walked the dog").
  String? _matchActivity(String spoken, {bool whole = false}) {
    final want = _keys(spoken);
    if (want.isEmpty) return null;
    String? best;
    var bestScore = 0.0;
    for (final (title, key) in _acts) {
      if (key == spoken) return title;
      final have = _keys(key);
      if (have.isEmpty) continue;
      final common = want.intersection(have).length;
      if (common == 0 || (common < want.length && (whole || common < have.length))) continue;
      final score = common / want.length + common / have.length;
      if (score > bestScore) {
        best = title;
        bestScore = score;
      }
    }
    return best;
  }

  /// The kind of activity [spoken] is about, with the words that said it,
  /// when it says nothing else that matters: "my gym session", "meditated
  /// for 10 minutes", but not "walked the dog". [c] is the whole clause, for
  /// the doing a thing needs ("finished" for "the book").
  static (_DoneKind, String)? _kindOf(String spoken, [String? c]) {
    for (final kind in _doneKinds) {
      final m = kind.words.firstMatch(spoken);
      if (m == null) continue;
      if ((kind.things?.hasMatch(m[0]!) ?? false) && !kind.doing!.hasMatch(c ?? spoken)) continue;
      final rest =
          _collapse(spoken.replaceAll(kind.words, ' ').replaceAll(_durationRe, ' ').replaceAll(_kindNoise, ' '));
      if (rest.isEmpty) return (kind, m[0]!);
    }
    return null;
  }

  /// One of today's activities that is what [spoken] says by its kind, for
  /// "workout done" with "Strength training" planned: by its icon, else by
  /// words in its title. A category alone is not enough ("Read 20 pages" is
  /// focus too); it only settles a tie. The first in the plan wins the rest.
  /// [c] is the whole clause.
  String? _matchKind(String spoken, [String? c]) {
    final (kind, _) = _kindOf(spoken, c) ?? (null, '');
    if (kind == null) return null;
    String? best;
    var bestScore = 1;
    for (final (item, key) in _plan) {
      var score = kind.icons.contains(item.iconKey) ? 4 : kind.titleWords.hasMatch(key) ? 2 : 0;
      if (score == 0) continue;
      if (kind.category != null && item.category == kind.category) score++;
      if (score > bestScore) {
        best = item.title;
        bestScore = score;
      }
    }
    return best;
  }

  /// Something done that today's plan has nothing like, as a new item for
  /// today: "gym done" is "Gym", "meditated for 15 minutes" is 15 minutes of
  /// "Meditation". Clause [c] holds the minutes. A walk, a run, yoga or a
  /// workout said with numbers is a workout instead ("walked 5 km"), and so
  /// is one the training log knows ("went for a run" is 20 minutes of
  /// running). "Complete my workout" asks; it doesn't say it was done.
  DoneIntent? _unplanned(String spoken, String c) {
    final (kind, word) = _kindOf(spoken, c) ?? (null, '');
    final title = kind?.title;
    if (kind == null || title == null || _asksDone.hasMatch(c)) return null;
    // A time it was done at ("gym completed at 7") is not a number of it.
    final counted = RegExp(r'\d').hasMatch(c.replaceAll(RegExp(r'\b(?:at|around|by) \d+(?:\.\d+)?\b'), ' '));
    if (kind.workout && (counted || _workout(c) != null)) return null;
    // A study session is study time on a track.
    if (word == 'study session') return null;
    final seconds = _seconds(c);
    return DoneIntent(
      word == 'gym' ? 'Gym' : word == 'yoga' ? 'Yoga' : title,
      planned: false,
      minutes: seconds == null ? null : (seconds / 60).round().clamp(1, 600),
    );
  }

  // ---- Weight ----

  double? _weight(String c) {
    // "I am 72 kg", "72.4 kg": a body weight said on its own.
    final alone = RegExp(r'^(?:i am |me |now )?(\d+(?:\.\d+)?) kg(?: now)?$').firstMatch(c);
    if (alone != null) {
      final kg = double.parse(alone[1]!);
      return kg >= 20 && kg <= 300 ? kg : null;
    }
    if (!_weighWord.hasMatch(c) || _weightNot.hasMatch(c)) return null;
    if (_exercise(c) != null) return null;
    for (final m in RegExp(r'\b(\d+(?:\.\d+)?)\b(?! ?(?:min|hour|sec|km|ml|litre|g)\b)').allMatches(c)) {
      final kg = double.parse(m[1]!);
      if (kg >= 20 && kg <= 300) return kg;
    }
    return null;
  }

  // ---- Water ----

  int? _water(String c) {
    if (_foodsIn(c) || _knownIn(c) || _wateringRe.hasMatch(c)) return null;
    // "Drank 2 glasses of water at the water park": the park is not drunk.
    c = c.replaceAll(_waterThingRe, ' ');
    if (_waterWord.hasMatch(c)) {
      final ml = _waterMl(c);
      if (ml == null) return ctx.usualWaterMl;
      return ml <= 5000 ? ml : null;
    }
    // "Drank 2 glasses", "drank a litre": a drink with nothing else named.
    if (_drinkVerb.hasMatch(c) && _waterAmount.hasMatch(c)) {
      final rest = _collapse(c.replaceAll(_waterNoise, ' '));
      if (rest.isEmpty) {
        final ml = _waterMl(c);
        if (ml != null && ml <= 5000) return ml;
      }
    }
    // "Drank my steel bottle": one of your water sizes, with nothing else named.
    if (_drinkVerb.hasMatch(c)) {
      if (_yourSize(c) case final size?) {
        final rest = _collapse('${c.substring(0, size.start)} ${c.substring(size.end)}'.replaceAll(_waterNoise, ' '));
        if (rest.isEmpty && size.ml <= 5000) return size.ml;
      }
    }
    return null;
  }

  /// A water size said in [c], with the amount it comes to: "2 steel
  /// bottles" is twice the bottle. Null when none is said.
  ({int ml, int start, int end})? _yourSize(String c) {
    for (final (_, ml, re) in _sizes) {
      final m = re.firstMatch(c);
      if (m == null) continue;
      final n = m[1] == null ? 1.0 : double.parse(m[1]!);
      final total = (n * ml).round();
      return total > 0 ? (ml: total, start: m.start, end: m.end) : null;
    }
    return null;
  }

  /// The amount of water in [c]: "1.5 litre" or "500 ml", whatever it came
  /// in, that much in each of a count said before it ("2 glasses of 250
  /// ml" is 500 ml); else a water size ("a mug", "my flask", "2 glasses");
  /// else "a tall glass", "300".
  int? _waterMl(String c) {
    final amounts = _waterAmount.allMatches(c).toList();
    final measured = amounts.where((a) => a[3] == 'ml' || a[3] == 'litre').firstOrNull;
    if (measured == null) {
      if (_yourSize(c) case final size?) return size.ml;
    }
    final m = measured ?? amounts.firstOrNull;
    if (m != null) {
      final count = measured == null ? null : _waterCount.firstMatch(c.substring(0, measured.start));
      final n = double.parse(m[1]!) * double.parse(count?[1] ?? '1');
      final size = m[2];
      final small = size == 'small', big = size == 'big' || size == 'large' || size == 'tall';
      final unit = m[3]!;
      final each = unit == 'ml'
          ? 1
          : unit == 'litre'
              ? 1000
              : unit.startsWith('glass')
                  ? (small ? smallGlassMl : big ? 350 : glassMl)
                  : unit.startsWith('bottle')
                      ? (small ? smallBottleMl : bottleMl)
                      : unit.startsWith('cup')
                          ? cupMl
                          : unit.startsWith('mug')
                              ? mugMl
                              : unit.startsWith('sip')
                                  ? sipMl
                                  : glassMl;
      final ml = (n * each).round();
      return ml > 0 ? ml : null;
    }
    // A number after "at" or "by" is a time ("drank water at 7"), not an amount.
    final bare = RegExp(r'(?<!\b(?:at|by|from|till|until|since|before|after) )\b(\d+(?:\.\d+)?)\b'
            r'(?! ?(?:kg|km|min|hour|sec|g)\b)')
        .firstMatch(c);
    if (bare == null) return null;
    final n = double.parse(bare[1]!);
    if (n <= 0) return null;
    return n < 10 ? (n * glassMl).round() : n.round();
  }

  // ---- Study ----

  StudyIntent? _study(String c) {
    final verb = _studyVerb.firstMatch(c);
    final track = _matchTrack(c);
    if (verb != null) {
      // "Practised yoga" and "practised cricket" are workouts, unless a
      // track is named too; "studied the history of cricket" is study.
      final practice = verb[1]!.startsWith('practi');
      if (track == null && (_exercise(c) != null || (practice && _extraIn(c)))) return null;
      return _studyOf(c, _modeOf(verb[1]!));
    }
    if (track != null && _durationRe.hasMatch(c)) return _studyOf(c, FocusMode.learn);
    // "Read about channels for 20 minutes": reading counts when it has a subject.
    if (_readVerb.hasMatch(c) && _durationRe.hasMatch(c) && _studyLeftover(c).isNotEmpty) {
      return _studyOf(c, FocusMode.learn);
    }
    return null;
  }

  FocusMode _modeOf(String verb) => verb.startsWith('revis')
      ? FocusMode.revise
      : verb.startsWith('practi') || verb.startsWith('cod') || verb == 'solved'
          ? FocusMode.practise
          : FocusMode.learn;

  String _studyLeftover(String c) =>
      _collapse(c.replaceAll(_studyVerb, ' ').replaceAll(_durationRe, ' ').replaceAll(_studyNoise, ' '));

  StudyIntent _studyOf(String c, FocusMode mode) {
    final seconds = _seconds(c);
    final minutes = seconds == null ? defaultStudyMin : (seconds / 60).round().clamp(1, 24 * 60);
    final rest = _studyLeftover(c);
    final found = _matchTrack(rest);
    String? topic = rest;
    if (found != null) {
      final (_, used) = found;
      topic = _collapse(rest.replaceAll(RegExp('\\b(?:${used.map(RegExp.escape).join('|')})\\b'), ' '));
    }
    return StudyIntent(
      minutes: minutes,
      track: found?.$1,
      topic: topic.isEmpty ? null : topic,
      mode: mode,
    );
  }

  /// The track [text] names, in full, by its first word, or by its
  /// initials ("dsa"), with the words that named it.
  (String, List<String>)? _matchTrack(String text) {
    final words = text.split(' ').toSet();
    for (final (name, key) in _tracks) {
      if (RegExp('\\b${RegExp.escape(key)}\\b').hasMatch(text)) return (name, [key]);
    }
    // Go is often called golang ("studied golang"): a track that starts
    // with Go is named by it, and without one it stays the topic.
    final golang = words.contains('golang') && !words.contains('go');
    if (golang) words.add('go');
    List<String> said(List<String> ws) => [for (final w in ws) golang && w == 'go' ? 'golang' : w];
    for (final (name, key) in _tracks) {
      final parts = [for (final w in key.split(' ')) if (!const {'and', 'of', 'the', 'for', 'in', 'to', 'a'}.contains(w)) w];
      if (parts.isEmpty) continue;
      final initials = parts.map((w) => w[0]).join();
      if (parts.length > 1 && words.contains(initials)) return (name, [initials]);
      final significant = [for (final w in parts) if (w.length > 1) w];
      if (significant.isNotEmpty && significant.every(words.contains)) return (name, said(significant));
      if (words.contains(parts.first) && parts.first.length > 1) return (name, said([parts.first]));
    }
    return null;
  }

  // ---- Workouts ----

  /// The exercise [c] names: one of yours, or one from the library.
  (String, ExerciseEntry?, int, int)? _exercise(String c) {
    for (final (name, key) in _exs) {
      final m = RegExp('\\b${RegExp.escape(key)}(?:s|es)?\\b').firstMatch(c);
      if (m != null) return (name, _book.find(name), m.start, m.end);
    }
    if (RegExp(r'\b(?:ran|run|running) out\b').hasMatch(c)) return null;
    // Past tenses that the library spells another way.
    final probe = c.replaceAllMapped(RegExp(r'\b(ran|swam|rode|jogged)\b'),
        (m) => const {'ran': 'run', 'swam': 'swim', 'rode': 'bike', 'jogged': 'jog'}[m[1]]!);
    // Every word start is tried, so "lat pull" failing on "lat pulldown"
    // still lets "pulldown" match from its own start.
    final starts = [0, for (var k = 0; k + 1 < probe.length; k++) if (probe[k] == ' ') k + 1];
    for (var i = 0; i < exerciseLibrary.length; i++) {
      for (final p in starts) {
        final m = _exerciseRes[i].matchAsPrefix(probe, p);
        if (m == null || m.end == m.start) continue;
        var e = m.end;
        while (e < probe.length && _letter(probe.codeUnitAt(e))) {
          e++;
        }
        if (!_okTails.contains(probe.substring(m.end, e))) continue;
        final word = probe.substring(m.start, e).split(' ').first;
        final stem = word.replaceFirst(RegExp(r'(?:s|ed|ing|ning)$'), '');
        if ((_ambiguous.contains(word) || _ambiguous.contains(stem)) && !_strongMetric.hasMatch(c)) continue;
        final name = exerciseLibrary[i].name;
        return (word == 'yoga' ? 'Yoga' : name, _book.builtInNamed(name), m.start, e);
      }
    }
    return null;
  }

  static bool _letter(int u) => u >= 97 && u <= 122;

  WorkoutIntent? _workout(String c) {
    final digits = RegExp(r'\d').hasMatch(c);
    // "Walked the dog" with "Walk the dog" planned is that activity, done;
    // so is "did yoga" with a stretch planned. With numbers ("did yoga for
    // 30 minutes"), or with nothing like it planned, it is a workout.
    if (!digits && _pastStart.hasMatch(c) && (_matchActivity(c, whole: true) ?? _matchKind(c)) != null) return null;
    // "Biceps done" or "chest triceps" is a gym session, not curls made up.
    if (!digits && RegExp('^(?:$_bodyParts)\$').hasMatch(_kindOf(c)?.$2 ?? '')) return null;
    var ex = _exercise(c);
    if (ex == null) {
      if (_extra(c) case final w?) return w;
    }
    // "Walked 8000 steps", "5000 steps".
    if (ex == null && _stepsRe.hasMatch(c)) {
      ex = ('Brisk walk', _book.builtInNamed('Brisk walk'), 0, 0);
    }
    if (ex == null) {
      // "A 45 minute workout", "gym for an hour".
      final g = _genericWorkout.firstMatch(c);
      final seconds = _seconds(c);
      if (g == null || seconds == null) return null;
      final word = g[1]!;
      final name = word == 'cardio' ? 'Cardio' : 'Workout';
      return WorkoutIntent(exercise: name, kind: ExerciseKind.timed, sets: 1, seconds: seconds, km: _num1(_kmRe, c));
    }
    final (name, info, start, end) = ex;
    final before = c.substring(0, start);
    final numberFirst = RegExp(r'\b\d+(?:\.\d+)? (?:[a-z]+ )?$').hasMatch(before);
    final numberAfter = RegExp(r'^\s*\d').hasMatch(c.substring(end));
    final cue = _workoutVerb.hasMatch(c) || _metric.hasMatch(c) || numberFirst || (before.trim().isEmpty && numberAfter);
    if (!cue) return null;
    return _build(name, info, c, numberFirst: numberFirst ? before : null);
  }

  /// Sports and surya namaskar, which the exercise library doesn't have:
  /// the name, how it is counted, and its words.
  static final _extras = [
    ('Surya namaskar', ExerciseKind.bodyweight, RegExp(r'\b(?:surya ?namaskaa?ra?s?|sun salutations?)\b')),
    ('Table tennis', ExerciseKind.timed, RegExp(r'\b(?:table tennis|ping ?pong)\b')),
    ('Badminton', ExerciseKind.timed, RegExp(r'\bbadminton\b')),
    ('Tennis', ExerciseKind.timed, RegExp(r'\btennis\b')),
    ('Football', ExerciseKind.timed, RegExp(r'\b(?:football|soccer)\b')),
    ('Cricket', ExerciseKind.timed, RegExp(r'\bcricket\b')),
    ('Basketball', ExerciseKind.timed, RegExp(r'\bbasketball\b')),
    ('Volleyball', ExerciseKind.timed, RegExp(r'\bvolleyball\b')),
    ('Kabaddi', ExerciseKind.timed, RegExp(r'\bkabaddi\b')),
    ('Hockey', ExerciseKind.timed, RegExp(r'\bhockey\b')),
    ('Pickleball', ExerciseKind.timed, RegExp(r'\bpickleball\b')),
  ];

  /// Whether [c] names a sport or surya namaskar.
  static bool _extraIn(String c) => _extras.any((e) => e.$3.hasMatch(c));

  /// A sport played or surya namaskar done: "played badminton for an hour",
  /// "30 minutes of cricket", "did 12 surya namaskars", "10 rounds of surya
  /// namaskar", "practised cricket", "went for badminton". A sport needs a
  /// time or a verb of doing; one watched, one liked ("I love playing
  /// cricket"), a match gone to or a game on the phone is not a workout,
  /// and one still being played ("playing badminton now") needs a time. A
  /// sport with no time is an hour.
  WorkoutIntent? _extra(String c) {
    // "Like" says liking it, but not in "like a pro" or "like 2 hours".
    if (RegExp(r'\b(?:watch|watched|watching|saw|tv|score|tickets?|love|loves|'
            r'(?:i|we|you|they|really|also|just|do|dont|still|totally) like|like(?! (?:an?|the|\d+)\b)|likes|enjoy|'
            r'enjoys|hate|hates|prefer|favou?rite|fan|phone|mobile|online|video|console)\b')
        .hasMatch(c)) {
      return null;
    }
    final played = RegExp(r'\b(?:played|did|done|finished|completed|practi[sc]ed|practi[sc]ing|practice|'
            r'went to play)\b')
        .hasMatch(c);
    // A match or a game is watched unless it was played: going for one is
    // watching it. "A game of badminton" is played.
    if (!played && RegExp(r'\b(?:match|matches|game(?! of\b)|games(?! of\b)|stadium|tournament|final)\b').hasMatch(c)) {
      return null;
    }
    final verb = played || RegExp(r'\bwent for\b').hasMatch(c);
    final seconds = _seconds(c);
    for (final (name, kind, re) in _extras) {
      final m = re.firstMatch(c);
      if (m == null) continue;
      if (kind == ExerciseKind.timed || seconds != null) {
        if (seconds == null && !verb) return null;
        return WorkoutIntent(exercise: name, kind: ExerciseKind.timed, sets: 1, seconds: seconds ?? 3600);
      }
      // Counted in rounds, one salutation each: "3 sets of 12" is 36, a set
      // said alone is a round, and a number right after the name counts
      // them ("surya namaskar 108").
      final sets = RegExp(r'\b(\d+) (?:sets?|rounds?) of (\d+)\b').firstMatch(c);
      final rounds = RegExp(r'\b(\d+) (?:rounds?|times|reps?|sets?)\b').firstMatch(c) ??
          RegExp(r'\b(\d+) (?:[a-z]+ )?$').firstMatch(c.substring(0, m.start)) ??
          RegExp(r'^ (\d+)\b(?! ?(?:min|hour|sec|km|kg)\b)').firstMatch(c.substring(m.end));
      if (sets == null && rounds == null && !verb) return null;
      final n = sets != null
          ? int.parse(sets[1]!) * int.parse(sets[2]!)
          : rounds == null
              ? 12
              : int.parse(rounds[1]!);
      if (n < 1) return null;
      return WorkoutIntent(exercise: name, kind: kind, sets: 1, reps: n);
    }
    return null;
  }

  /// Numbers for the exercise said before: "and 2 sets of 6 at 70 kg".
  WorkoutIntent? _workoutNumbers(String c, WorkoutIntent previous) {
    if (!_metric.hasMatch(c)) return null;
    return _build(previous.exercise, _book.find(previous.exercise), c, kind: previous.kind);
  }

  WorkoutIntent _build(String name, ExerciseEntry? info, String c, {String? numberFirst, ExerciseKind? kind}) {
    int? sets, reps;
    final so = _setsOfReps.firstMatch(c);
    final tx = _times.firstMatch(c);
    final rs = _repsForSets.firstMatch(c);
    if (so != null) {
      sets = int.parse(so[1]!);
      reps = int.parse(so[2]!);
    } else if (rs != null) {
      reps = int.parse(rs[1]!);
      sets = int.parse(rs[2]!);
    } else if (tx != null) {
      final a = int.parse(tx[1]!), b = int.parse(tx[2]!);
      // "12 x 3" is said too: the small number is the sets.
      (sets, reps) = a > b && b <= 5 && a >= 6 ? (b, a) : (a, b);
    } else {
      sets = _int(_setsOnly, c);
      reps = _int(_repsOnly, c);
      if (reps == null && numberFirst != null) {
        final m = RegExp(r'\b(\d+)(?: [a-z]+)? $').firstMatch(numberFirst);
        if (m != null) reps = int.parse(m[1]!);
      }
      if (reps == null && sets == null) {
        // "Squats 20": a number straight after the exercise.
        final after = RegExp(r'^(?:\D*?)\b(\d+)\b(?! ?(?:kg|km|min|hour|sec|g|ml|sets?)\b)').firstMatch(c);
        if (after != null && !_durationRe.hasMatch(c) && !_kmRe.hasMatch(c)) reps = int.parse(after[1]!);
      }
    }
    final kg = _num1(_kgRe, c);
    var km = _num1(_kmRe, c);
    final steps = _stepsRe.firstMatch(c);
    if (km == null && steps != null) km = (int.parse(steps[1]!) * _stepM / 100).round() / 10;
    var seconds = _seconds(c);
    var k = kind ?? info?.kind ?? (kg != null ? ExerciseKind.weighted : reps != null ? ExerciseKind.bodyweight : ExerciseKind.timed);
    if (kg != null && k == ExerciseKind.bodyweight) k = ExerciseKind.weighted;
    if (k == ExerciseKind.timed) {
      // A time or distance said without sets is one go: "15 minutes of skipping".
      if (sets == null && (seconds != null || km != null)) sets = 1;
      if (seconds == null && km != null) seconds = (km * _paceMin(info) * 60).round();
      seconds ??= info?.seconds ?? 600;
      sets ??= info?.sets ?? 1;
      return WorkoutIntent(exercise: name, kind: k, sets: sets, km: km, seconds: seconds);
    }
    sets ??= reps != null ? 1 : info?.sets ?? 3;
    reps ??= info?.reps ?? 10;
    return WorkoutIntent(exercise: name, kind: k, sets: sets, reps: reps, kg: k == ExerciseKind.weighted ? kg : null);
  }

  /// Usual minutes per km, to time a distance said without a time (yours
  /// goes at the pace of the built-in exercise it moves like).
  static double _paceMin(ExerciseEntry? info) => switch (info?.figure) {
        'Brisk walk' => 11,
        'Cycling' => 3,
        'Swimming' => 25,
        'Rowing machine' => 5,
        _ => 6,
      };

  static int? _int(RegExp re, String c) {
    final m = re.firstMatch(c);
    return m == null ? null : int.parse(m[1]!);
  }

  static double? _num1(RegExp re, String c) {
    final m = re.firstMatch(c);
    return m == null ? null : double.parse(m[1]!);
  }

  /// All the time said in [c], in seconds: "1 hour", "45 min", "30 sec".
  static int? _seconds(String c) {
    var total = 0.0;
    var found = false;
    for (final m in _durationRe.allMatches(c)) {
      final n = double.parse(m[1]!);
      total += n * switch (m[2]) { 'hour' => 3600, 'min' => 60, _ => 1 };
      found = true;
    }
    return found && total > 0 ? total.round() : null;
  }

  // ---- Meals ----

  bool _foodsIn(String c) => _foods.any((f) => f.$1.hasMatch(c));

  /// Whether [c] names one of your saved meals, as whole words (a meal
  /// called "Wat" is not in "water").
  bool _knownIn(String c) => _meals.any((m) => RegExp('\\b${RegExp.escape(m.$2)}(?:s|es)?\\b').hasMatch(c));

  static String? _slotName(String raw) {
    if (raw.contains('breakfast') || raw == 'brekkie') return 'Breakfast';
    if (raw == 'lunch') return 'Lunch';
    if (raw == 'dinner' || raw == 'supper') return 'Dinner';
    if (raw.startsWith('post') || raw.startsWith('after')) return 'Post-workout';
    return 'Snack';
  }

  MealIntent? _meal(String c, {required bool eat}) {
    // Coffee or tea "with milk" is the drink made with milk, which its own
    // values hold: not a glass of milk besides.
    var t = ' $c '.replaceAllMapped(
        RegExp(r'\b(coffee|tea|chai) with (?:a little |some |a bit of |a splash of )?milk\b'), (m) => m[1]!);
    String? slot;
    final sm = _slotRe.firstMatch(t);
    if (sm != null) {
      slot = _slotName(sm[1]!);
      t = t.replaceRange(sm.start, sm.end, ' ');
    }
    final items = <MealItem>[];
    for (final (meal, key) in _meals) {
      final re = RegExp('(?:\\b(\\d+(?:\\.\\d+)?|a|an) (?:(?:servings?|plates?|bowls?|glass(?:es)?) (?:of )?)?)?'
          '(?:\\bmy )?\\b${RegExp.escape(key)}(?:s|es)?\\b');
      final m = re.firstMatch(t);
      if (m == null) continue;
      items.add(MealItem.ofMeal(meal, amount: _qty(m[1])));
      t = t.replaceRange(m.start, m.end, ' , ');
    }
    // Your foods whose names hold "with", "plus" or a comma ("curd with
    // sugar") stay whole.
    final whole = <String>[];
    var parts = t;
    for (final (re, _) in _yourFoods) {
      parts = parts.replaceAllMapped(re, (m) {
        if (!_mealJoin.hasMatch(m[0]!)) return m[0]!;
        whole.add(m[0]!);
        return ' §${whole.length - 1}§ ';
      });
    }
    for (final seg in parts.split(_mealJoin)) {
      final s = seg.replaceAllMapped(RegExp(r'§(\d+)§'), (m) => whole[int.parse(m[1]!)]);
      items.addAll(_foodsInSegment(s, eat: eat));
    }
    // "Dates", "chips", "cookies" and "cereal" are food in a clause about
    // eating: one with a verb of eating or a mealtime in it, or one with
    // nothing but foods and how much ("3 dates and 10 almonds"). "Set the
    // dates" is not, even after "had oats".
    if (items.any(_everyday) && slot == null && !_ateVerb.hasMatch(c) && !_onlyFood(t)) {
      items.removeWhere(_everyday);
    }
    if (items.isEmpty) return null;
    return MealIntent(items, slot: slot);
  }

  /// What joins foods in one meal: "rice with dal", "oats plus milk".
  static final _mealJoin = RegExp(r'\bwith\b|\bplus\b|,');

  /// Food words that often mean something else: "save the dates".
  static const _everydayWords = {'date', 'dates', 'cookie', 'cookies', 'chips', 'cereal', 'cereals'};

  static bool _everyday(MealItem i) => i.food != null && _everydayWords.contains(i.name);

  /// A verb of eating said outright. Not "have": "I have two dates this week".
  static final _ateVerb = RegExp(r'\b(?:ate|eaten|eat|eating|had|having|drank|consumed|snacked|munched)\b');

  /// What a clause about food says besides the foods: how much, and eating.
  static final _foodNoise = RegExp('\\b(?:\\d+(?:\\.\\d+)?|ate|eaten|eat|eating|drank|drink|drinking|drunk|consumed|'
      'snacked|munched|had|having|a|an|my|some|the|also|just|more|another|little|bit|for|of|with|plus|and|small|'
      'big|large|medium|full|heaped|level|extra|$_unitAlt)\\b|,');

  /// Whether [t] says nothing but foods and how much of them.
  bool _onlyFood(String t) {
    var rest = t;
    for (final (start, end, _) in claimFoods(t, _foods).reversed) {
      rest = rest.replaceRange(start, end, ' ');
    }
    return _collapse(rest.replaceAll(_foodNoise, ' ')).isEmpty;
  }

  List<MealItem> _foodsInSegment(String segment, {required bool eat}) {
    var s = _collapse(segment);
    if (s.isEmpty) return const [];
    // Momos are kept by name and count, with what fills them, as the food
    // list has no values for them: "2 chicken momos" is 2 momos, not 2
    // servings of chicken.
    final momos = <(int, MealItem)>[];
    s = s.replaceAllMapped(_momosRe, (m) {
      final amount = _qty(m[1]), unit = _unitOf(m[2]);
      final name = unit == null && amount != null && amount > 1 ? m[3]!.replaceFirst(RegExp(r's$'), '') : m[3]!;
      momos.add((m.start, MealItem(name: name, amount: amount, unit: unit)));
      return ' ' * (m.end - m.start);
    });
    final found = claimFoods(s, _foods);
    if (found.isEmpty) {
      // Momos with nothing else said but eating them: "had 2 chicken momos".
      if (momos.isNotEmpty && (eat || _collapse(s.replaceAll(_eatNoise, ' ')).isEmpty)) {
        return [for (final (_, item) in momos) item];
      }
      if (!eat) return const [];
      // Something eaten that the food list doesn't know: keep the words, without numbers.
      final rest = _collapse(s.replaceAll(_eatNoise, ' '));
      final m = _unknownFood.firstMatch(rest);
      if (m == null || !RegExp('[a-z]{3,}').hasMatch(m[3]!)) return const [];
      if (_quiet.containsAll(m[3]!.split(' '))) return const [];
      // Where it was eaten is not what: "ate at a restaurant", "ate out".
      if (_eatenWhere.hasMatch(m[3]!)) return const [];
      final amount = _qty(m[1]);
      var name = m[3]!;
      if (amount != null && amount > 1 && name.length > 3 && name.endsWith('s') && !name.endsWith('ss')) {
        name = name.substring(0, name.length - 1);
      }
      return [MealItem(name: name, amount: amount, unit: _unitOf(m[2]))];
    }
    final out = <(int, MealItem)>[...momos];
    // A dish the food list has no values for, said with one it has, is
    // kept by its name: "misal pav" is misal and pav, not only pav.
    for (final m in _namedOnly.allMatches(s)) {
      if (found.any((f) => m.start < f.$2 && f.$1 < m.end)) continue;
      out.add((m.start, MealItem(name: m[0]!)));
    }
    var from = 0;
    for (final (i, (start, end, food)) in found.indexed) {
      final nextStart = i + 1 < found.length ? found[i + 1].$1 : s.length;
      final before = _qtyBefore.firstMatch(s.substring(from, start));
      final after = before == null ? _qtyAfter.firstMatch(s.substring(end, nextStart)) : null;
      double? amount;
      String? unit;
      if (before != null) {
        amount = _qty(before[1]);
        unit = _unitOf(before[2]);
      } else if (after != null) {
        amount = _qty(after[1]);
        unit = _unitOf(after[2]);
      }
      if (amount != null && amount <= 0) amount = null;
      // A food named by any word before it ("bhindi sabzi") doesn't take
      // the verb: "ate bhaji" is bhaji.
      final spoken = s.substring(start, end).replaceFirst(_eatenFirst, '');
      out.add((start, MealItem.ofFood(food, _singular(food, spoken), amount: amount, unit: unit)));
      from = after != null ? end + after.end : end;
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, item) in out) item];
  }

  /// Words that say where or with whom something was eaten.
  static final _eatenWhere = RegExp(r'^(?:at|in|out|outside|from|together|alone)\b');

  /// Dishes said with another food that the food list has no values for.
  static final _namedOnly = RegExp(r'\b(?:misal|kulche|kulcha|baati|bhature|bhatura|kadhi)\b');

  /// Momos, how many and what fills them: "2 chicken momos", "2 plates of
  /// veg momos".
  static final _momosRe = RegExp(r'(?:\b(\d+(?:\.\d+)?|a|an) (?:(plates?|bowls?|servings?) (?:of )?)?)?'
      r'\b((?:(?:veg|vegetable|chicken|paneer|mutton|pork|fish|prawn|egg|cheese|corn|mushroom|aloo|soya) )?momos?)\b');

  /// A verb of eating at the start of a food's words.
  static final _eatenFirst =
      RegExp(r'^(?:ate|eaten|eat|eating|had|have|having|drank|drink|drinking|munched|snacked|consumed) ');

  /// "idlis" → "idli", "potatoes" → "potato"; names the food list only
  /// knows in the plural ("oats", "sprouts"), and a food said by its own
  /// name ("pumpkin seeds"), stay as they are.
  static String _singular(Food food, String spoken) {
    if (spoken == food.name.toLowerCase()) return spoken;
    final re = RegExp('^(?:${food.pattern})\$');
    for (final cut in ['es', 's']) {
      if (spoken.length > cut.length + 2 && spoken.endsWith(cut)) {
        final one = spoken.substring(0, spoken.length - cut.length);
        if (re.hasMatch(one)) return one;
      }
    }
    return spoken;
  }
}
