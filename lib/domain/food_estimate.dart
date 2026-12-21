/// A rough, offline guess of what a typed meal contains, from a small table
/// of common foods. It is always shown as an estimate the user can edit.
library;

/// Protein, carbs and fat in grams, and energy in kcal.
class Macros {
  const Macros({this.protein = 0, this.carbs = 0, this.fat = 0, this.kcal = 0});

  final double protein;
  final double carbs;
  final double fat;
  final double kcal;

  static const zero = Macros();

  Macros operator +(Macros o) =>
      Macros(protein: protein + o.protein, carbs: carbs + o.carbs, fat: fat + o.fat, kcal: kcal + o.kcal);

  Macros operator *(double f) => Macros(protein: protein * f, carbs: carbs * f, fat: fat * f, kcal: kcal * f);
}

/// One food the estimator knows.
class Food {
  const Food(this.name, this.pattern, this.per100, {required this.servingG, this.pieceG});

  /// Short name shown in the breakdown.
  final String name;

  /// What to look for in the text (a regular expression, matched on whole words).
  final String pattern;

  /// Per 100 g (or 100 ml for drinks).
  final Macros per100;

  /// Grams in one piece, slice, scoop or roti; null when it is not counted.
  final double? pieceG;

  /// Grams when no amount is given, or for "a bowl", "a plate", "a glass".
  final double servingG;
}

