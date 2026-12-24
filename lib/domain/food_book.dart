/// Masters' foods put together: the built-in food list with your changes to
/// it, and the foods you added. Typed meals, spoken meals, food pictures and
/// the Foods screens all read foods from one [FoodBook], so a food you add or
/// change is known the same way everywhere.
library;

import '../data/db/database.dart';
import 'food_estimate.dart';
import 'masters.dart';

/// Built-in foods whose values are per 100 ml: the drinks.
const builtInLiquids = {
  'black coffee or tea', 'plant milk', 'soy milk', 'buttermilk', 'lassi', 'milk', 'milk tea', 'coffee', 'juice',
  'soft drink', 'vegetable juice',
};

/// What one piece of a built-in food is called, where it isn't the food's
/// own name: a scoop of whey, a slice of toast, a teaspoon of ghee.
const _builtInPieceWords = {
  'whey': 'scoop',
  'casein': 'scoop',
  'cheese': 'slice',
  'peanut butter': 'tbsp',
  'almonds': 'almond',
  'nuts': 'nut',
  'toast': 'slice',
  'pizza': 'slice',
  'ghee or oil': 'tsp',
  'ice cream': 'scoop',
  'dhokla': 'piece',
  'biscuits': 'biscuit',
  'dark chocolate': 'square',
  'sweet corn': 'cob',
  'dates': 'date',
  'raisins': 'raisin',
  'pineapple': 'slice',
  'strawberries': 'strawberry',
};

/// One food as Masters shows it: a built-in food, as the app has it or with
/// your change, or one of your own.
class FoodEntry {
  const FoodEntry._(this.id, this.food, {this.builtin, this.row});

  /// The id a part of one of your meals keeps: your food's row id, or
  /// [builtinId] of its name for a built-in food.
  final String id;

  /// The food as estimates use it: with your values, when you changed it.
  final Food food;

  /// The built-in food as the app has it; null for one of your own.
  final Food? builtin;

  /// Your row: your own food, or your change to the built-in one.
  final FoodItemRow? row;

  String get name => food.name;

  bool get isBuiltin => builtin != null;

  /// One you added, not one that comes with the app.
  bool get isYours => builtin == null;

  /// A built-in food with a row of yours: changed, hidden, or both.
  bool get isChanged => builtin != null && row != null;

  /// A built-in food whose values, names, sizes or picture you changed;
  /// one you only hid is not. Its values are read as the app uses them,
  /// as the food editor starts from them.
  bool get isEdited {
    final b = builtin, r = row;
    if (b == null || r == null) return false;
    final f = food;
    return !sameAsBuiltIn(
      b,
      protein: f.per100.protein,
      carbs: f.knowsCarbs ? f.per100.carbs : null,
      fat: f.knowsFat ? f.per100.fat : null,
      kcal: f.knowsKcal ? f.per100.kcal : null,
      servingG: f.servingG,
      pieceG: f.pieceG,
      liquid: r.liquid,
      category: r.category,
      aliases: r.aliases,
      servingLabel: r.servingLabel,
      pieceWord: r.pieceWord,
      picture: r.picture,
    );
  }

  /// Left out of pickers; typed and spoken meals still find it.
  bool get hidden => row?.hidden ?? false;

  /// Its values are per 100 ml, and amounts are in ml.
  bool get liquid => row?.liquid ?? builtInLiquids.contains(name.toLowerCase());

  /// "g", or "ml" for a drink.
  String get unit => liquid ? 'ml' : 'g';

  /// The picture you chose for it, or null for the one its name suggests.
  String? get picture => row?.picture;

  /// Other names it goes by, as you wrote them.
  List<String> get aliases => commaList(row?.aliases);

  /// What one piece is called ("roti", "scoop"); null when it isn't
  /// counted in pieces.
  String? get pieceWord {
    if (food.pieceG == null) return null;
    final own = row?.pieceWord?.trim();
    if (own != null && own.isNotEmpty) return own;
    final b = builtin;
    return b == null ? 'piece' : builtInPieceWord(b);
  }

  /// What one usual serving is called: "bowl", "glass", or "serving".
  String get servingWord {
    final own = row?.servingLabel?.trim();
    return own == null || own.isEmpty ? 'serving' : own;
  }

