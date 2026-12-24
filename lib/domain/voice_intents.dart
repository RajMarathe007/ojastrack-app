/// Understands what you say (or type) to log your day: water, meals,
/// workouts, study, a weigh-in and activities you finished.
///
/// It is plain Dart, so every rule can be tested without a phone. Speech
/// arrives as lower-case words without punctuation, often with numbers as
/// words ("two glasses") and the odd slip ("drank to glasses"), so the text
/// is tidied first, then split into clauses ("and", "then", commas), and
/// each clause becomes one thing to log. A clause without a verb of its own
/// carries on from the one before: "had 2 eggs and a roti" is one meal.
library;

import '../core/format.dart';
import 'exercise_book.dart';
import 'exercise_library.dart';
import 'food_book.dart';
import 'food_estimate.dart';
import 'prep_types.dart';
import 'training_types.dart';
import 'water_sizes.dart';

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

/// Names from the app that spoken words are matched against: today's
/// activities, your study tracks, the exercises in your workouts, your
/// saved meals and your foods.
class VoiceContext {
  const VoiceContext({
    this.activities = const [],
    this.tracks = const [],
    this.exercises = const [],
    this.meals = const [],
    this.usualWaterMl = glassMl,
    this.foods,
    this.exerciseBook,
    this.waterSizes,
  });

  static const empty = VoiceContext();

  /// Titles of today's activities, for "done with gym".
  final List<String> activities;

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
    _ => amount * (food.pieceG ?? food.servingG),
  };
}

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

/// One of today's activities, done.
final class DoneIntent extends VoiceIntent {
  const DoneIntent(this.activity);

  /// The activity's title, as it is in your plan.
  final String activity;

  @override
  String get summary => '$activity done';

  @override
  String toString() => 'DoneIntent($activity)';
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
  r(r'\b(\d+(?:\.\d+)?) ?(?:hours?|hrs?|hr)\b', (m) => '${m[1]} hour');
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
};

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
    if (_pluralUnits.contains(next) || food) w[i] = '$n';
  }
  return w.join(' ');
}

final _filler = RegExp(r'\b(?:um+|uh+|hmm+|er|erm|okay|ok|please|actually|basically|yeah|you know|i mean|just now|'
    r'right now|this morning|this afternoon|this evening|tonight|today|in the morning|in the evening|'
    r'in the afternoon|at night)\b');

/// Words that put a time of day before a number: "at 7:30", "by 9 pm".
const _timeWords = r'(?:at|around|about|by|from|till|until|since|before|after)';

/// Units a decimal can be in, so "at 12.50 kg" is a weight, not a time.
const _decimalUnits = r'(?:kgs?|kilos?|kilograms?|g|gms?|grams?|ml|l|litres?|liters?|ltrs?|km|kms|miles?|lbs?|'
    r'pounds?|mins?|minutes?|hours?|hrs?|secs?|seconds?)';