/// Typical values for cooked food, from common nutrition tables. More specific
/// names come first: "egg white" before "egg", "chicken biryani" before "chicken".
const foods = <Food>[
  // Drinks that add nothing, so they are not mistaken for milk tea or coffee.
  Food('black coffee or tea', r'black (?:coffee|tea)|green tea|herbal tea', Macros.zero, servingG: 200),
  Food('egg white', r'egg whites?', Macros(protein: 10.9, carbs: 0.7, fat: 0.2, kcal: 52), servingG: 99, pieceG: 33),
  Food('egg', r'eggs?(?: (?:omelet(?:te)?s?|bhurji|curry))?|anda', Macros(protein: 12.6, carbs: 0.7, fat: 9.5, kcal: 143),
      servingG: 100, pieceG: 50),
  Food('omelette', r'omelet(?:te)?s?', Macros(protein: 10.5, carbs: 1, fat: 12, kcal: 154), servingG: 120, pieceG: 120),
  Food('whey', r'whey(?: protein)?|protein (?:shake|powder)', Macros(protein: 78, carbs: 8, fat: 6, kcal: 390),
      servingG: 30, pieceG: 30),
  Food('protein bar', r'protein bars?', Macros(protein: 33, carbs: 37, fat: 12, kcal: 380), servingG: 60, pieceG: 60),
  Food('biryani', r'(?:chicken |mutton |egg |veg |paneer )?biri?yani', Macros(protein: 8, carbs: 22, fat: 7, kcal: 180),
      servingG: 300),
  Food('chicken curry', r'chicken (?:curry|masala|gravy)|butter chicken', Macros(protein: 14, carbs: 5, fat: 10, kcal: 165),
      servingG: 200),
  Food('chicken breast', r'chicken breasts?|grilled chicken|chicken tikka|tandoori chicken|boiled chicken',
      Macros(protein: 31, carbs: 0, fat: 3.6, kcal: 165), servingG: 150),
  Food('sandwich', r'(?:chicken |veg |egg |paneer |cheese )?sandwich(?:es)?', Macros(protein: 9, carbs: 28, fat: 8, kcal: 220),
      servingG: 150, pieceG: 150),
  Food('burger', r'(?:chicken |veg |paneer )?burgers?', Macros(protein: 12, carbs: 22, fat: 11, kcal: 240),
      servingG: 180, pieceG: 180),
  Food('pizza', r'(?:chicken |veg |paneer |cheese )?pizzas?', Macros(protein: 11, carbs: 33, fat: 10, kcal: 266),
      servingG: 200, pieceG: 100),
  Food('chicken', r'chicken', Macros(protein: 27, carbs: 0, fat: 7, kcal: 175), servingG: 150),
  Food('fish', r'fish|salmon|tuna|basa|rohu|pomfret|surmai|cod|tilapia|mackerel|bangda',
      Macros(protein: 22, carbs: 0, fat: 5, kcal: 135), servingG: 150),
  Food('prawns', r'prawns?|shrimps?', Macros(protein: 24, carbs: 0, fat: 1, kcal: 105), servingG: 120),
  Food('mutton', r'mutton|lamb|goat', Macros(protein: 25, carbs: 0, fat: 17, kcal: 255), servingG: 150),
  Food('beef', r'beef|steak', Macros(protein: 26, carbs: 0, fat: 15, kcal: 250), servingG: 150),
  Food('paneer', r'paneer', Macros(protein: 18, carbs: 3.6, fat: 20, kcal: 265), servingG: 100),
  Food('tofu', r'tofu', Macros(protein: 15, carbs: 3, fat: 8, kcal: 145), servingG: 100),
  Food('soya chunks', r'soya? chunks|soya|nutrela', Macros(protein: 52, carbs: 33, fat: 0.5, kcal: 345), servingG: 50),
  Food('Greek yogurt', r'greek yog(?:h)?urt|hung curd', Macros(protein: 9.5, carbs: 4, fat: 2, kcal: 73), servingG: 150),
  Food('plant milk', r'(?:almond|oat|rice) milk', Macros(protein: 0.5, carbs: 3, fat: 1.2, kcal: 25), servingG: 250),
  Food('soy milk', r'soy milk', Macros(protein: 3.3, carbs: 3, fat: 1.8, kcal: 43), servingG: 250),
  Food('buttermilk', r'buttermilk|chaas|chaach|chhach', Macros(protein: 1.3, carbs: 2, fat: 0.9, kcal: 22), servingG: 250),
  Food('lassi', r'lassi', Macros(protein: 3, carbs: 12, fat: 3, kcal: 90), servingG: 250),
  Food('curd', r'curd|dahi|yog(?:h)?urt|raita', Macros(protein: 3.5, carbs: 4.7, fat: 3.3, kcal: 61), servingG: 150),
  Food('milk', r'milk|doodh', Macros(protein: 3.3, carbs: 4.8, fat: 3.3, kcal: 61), servingG: 250),
  Food('cheese', r'(?<!cottage )cheese(?: slices?)?', Macros(protein: 20, carbs: 4, fat: 26, kcal: 330),
      servingG: 20, pieceG: 20),
  Food('peanut butter', r'peanut butter', Macros(protein: 25, carbs: 20, fat: 50, kcal: 590), servingG: 32, pieceG: 16),
  Food('peanuts', r'peanuts?|groundnuts?|moongfali', Macros(protein: 26, carbs: 16, fat: 49, kcal: 567), servingG: 30),
  Food('almonds', r'almonds?|badam', Macros(protein: 21, carbs: 22, fat: 50, kcal: 580), servingG: 25, pieceG: 1.2),
  Food('nuts', r'nuts|cashews?|walnuts?|kaju|akhrot|pistachios?', Macros(protein: 17, carbs: 22, fat: 52, kcal: 600),
      servingG: 25, pieceG: 2),
  Food('sprouts', r'(?:moong )?sprouts|sprouted moong', Macros(protein: 7, carbs: 15, fat: 0.5, kcal: 95), servingG: 100),
  Food('chana', r'chole|chana|chickpeas?', Macros(protein: 8.5, carbs: 25, fat: 4, kcal: 165), servingG: 150),
  Food('rajma', r'rajma|kidney beans', Macros(protein: 8, carbs: 21, fat: 2, kcal: 135), servingG: 150),
  Food('sambar', r'sambh?ar', Macros(protein: 3, carbs: 9, fat: 2, kcal: 65), servingG: 150),
  Food('dal', r'dal(?: makhani| tadka| fry)?|daal|dhal|lentils?', Macros(protein: 6, carbs: 15, fat: 2.5, kcal: 105),
      servingG: 150),
  Food('sattu', r'sattu', Macros(protein: 20, carbs: 60, fat: 7, kcal: 400), servingG: 40),
  Food('hummus', r'hummus', Macros(protein: 8, carbs: 14, fat: 10, kcal: 177), servingG: 60),
  Food('chilla', r'(?:besan )?ch(?:ee|i)ll?as?', Macros(protein: 10, carbs: 25, fat: 8, kcal: 210), servingG: 80, pieceG: 80),
  Food('paratha', r'(?:aloo |gobi |paneer |methi )?parathas?|parottas?', Macros(protein: 6.5, carbs: 40, fat: 13, kcal: 300),
      servingG: 80, pieceG: 80),
  Food('naan', r'naans?', Macros(protein: 9, carbs: 50, fat: 5, kcal: 290), servingG: 90, pieceG: 90),
  Food('roti', r'rotis?|chapatt?is?|phulkas?|fulkas?', Macros(protein: 8, carbs: 43, fat: 7, kcal: 265),
      servingG: 80, pieceG: 40),
  Food('toast', r'toasts?|breads?', Macros(protein: 11, carbs: 45, fat: 3.5, kcal: 255), servingG: 60, pieceG: 30),
  Food('idli', r'idl(?:i|y|ies|is)', Macros(protein: 5, carbs: 20, fat: 0.5, kcal: 98), servingG: 120, pieceG: 40),
  Food('dosa', r'(?:masala |plain |rava )?dosas?|dosai', Macros(protein: 3.8, carbs: 29, fat: 5, kcal: 170),
      servingG: 80, pieceG: 80),
  Food('upma', r'upma|uppit', Macros(protein: 3, carbs: 20, fat: 5, kcal: 140), servingG: 200),
  Food('poha', r'poha|pohe|aval', Macros(protein: 2.6, carbs: 25, fat: 4.5, kcal: 150), servingG: 200),
  Food('khichdi', r'khich(?:di|ri)', Macros(protein: 4.5, carbs: 18, fat: 3, kcal: 120), servingG: 250),
  Food('oats', r'oats|oatmeal|porridge|muesli', Macros(protein: 13, carbs: 67, fat: 7, kcal: 380), servingG: 40),
  Food('quinoa', r'quinoa', Macros(protein: 4.4, carbs: 21, fat: 1.9, kcal: 120), servingG: 150),
  Food('rice', r'(?:brown |white |jeera |fried )?rice|chawal|pulao', Macros(protein: 2.7, carbs: 28, fat: 0.3, kcal: 130),
      servingG: 150),
  Food('pasta', r'pasta|spaghetti|macaroni|noodles|maggi', Macros(protein: 5.5, carbs: 30, fat: 1.5, kcal: 155),
      servingG: 200),
  Food('sweet potato', r'sweet potato(?:es)?|shakarkandi', Macros(protein: 1.6, carbs: 20, fat: 0.1, kcal: 86),
      servingG: 130, pieceG: 130),
  Food('potato', r'potato(?:es)?|aloo', Macros(protein: 2, carbs: 17, fat: 0.1, kcal: 77), servingG: 150, pieceG: 150),
  Food('makhana', r'makhanas?|fox ?nuts', Macros(protein: 9.7, carbs: 77, fat: 0.1, kcal: 350), servingG: 30),
  Food('banana', r'bananas?|kela', Macros(protein: 1.1, carbs: 23, fat: 0.3, kcal: 89), servingG: 118, pieceG: 118),
  Food('apple', r'apples?|seb', Macros(protein: 0.3, carbs: 14, fat: 0.2, kcal: 52), servingG: 180, pieceG: 180),
  Food('fruit', r'fruits?|oranges?|papaya|mangoe?s?|grapes|berries|watermelon|guavas?|pomegranate',
      Macros(protein: 0.8, carbs: 13, fat: 0.3, kcal: 55), servingG: 150, pieceG: 150),
  Food('milk tea', r'chai|tea', Macros(protein: 1.2, carbs: 7, fat: 1.3, kcal: 45), servingG: 150),
  Food('coffee', r'coffee|latte|cappuccino', Macros(protein: 1.5, carbs: 5, fat: 1.5, kcal: 40), servingG: 200),
  Food('ghee or oil', r'ghee|butter|oil', Macros(protein: 0, carbs: 0, fat: 90, kcal: 810), servingG: 5, pieceG: 5),
  Food('vegetables', r'(?:\w+ )?(?:sabzi|sabji|subzi|bhaji)|salad|veg(?:gie|etable)?s?',
      Macros(protein: 2, carbs: 8, fat: 3, kcal: 70), servingG: 150),
];