  /// Its pieces are small, like raisins or almonds: a usual amount of it is
  /// a serving, and its pieces are counted whole.
  bool get smallPieces {
    final g = food.pieceG;
    return g != null && g < smallPieceG;
  }

  /// The unit an amount of it is counted in first: pieces when it has
  /// them, unless they are small, otherwise servings.
  String get usualUnit => food.pieceG != null && !smallPieces ? PartUnit.piece : PartUnit.serving;

  /// The units an amount of it can be in: pieces (when it has them),
  /// servings, and grams or ml.
  List<String> get units => [if (food.pieceG != null) PartUnit.piece, PartUnit.serving, liquid ? PartUnit.ml : PartUnit.g];

  /// What [amount] [unit]s of it is called: "2 rotis", "1 bowl", "150 g".
  String amountLabel(double amount, String unit) {
    final n = fmtNumber(amount);
    return switch (unit) {
      PartUnit.piece => '$n ${countOf(pieceWord ?? 'piece', amount)}',
      PartUnit.serving => '$n ${countOf(servingWord, amount)}',
      _ => '$n $unit',
    };
  }

  /// One usual amount and what it gives: "1 roti (40 g) · 3.6 g protein ·
  /// 120 kcal". Calories are left out when they are unknown.
  String get summary {
    final grams = gramsIn(food, 1, usualUnit);
    final n = nutrientsIn(food, grams);
    return [
      '${amountLabel(1, usualUnit)} (${fmtNumber(grams)} $unit)',
      '${fmtNumber(n.protein)} g protein',
      if (n.kcal case final kcal?) '${kcal.round()} kcal',
    ].join(' · ');
  }

  /// Whether a search for [query] (put as normalizeName puts it) finds it:
  /// by a part of its name or of another name you gave it, or, for a
  /// built-in food, by a whole word the app knows it by, such as "dahi"
  /// for curd or "chapati" for roti.
  bool foundBy(String query) =>
      query.isEmpty ||
      normalizeName(name).contains(query) ||
      aliases.any((a) => normalizeName(a).contains(query)) ||
      (_builtInWords[builtin]?.hasMatch(query) ?? false);

  @override
  String toString() => 'FoodEntry($id)';
}

/// A piece lighter than this, in grams (or ml), is too small to count a
/// usual amount of the food in: a raisin, an almond.
const smallPieceG = 5.0;

/// Each built-in food's own words, as typed meals find them.
final _builtInWords = Map<Food?, RegExp>.identity()
  ..addEntries([for (final (re, f) in builtInMatchers) MapEntry(f, re)]);

/// What one piece of the built-in food [b] is called: "scoop" for whey,
/// otherwise the food's own name ("roti", "egg").
String builtInPieceWord(Food b) => _builtInPieceWords[b.name.toLowerCase()] ?? b.name;

/// Whether a food kept with these values is just the built-in food [b] as
/// the app has it: the same values per 100 and sizes, a drink or not as
/// [b] is, its group, no other names, no word for a serving, its own word
/// for a piece or none (a word without a piece size counts for nothing),
/// and no picture. Hidden is not a value. FoodEntry.isEdited and the food
/// editor's save both go by this, so a food the list shows as built in is
/// one that a save keeps built in.
bool sameAsBuiltIn(
  Food b, {
  required double protein,
  required double? carbs,
  required double? fat,
  required double? kcal,
  required double servingG,
  required double? pieceG,
  required bool liquid,
  required String? category,
  required String? aliases,
  required String? servingLabel,
  required String? pieceWord,
  required String? picture,
}) {
  bool near(double? a, double? c) => a == null || c == null ? a == c : (a - c).abs() < 1e-6;
  final m = b.per100, word = pieceWord?.trim() ?? '';
  return near(protein, m.protein) &&
      near(carbs, m.carbs) &&
      near(fat, m.fat) &&
      near(kcal, m.kcal) &&
      near(servingG, b.servingG) &&
      near(pieceG, b.pieceG) &&
      liquid == builtInLiquids.contains(b.name.toLowerCase()) &&
      FoodCategory.of(category) == b.category &&
      commaList(aliases).isEmpty &&
      (servingLabel?.trim() ?? '').isEmpty &&
      (word.isEmpty || pieceG == null || word == builtInPieceWord(b)) &&
      picture == null;
}