/// A time of day ("at 7:30", "at 7.30", "5 pm", "7 o'clock"): when
/// something happened, not how much of it, so it goes before amounts are read.
final _clockTime = RegExp('(?:\\b$_timeWords\\s+)?\\b\\d{1,2}(?:[:.\\s]\\d{2})?\\s*'
    "(?:[ap]\\.?\\s?m\\b\\.?|o'?\\s?clock\\b)"
    '|\\b$_timeWords\\s+\\d{1,2}:\\d{2}\\b'
    '|\\b(?:at|by|from|till|until|since|before|after)\\s+(?:[01]?\\d|2[0-3])\\.[0-5]\\d\\b(?!\\s*$_decimalUnits\\b)');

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
  s = _wordsToNumbers(s);
  // Times said in words ("at seven pm") are digits by now.
  s = s.replaceAll(_clockTime, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final words = s.split(' ');
  s = [
    for (var i = 0; i < words.length; i++)
      // Pani is water, but pani puri is a snack.
      _paani.hasMatch(words[i]) && i + 1 < words.length && _puri.hasMatch(words[i + 1])
          ? words[i]
          : _wordFixes[words[i]] ?? words[i],
  ].join(' ');
  s = s.replaceAll(RegExp(r'\bway protein\b'), 'whey protein');
  s = _fractions(s);
  s = _units(s);
  s = _slips(s, isFood);
  s = s.replaceAll(_filler, ' ');
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

// ---- Splitting into clauses ----

final _separators = RegExp(r'\s*,\s*|\s+(?:and then|and also|and after that|after that|afterwards|then|also|plus|and)\s+');

/// A new action starts at these verbs, even without "and" before them.
final _actionStart = RegExp(r'\s+(?=(?:ate|had|drank|did|ran|walked|jogged|cycled|swam|studied|revised|practised|'
    r'practiced|learned|learnt|weighed|finished|completed)\b)');

/// A question ("how much water did I drink") is not something to log.
final _question = RegExp(r'^(?:how|what|whats|when|where|why|which|who|whose|is there|are there|is it|do i|did i|'
    r'does|have i|can you|could you|can i|should i|would you|will you|tell me|show me)\b');

/// Plans, wishes and things that didn't happen: "I need to drink more
/// water", "didn't go to the gym", "study tomorrow".
final _notALog = RegExp(r'\b(?:need|needs|want|wants|wanna|gonna|going to|have to|has to|got to|gotta|should|'
    r'must|remind|reminder|will|shall|would|could|dont|didnt|doesnt|havent|hasnt|wont|cant|cannot|never|not|'
    r'forgot|forget|forgotten|remember|missed|plan to|planning to|try to|trying to|hope to|hoping to|about to|'
    r'yet to|'
    r'tomorrow|yesterday|buy|bought|buying|ran out|run out|out of|shopping|groceries|recipe)\b');

/// Words that begin a sentence about something already done:
/// "meditated", "walked the dog", "took my vitamins".
final _pastStart = RegExp(r'^(?:i )?(?:(?:have|just|already|also) )*(?:[a-z]{3,}ed|did|went|took|read|wrote|slept|'
    r'woke|sat)\b');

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
final _qtyBefore = RegExp('(?:^|\\s)(\\d+(?:\\.\\d+)?|a|an)\\s+(?:(?:small|big|large|medium|full|heaped|level|extra)\\s+)?'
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

Set<String> _keys(String text) => {
      for (final w in text.replaceAll(RegExp(r'\b(?:worked|working|work) out\b'), 'workout').split(' '))
        if (w.length > 1 && !_nameStop.contains(w) && !RegExp(r'^\d').hasMatch(w)) _canon(w),
    };

/// Which kind of thing a clause was, so the next one can carry on from it.
/// [ignored] is a plan or a wish ("buy milk and eggs"): the words after it
/// belong to it until a new verb starts something else.
enum _Kind { water, meal, workout, study, weight, done, ignored }

/// Verbs that start something new rather than carry on from the clause before.
final _ownVerb = RegExp(r'\b(?:ate|eaten|had|drank|drunk|did|done|ran|walked|jogged|cycled|swam|studied|revised|'
    r'practised|practiced|learned|learnt|weighed|weigh|weight|finished|completed|went|took|log|add)\b');

/// What the clause before left behind.
class _Prev {
  const _Prev(this.kind, {this.eat = false, this.workout, this.study});

  final _Kind kind;

  /// It used a verb of eating ("ate"), so unknown words are food too.
  final bool eat;
  final WorkoutIntent? workout;
  final StudyIntent? study;
}

/// Reads [text] and returns what to log, in the order said. Words that
/// aren't understood come back as [UnknownIntent]s; empty text gives nothing.
List<VoiceIntent> parseUtterance(String text, {VoiceContext context = VoiceContext.empty}) =>
    _Parser(context).parse(text);

class _Parser {
  _Parser(this.ctx)
      : _foods = (ctx.foods ?? FoodBook.builtIn).matchers(normalizeSpeech),
        _yourFoods = (ctx.foods ?? FoodBook.builtIn).yourMatchers(normalizeSpeech),
        // A name with nothing left once tidied (one written in another
        // script) would be found in every clause, so it is left out.
        _acts = [
          for (final a in ctx.activities)
            if (normalizeSpeech(a) case final key when key.isNotEmpty) (a, key),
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

  List<VoiceIntent> parse(String text) {
    var s = normalizeSpeech(text, isFood: _yourFoods.isEmpty ? null : _isYourFood);
    if (s.isEmpty) return const [];
    if (_question.hasMatch(s)) return [UnknownIntent(s)];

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
    _Prev? prev;
    for (final raw in clauses) {
      final c = _collapse(raw.replaceFirst(RegExp(r'^(?:(?:and|then|also|plus|so|well|just|like)\s+)+'), ''));
      if (c.isEmpty || c.split(' ').every(_quiet.contains)) continue;
      _amends = false;
      final (intent, next) = _clause(c, prev);
      prev = next;
      if (intent == null) continue;
      if (_amends && out.isNotEmpty && out.last is WorkoutIntent) {
        out[out.length - 1] = intent;
        continue;
      }

      // Join what belongs together: items of one meal, a topic and its time.
      final last = out.isEmpty ? null : out.last;
      if (intent is MealIntent && last is MealIntent && (intent.slot == null || last.slot == null || intent.slot == last.slot)) {
        out[out.length - 1] = MealIntent([...last.items, ...intent.items], slot: last.slot ?? intent.slot);
        continue;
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
        continue;
      }
      if (intent is UnknownIntent && last is UnknownIntent) {
        out[out.length - 1] = UnknownIntent('${last.text}, ${intent.text}');
        continue;
      }
      if (intent is StudyIntent && !_durationRe.hasMatch(c)) guessedMinutes.add(intent);
      out.add(intent);
    }
    return out;
  }

  /// One clause: what it says, and what the next clause may carry on from.
  (VoiceIntent?, _Prev?) _clause(String c, _Prev? prev) {
    const ignored = _Prev(_Kind.ignored);
    if (_notALog.hasMatch(_masked(c))) return (UnknownIntent(c), ignored);
    if (prev?.kind == _Kind.ignored && !_ownVerb.hasMatch(c)) return (UnknownIntent(c), ignored);

    // "Done with gym", "meditation done", "went for my walk".
    final target = _doneTarget(c);
    if (target != null) {
      final title = _matchActivity(target);
      if (title != null) return (DoneIntent(title), const _Prev(_Kind.done));
      if (RegExp(r'\d').hasMatch(target)) c = target;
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
    if (_waterWord.hasMatch(c) && !_foodsIn(c) && !_knownIn(c)) return (UnknownIntent(c), null);

    final study = _study(c);
    if (study != null) return (study, _Prev(_Kind.study, study: study));

    final workout = _workout(c);
    if (workout != null) return (workout, _Prev(_Kind.workout, workout: workout));

    final eat = _eatVerb.hasMatch(c);
    final meal = _meal(c, eat: eat || (prev?.kind == _Kind.meal && prev!.eat));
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
        final title = _matchActivity(c);
        if (title != null) return (DoneIntent(title), prev);
      default:
        break;
    }

    // "Meditated for 10 minutes", "walked the dog": something done that
    // names one of today's activities.
    if (_pastStart.hasMatch(c)) {
      final title = _matchActivity(c, whole: true);
      if (title != null) return (DoneIntent(title), const _Prev(_Kind.done));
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

  // ---- Done ----

  static final _donePatterns = [
    RegExp(r'^(?:i )?(?:(?:am|have|just|already|all) )*(?:done|finished|completed|complete|through) (?:with )?(.+)$'),
    RegExp(r'^(?:mark|tick|check|cross)(?: off)? (.+?)(?: as)?(?: (?:done|complete|completed|finished))?(?: off)?$'),
    RegExp(r'^(.+?) (?:(?:is|was|has been|got|all) )?(?:done|finished|completed|complete|over)$'),
    RegExp(r'^(?:i )?(?:did|have done) (?:my|the) (.+)$'),
    RegExp(r'^(?:i )?went (?:to|for) (?:my |the |a )?(.+)$'),
    RegExp(r'^(?:i )?had (?:my )?(breakfast|lunch|dinner|supper|snacks?)$'),
    RegExp(r'^(?:i )?(?:(?:have|just|already) )*(?:took|taken) (.+)$'),
    RegExp(r'^(?:i )?(?:(?:have|just|already) )*had (?:my|the) (.+)$'),
  ];

  String? _doneTarget(String c) {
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
    if (_foodsIn(c) || _knownIn(c)) return null;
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
      // "Practised yoga" is a workout, unless a track is named too.
      if (track == null && _exercise(c) != null) return null;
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
    for (final (name, key) in _tracks) {
      final parts = [for (final w in key.split(' ')) if (!const {'and', 'of', 'the', 'for', 'in', 'to', 'a'}.contains(w)) w];
      if (parts.isEmpty) continue;
      final initials = parts.map((w) => w[0]).join();
      if (parts.length > 1 && words.contains(initials)) return (name, [initials]);
      final significant = [for (final w in parts) if (w.length > 1) w];
      if (significant.isNotEmpty && significant.every(words.contains)) return (name, significant);
      if (words.contains(parts.first) && parts.first.length > 1) return (name, [parts.first]);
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
    final probe = c.replaceAllMapped(
        RegExp(r'\b(ran|swam|rode)\b'), (m) => const {'ran': 'run', 'swam': 'swim', 'rode': 'bike'}[m[1]]!);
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
    // "Walked the dog" with "Walk the dog" planned is that activity, done.
    if (!digits && _pastStart.hasMatch(c) && _matchActivity(c, whole: true) != null) return null;
    var ex = _exercise(c);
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

  bool _knownIn(String c) => _meals.any((m) => RegExp('\\b${RegExp.escape(m.$2)}').hasMatch(c));

  static String? _slotName(String raw) {
    if (raw.contains('breakfast') || raw == 'brekkie') return 'Breakfast';
    if (raw == 'lunch') return 'Lunch';
    if (raw == 'dinner' || raw == 'supper') return 'Dinner';
    if (raw.startsWith('post') || raw.startsWith('after')) return 'Post-workout';
    return 'Snack';
  }

  MealIntent? _meal(String c, {required bool eat}) {
    var t = ' $c ';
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
    final s = _collapse(segment);
    if (s.isEmpty) return const [];
    final found = claimFoods(s, _foods);
    if (found.isEmpty) {
      if (!eat) return const [];
      // Something eaten that the food list doesn't know: keep the words, without numbers.
      final rest = _collapse(s.replaceAll(_eatNoise, ' '));
      final m = _unknownFood.firstMatch(rest);
      if (m == null || !RegExp('[a-z]{3,}').hasMatch(m[3]!)) return const [];
      if (_quiet.containsAll(m[3]!.split(' '))) return const [];
      final amount = _qty(m[1]);
      var name = m[3]!;
      if (amount != null && amount > 1 && name.length > 3 && name.endsWith('s') && !name.endsWith('ss')) {
        name = name.substring(0, name.length - 1);
      }
      return [MealItem(name: name, amount: amount, unit: _unitOf(m[2]))];
    }
    final out = <MealItem>[];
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
      out.add(MealItem.ofFood(food, _singular(food, s.substring(start, end)), amount: amount, unit: unit));
      from = after != null ? end + after.end : end;
    }
    return out;
  }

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