/// One recognised food in the text.
class EstimatePart {
  const EstimatePart(this.food, this.grams, this.macros, {required this.amountGiven});

  final Food food;
  final double grams;
  final Macros macros;

  /// False when no amount was typed and a usual serving was assumed.
  final bool amountGiven;

  /// "3× egg", "150 g chicken".
  String get label {
    final piece = food.pieceG;
    if (piece != null) {
      final n = grams / piece;
      if ((n - n.round()).abs() < 0.05 && n.round() >= 1) return '${n.round()}× ${food.name}';
    }
    return '${grams.round()} g ${food.name}';
  }
}

class MealEstimate {
  const MealEstimate(this.parts, {required this.complete});

  final List<EstimatePart> parts;

  /// False when part of the text was not recognised.
  final bool complete;

  Macros get total => parts.fold(Macros.zero, (sum, p) => sum + p.macros);
  int get proteinG => total.protein.round();
}

const _numberWords = {
  'a': 1, 'an': 1, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7,
  'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12, 'couple': 2, 'few': 3,
  'dozen': 12, 'half': 0.5, 'quarter': 0.25,
};

const _qty = r'(\d+(?:\.\d+)?|\d+/\d+|a couple of|a few|a dozen|a half|half a|a quarter|'
    r'\b(?:an?|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|couple|few|dozen|half|quarter)\b)';