/// [amount] [unit]s of the food called [name] in words: "2 rotis", "1 bowl
/// of dal", "2 scoops of whey", "150 g paneer". [e] is the food, while it
/// is still in Foods; without it a piece is a "piece".
String partLabel(FoodEntry? e, String name, double amount, String unit) {
  final n = fmtNumber(amount);
  switch (unit) {
    case PartUnit.piece:
      final word = e?.pieceWord ?? 'piece';
      final w = word.toLowerCase(), named = name.toLowerCase();
      // "2 rotis", not "2 rotis of roti".
      if (w == named || countOf(w, 2) == named) return '$n ${countOf(word, amount)}';
      return '$n ${countOf(word, amount)} of $name';
    case PartUnit.serving:
      return '$n ${countOf(e?.servingWord ?? 'serving', amount)} of $name';
    default:
      return '$n $unit $name';
  }
}

/// Words ending in "o" that take "es" for more than one ("potatoes"); other
/// words in "o" take "s" ("momos", "burritos").
const esAfterO = {'potato', 'tomato', 'mango'};

/// [word] for [n] of it: "roti", "2 rotis", "1.5 scoops", "2 glasses",
/// "2 potatoes". Short units, and other words that end in "s", stay.
String countOf(String word, double n) {
  if ((n - 1).abs() < 1e-9 || word.isEmpty) return word;
  final w = word.toLowerCase(), last = w.split(' ').last;
  if (const {'g', 'ml', 'kg', 'tsp', 'tbsp'}.contains(last)) return word;
  if (RegExp(r'(?:ss|ch|sh|x)$').hasMatch(w) || esAfterO.contains(last)) return '${word}es';
  if (w.endsWith('s')) return word;
  if (RegExp(r'[^aeiou]y$').hasMatch(w)) return '${word.substring(0, word.length - 1)}ies';
  return '${word}s';
}

/// 2 → "2", 1.5 → "1.5", 0.25 → "0.25", 33.333 → "33.3".
String fmtNumber(double v) {
  if ((v - v.roundToDouble()).abs() < 1e-9) return '${v.round()}';
  final s = v.toStringAsFixed(v.abs() < 1 ? 2 : 1);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}

/// Protein, and carbs, fat and calories when they are known, in an amount
/// of food or a whole meal. A sum is unknown where any part of it is.
class Nutrients {
  const Nutrients(this.protein, {this.carbs, this.fat, this.kcal});

  /// Nothing yet, with every value known: where a sum starts.
  static const none = Nutrients(0, carbs: 0, fat: 0, kcal: 0);

  final double protein;
  final double? carbs;
  final double? fat;
  final double? kcal;

  Nutrients operator +(Nutrients o) =>
      Nutrients(protein + o.protein, carbs: _plus(carbs, o.carbs), fat: _plus(fat, o.fat), kcal: _plus(kcal, o.kcal));

  Nutrients operator *(double f) => Nutrients(
        protein * f,
        carbs: carbs == null ? null : carbs! * f,
        fat: fat == null ? null : fat! * f,
        kcal: kcal == null ? null : kcal! * f,
      );

  static double? _plus(double? a, double? b) => a == null || b == null ? null : a + b;

  @override
  String toString() => 'Nutrients($protein, carbs: $carbs, fat: $fat, kcal: $kcal)';
}

/// What [grams] (or ml) of [food] gives.
Nutrients nutrientsIn(Food food, double grams) {
  final m = food.per100 * (grams / 100);
  return Nutrients(
    m.protein,
    carbs: food.knowsCarbs ? m.carbs : null,
    fat: food.knowsFat ? m.fat : null,
    kcal: food.knowsKcal ? m.kcal : null,
  );
}

/// Grams (or ml) in [amount] [unit]s of [food], [unit] being one of
/// [PartUnit]. A piece of a food that isn't counted in pieces is a serving.
double gramsIn(Food food, double amount, String unit) => switch (unit) {
      PartUnit.piece => amount * (food.pieceG ?? food.servingG),
      PartUnit.serving => amount * food.servingG,
      _ => amount,
    };

/// How a recognised amount of [food] reads in one of your meals: whole
/// pieces as pieces, one usual serving as a serving, anything else in grams
/// (or ml when [liquid]).
(double amount, String unit) partAmountOf(Food food, double grams, {bool liquid = false}) {
  final piece = food.pieceG;
  if (piece != null) {
    final n = grams / piece;
    if (n.round() >= 1 && (n - n.round()).abs() < 0.05) return (n.round().toDouble(), PartUnit.piece);
  }
  if ((grams - food.servingG).abs() < 0.5) return (1, PartUnit.serving);
  return ((grams * 10).round() / 10, liquid ? PartUnit.ml : PartUnit.g);
}

/// [r] as a food the estimator can use: one of your own, found by its name
/// and other names, or the built-in [builtin] with your values (its words
/// stay its own). Values that make no sense, such as a negative weight,
/// fall back to safe ones.
Food foodOfRow(FoodItemRow r, {Food? builtin}) {
  double grams(double? v) => v == null || !v.isFinite || v < 0 ? 0 : v;
  double? size(double? v) => v != null && v.isFinite && v > 0 ? v : null;
  return Food(
    builtin?.name ?? r.name.trim(),
    builtin?.pattern ?? wordsPattern([r.name, ...commaList(r.aliases)], typedFoodText) ?? RegExp.escape(r.name),
    Macros(protein: grams(r.protein), carbs: grams(r.carbs), fat: grams(r.fat), kcal: grams(r.kcal)),
    servingG: size(r.servingG) ?? builtin?.servingG ?? 100,
    pieceG: size(r.pieceG),
    category: FoodCategory.of(r.category),
    liquid: r.liquid,
    knowsCarbs: r.carbs != null,
    knowsFat: r.fat != null,
    knowsKcal: r.kcal != null,
  );
}

/// A pattern that finds any of [words], put in the text's form by [plain]
/// and escaped, so a word is only ever itself: longest first, each also
/// with "s" or "es" after it. Null when no word is left.
String? wordsPattern(Iterable<String> words, String Function(String text) plain) {
  final alts = {for (final w in words) plain(w).trim()}..removeWhere((w) => w.isEmpty);
  if (alts.isEmpty) return null;
  final sorted = alts.toList()..sort((a, b) => b.length.compareTo(a.length));
  return '(?:${sorted.map(RegExp.escape).join('|')})(?:e?s)?';
}

/// The built-in food list and your rows together, as one list of foods.
///
/// Your own foods come first and claim their words before any built-in
/// food does, longest names first, so "protein oats" is yours even though
/// "oats" is built in. Then come the other names you gave built-in foods,
/// and then the built-in list in its own order, in which the more specific
/// foods come first ("egg white" before "egg"); a built-in food you changed
/// keeps its place there with your values. Names you write are escaped, so
/// they are only ever plain words. Hidden foods are left out of [visible]
/// but are still found in what you type or say.
class FoodBook {
  FoodBook._(this.entries, {Map<String, List<String>> sameName = const {}})
      : version = ++_versions,
        _sameName = sameName,
        _byId = {
          for (final e in entries) ...{e.id: e, for (final id in sameName[e.id] ?? const <String>[]) id: e},
        },
        _byFood = Map<Food, FoodEntry>.identity()..addEntries([for (final e in entries) MapEntry(e.food, e)]);

  /// [rows] are your foods and your changes to built-in ones (rows whose
  /// id comes from [builtinId]). Deleted rows are left out; of two of your
  /// foods with the same name (as two phones can make them), the one saved
  /// last is kept, and the other's id finds it too, so a meal made of
  /// either is made of it.
  factory FoodBook.of(Iterable<FoodItemRow> rows) {
    final changes = <String, FoodItemRow>{};
    final mine = <String, FoodItemRow>{};
    final others = <String, List<String>>{};
    for (final r in rows) {
      if (r.deletedAt != null) continue;
      final key = builtinKeyOf(r.id);
      if (key != null) {
        changes[key] = r;
        continue;
      }
      final name = normalizeName(r.name);
      if (name.isEmpty) continue;
      final had = mine[name];
      if (had != null) {
        final newer = r.updatedAt.isAfter(had.updatedAt);
        (others[name] ??= []).add(newer ? had.id : r.id);
        if (!newer) continue;
      }
      mine[name] = r;
    }
    final yours = [for (final r in mine.values) FoodEntry._(r.id, foodOfRow(r), row: r)]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return FoodBook._(
      [
        ...yours,
        for (final f in foods)
          if (changes[normalizeName(f.name)] case final r?)
            FoodEntry._(builtinId(f.name), foodOfRow(r, builtin: f), builtin: f, row: r)
          else
            FoodEntry._(builtinId(f.name), f, builtin: f),
      ],
      sameName: {for (final MapEntry(key: name, value: ids) in others.entries) mine[name]!.id: ids},
    );
  }