const _unit = r'(kgs?|kilos?|grams?|gms?|gm|g|ml|litres?|liters?|ltrs?|l|cups?|bowls?|katoris?|glass(?:es)?|plates?|'
    r'slices?|pieces?|pcs?|pc|scoops?|tbsps?|tablespoons?|tsps?|teaspoons?|handfuls?|servings?|nos?|x)';

final _foodPatterns = [for (final f in foods) RegExp('\\b(?:${f.pattern})\\b')];
final _before = RegExp('$_qty\\s*(?:$_unit\\b)?\\.?\\s*(?:of\\s+)?(?:[a-z-]+\\s+){0,3}\$');
final _after = RegExp('^\\s*(?:[a-z-]+\\s+){0,2}[-:(]?\\s*(?:x\\s*)?$_qty\\s*$_unit\\b');
final _split = RegExp(r',|;|\+|&|\band\b|\bwith\b|\bplus\b|\bn\b');

double? _parseQty(String raw) {
  final s = raw.trim();
  final frac = RegExp(r'^(\d+)/(\d+)$').firstMatch(s);
  if (frac != null) {
    final d = int.parse(frac.group(2)!);
    return d == 0 ? null : int.parse(frac.group(1)!) / d;
  }
  final n = double.tryParse(s);
  if (n != null) return n;
  if (s.contains('couple')) return 2;
  if (s.contains('few')) return 3;
  if (s.contains('dozen')) return 12;
  if (s.contains('half')) return 0.5;
  if (s.contains('quarter')) return 0.25;
  return _numberWords[s]?.toDouble();
}

double _grams(Food food, double qty, String? unit) {
  final u = unit ?? '';
  if (RegExp(r'^(?:kgs?|kilos?)$').hasMatch(u)) return qty * 1000;
  if (RegExp(r'^(?:grams?|gms?|gm|g|ml)$').hasMatch(u)) return qty;
  if (RegExp(r'^(?:litres?|liters?|ltrs?|l)$').hasMatch(u)) return qty * 1000;
  if (RegExp(r'^(?:cups?|bowls?|katoris?|glass(?:es)?|plates?|servings?)$').hasMatch(u)) return qty * food.servingG;
  if (RegExp(r'^(?:tbsps?|tablespoons?)$').hasMatch(u)) return qty * 15;
  if (RegExp(r'^(?:tsps?|teaspoons?)$').hasMatch(u)) return qty * 5;
  if (RegExp(r'^handfuls?$').hasMatch(u)) return qty * 30;
  // A count: pieces, slices, scoops, or just "3 eggs".
  return qty * (food.pieceG ?? food.servingG);
}

/// Finds the foods in [text] and adds them up, or returns null when none is
/// recognised. "3 eggs and 2 slices whole wheat toast" → 3× egg + 2× toast.
MealEstimate? estimateMeal(String text) {
  final lower = text.toLowerCase().replaceAll('½', ' 1/2').replaceAll(RegExp(r'\s+'), ' ');
  final parts = <EstimatePart>[];
  var complete = true;
  for (final segment in lower.split(_split)) {
    final seg = segment.trim();
    if (seg.isEmpty) continue;
    // Each food claims its words; later (less specific) foods skip claimed text.
    final found = <(int, int, Food)>[];
    for (final (fi, food) in foods.indexed) {
      for (final m in _foodPatterns[fi].allMatches(seg)) {
        if (found.any((f) => m.start < f.$2 && m.end > f.$1)) continue;
        found.add((m.start, m.end, food));
      }
    }
    if (found.isEmpty) {
      // Words like "homemade" or "masala" alone are fine; anything with letters counts as unknown food.
      if (RegExp(r'[a-z]{3,}').hasMatch(seg)) complete = false;
      continue;
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    var from = 0;
    for (final (i, (start, end, food)) in found.indexed) {
      final nextStart = i + 1 < found.length ? found[i + 1].$1 : seg.length;
      final before = _before.firstMatch(seg.substring(from, start));
      final after = _after.firstMatch(seg.substring(end, nextStart));
      double? qty;
      String? unit;
      if (before != null) {
        qty = _parseQty(before.group(1)!);
        unit = before.group(2);
      } else if (after != null) {
        qty = _parseQty(after.group(1)!);
        unit = after.group(2);
      }
      final given = qty != null && qty > 0;
      final grams = given ? _grams(food, qty, unit) : food.servingG;
      parts.add(EstimatePart(food, grams, food.per100 * (grams / 100), amountGiven: given));
      from = after != null && before == null ? end + after.end : end;
    }
  }
  return parts.isEmpty ? null : MealEstimate(parts, complete: complete);
}