  /// The built-in list alone, as the app has it.
  static final builtIn = FoodBook.of(const []);

  static var _versions = 0;

  /// Different for every book made, so what was worked out from an older
  /// one can be told apart.
  final int version;

  /// Every food: yours by name, then the built-in ones in their order.
  final List<FoodEntry> entries;

  final Map<String, List<String>> _sameName;
  final Map<String, FoodEntry> _byId;
  final Map<Food, FoodEntry> _byFood;
  final _matchers = <Object, List<(RegExp, Food)>>{};
  final _yours = <Object, List<(RegExp, Food)>>{};

  /// The food a part of one of your meals names; null when it is gone.
  FoodEntry? byId(String? id) => id == null ? null : _byId[id];

  /// The ids of your other foods with the name of your food [id], left out
  /// for it (two phones can each add one); [byId] finds it by them too.
  List<String> sameNameIds(String id) => _sameName[id] ?? const [];

  /// The entry [food] comes from, when it is one of this book's foods.
  FoodEntry? entryOf(Food food) => _byFood[food];

  /// The food called [name], in any case and spacing; yours first.
  FoodEntry? named(String name) {
    final key = normalizeName(name);
    for (final e in entries) {
      if (normalizeName(e.name) == key) return e;
    }
    return null;
  }

  /// The foods to pick from: every one that isn't hidden.
  Iterable<FoodEntry> get visible => entries.where((e) => !e.hidden);

  /// How many foods come with the app.
  int get builtInCount => foods.length;

  /// How many foods you added.
  int get yoursCount => entries.where((e) => e.isYours).length;

  /// How many built-in foods you changed (hiding one is not a change).
  int get changedCount => entries.where((e) => e.isEdited).length;

  /// How many foods are hidden.
  int get hiddenCount => entries.where((e) => e.hidden).length;

  /// The foods in the order they claim words in typed text.
  List<(RegExp, Food)> get typed => matchers(typedFoodText);

  /// The foods in the order they claim words, for text in the form [plain]
  /// puts words in (typed text, or speech): yours first, then the built-in
  /// list.
  List<(RegExp, Food)> matchers(String Function(String text) plain) =>
      _matchers[plain] ??= [...yourMatchers(plain), ..._builtInPart()];

  /// Only what you wrote: your foods with their other names, longest first,
  /// then the other names you gave built-in foods, longest first.
  List<(RegExp, Food)> yourMatchers(String Function(String text) plain) => _yours[plain] ??= () {
        (RegExp, Food, int)? find(FoodEntry e, List<String> words) {
          final p = wordsPattern(words, plain);
          if (p == null) return null;
          final longest = words.map((w) => plain(w).length).fold(0, (a, b) => a > b ? a : b);
          return (RegExp('(?<![a-z0-9])$p(?![a-z0-9])'), e.food, longest);
        }

        int longestFirst((RegExp, Food, int) a, (RegExp, Food, int) b) => b.$3.compareTo(a.$3);
        final own = [
          for (final e in entries)
            if (e.isYours) ?find(e, [e.name, ...e.aliases]),
        ]..sort(longestFirst);
        final added = [
          for (final e in entries)
            if (e.isChanged && e.aliases.isNotEmpty) ?find(e, e.aliases),
        ]..sort(longestFirst);
        return [for (final (re, food, _) in [...own, ...added]) (re, food)];
      }();

  List<(RegExp, Food)> _builtInPart() => [
        for (final (i, e) in entries.where((e) => e.isBuiltin).indexed) (builtInMatchers[i].$1, e.food),
      ];
}
