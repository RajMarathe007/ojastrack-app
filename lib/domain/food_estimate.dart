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

/// The groups the food list is sorted into. A food's category is one of
/// these keys, kept as plain text, and a key this list does not know reads
/// as [other].
abstract final class FoodCategory {
  static const grains = 'grains';
  static const legumes = 'legumes';
  static const dairy = 'dairy';
  static const eggs = 'eggs';
  static const meat = 'meat';
  static const veg = 'veg';
  static const fruit = 'fruit';
  static const nuts = 'nuts';
  static const fats = 'fats';
  static const snacks = 'snacks';
  static const drinks = 'drinks';
  static const supplements = 'supplements';
  static const dishes = 'dishes';
  static const other = 'other';

  /// Every key, in the order the groups are shown.
  static const all = [grains, legumes, dairy, eggs, meat, veg, fruit, nuts, fats, snacks, drinks, supplements, dishes, other];

  static const _labels = {
    grains: 'Grains & breads',
    legumes: 'Dals & legumes',
    dairy: 'Milk & dairy',
    eggs: 'Eggs',
    meat: 'Meat & fish',
    veg: 'Vegetables',
    fruit: 'Fruit',
    nuts: 'Nuts & seeds',
    fats: 'Ghee & oils',
    snacks: 'Snacks & sweets',
    drinks: 'Drinks',
    supplements: 'Supplements',
    dishes: 'Dishes',
    other: 'Other',
  };

  /// [key] when it is one of [all] (in any case, with spaces around it
  /// trimmed), otherwise [other].
  static String of(String? key) {
    final k = key?.trim().toLowerCase();
    return _labels.containsKey(k) ? k! : other;
  }

  /// What the group called [key] is shown as: "Dals & legumes". An unknown
  /// key is "Other".
  static String label(String? key) => _labels[of(key)]!;
}

/// One food the estimator knows.
class Food {
  const Food(this.name, this.pattern, this.per100,
      {required this.servingG,
      this.pieceG,
      this.category = FoodCategory.other,
      this.liquid = false,
      this.knowsCarbs = true,
      this.knowsFat = true,
      this.knowsKcal = true});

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

  /// Which group of the food list it is in: a [FoodCategory] key.
  final String category;

  /// Measured in ml: one of your foods can say so, and its amounts then
  /// read "250 ml". The built-in drinks keep reading in grams.
  final bool liquid;

  /// False for a value the food leaves unknown, as one of your own foods
  /// can: it reads 0 in [per100], and a total that takes it in is unknown
  /// too, so a meal never shows less than it had.
  final bool knowsCarbs;
  final bool knowsFat;
  final bool knowsKcal;
}

/// The vegetables' words: "salad", "veg", or "sabzi" or "bhaji" with any
/// word before it ("bhindi sabzi"), but not a bread's (pav bhaji is pav and
/// bhaji, bhakri bhaji bhakri and bhaji), an amount's or a small word's ("1
/// serving of sabzi", "2 spoon sabzi" are sabzi). As that word can be any
/// word, a food named by it keeps it (see [claimFoods]): "aloo sabzi" stays
/// potato.
const _anyVegetables = r'(?:(?!(?:pa+vs?|pao|puris?|pooris?|bhakris?|bhakar|of|a|an|the|some|my|our|and|or|with|'
    r'ki|ka|ke|chi|cha|che|chya|wali|wala|wale|bowls?|katoris?|vati|wati|vatya|watya|plates?|servings?|cups?|'
    r'portions?|helpings?|spoons?|chamach|chammach|chamche|tbsps?|tsps?|tablespoons?|teaspoons?|more|less|extra|'
    r'half|\d+) )\w+ )?'
    r'(?:sabzi|sabji|subzi|bhaji)|salad|veg(?:gie|etable)?s?';

/// Typical values for cooked food, from common nutrition tables. More specific
/// names come first: "egg white" before "egg", "chicken biryani" before "chicken".
const foods = <Food>[
  // Drinks that add nothing, so they are not mistaken for milk tea or coffee.
  Food('black coffee or tea', r'black (?:coffee|tea)|green tea|herbal tea', Macros.zero, servingG: 200,
      category: FoodCategory.drinks),
  Food('egg white', r'egg whites?', Macros(protein: 10.9, carbs: 0.7, fat: 0.2, kcal: 52), servingG: 99, pieceG: 33,
      category: FoodCategory.eggs),
  Food('egg', r'eggs?(?: (?:omelet(?:te)?s?|bhurji|curry))?|anda', Macros(protein: 12.6, carbs: 0.7, fat: 9.5, kcal: 143),
      servingG: 100, pieceG: 50, category: FoodCategory.eggs),
  Food('omelette', r'omelet(?:te)?s?', Macros(protein: 10.5, carbs: 1, fat: 12, kcal: 154), servingG: 120, pieceG: 120,
      category: FoodCategory.eggs),
  Food('whey', r'whey(?: protein)?|protein (?:shake|powder)', Macros(protein: 78, carbs: 8, fat: 6, kcal: 390),
      servingG: 30, pieceG: 30, category: FoodCategory.supplements),
  Food('protein bar', r'protein bars?', Macros(protein: 33, carbs: 37, fat: 12, kcal: 380), servingG: 60, pieceG: 60,
      category: FoodCategory.supplements),
  Food('biryani', r'(?:chicken |mutton |egg |veg |paneer )?biri?yani', Macros(protein: 8, carbs: 22, fat: 7, kcal: 180),
      servingG: 300, category: FoodCategory.dishes),
  Food('chicken curry', r'chicken (?:curry|masala|gravy)|butter chicken', Macros(protein: 14, carbs: 5, fat: 10, kcal: 165),
      servingG: 200, category: FoodCategory.dishes),
  Food('chicken breast', r'chicken breasts?|grilled chicken|chicken tikka|tandoori chicken|boiled chicken',
      Macros(protein: 31, carbs: 0, fat: 3.6, kcal: 165), servingG: 150, category: FoodCategory.meat),
  Food('sandwich', r'(?:chicken |veg |egg |paneer |cheese )?sandwich(?:es)?', Macros(protein: 9, carbs: 28, fat: 8, kcal: 220),
      servingG: 150, pieceG: 150, category: FoodCategory.dishes),
  Food('burger', r'(?:chicken |veg |paneer )?burgers?', Macros(protein: 12, carbs: 22, fat: 11, kcal: 240),
      servingG: 180, pieceG: 180, category: FoodCategory.dishes),
  Food('pizza', r'(?:chicken |veg |paneer |cheese )?pizzas?', Macros(protein: 11, carbs: 33, fat: 10, kcal: 266),
      servingG: 200, pieceG: 100, category: FoodCategory.dishes),
  Food('chicken', r'chicken', Macros(protein: 27, carbs: 0, fat: 7, kcal: 175), servingG: 150,
      category: FoodCategory.meat),
  Food('fish', r'(?:fish|salmon|tuna|basa|rohu|pomfret|surmai|cod|tilapia|mackerel|bangda)(?: (?:curry|fry|masala|tikka))?',
      Macros(protein: 22, carbs: 0, fat: 5, kcal: 135), servingG: 150, category: FoodCategory.meat),
  Food('prawns', r'prawns?|shrimps?', Macros(protein: 24, carbs: 0, fat: 1, kcal: 105), servingG: 120,
      category: FoodCategory.meat),
  Food('mutton', r'(?:mutton|lamb|goat)(?: (?:curry|masala|gravy|fry|rogan josh|keema))?', Macros(protein: 25, carbs: 0, fat: 17, kcal: 255), servingG: 150,
      category: FoodCategory.meat),
  Food('beef', r'beef|steak', Macros(protein: 26, carbs: 0, fat: 15, kcal: 250), servingG: 150,
      category: FoodCategory.meat),
  // Paneer masala dosa is paneer and a masala dosa.
  Food('paneer', r'paneer(?: (?:bhurji|curry|masala(?! dosas?\b)|butter masala(?! dosas?\b)|do pyaza))?',
      Macros(protein: 18, carbs: 3.6, fat: 20, kcal: 265), servingG: 100,
      category: FoodCategory.dairy),
  Food('tofu', r'tofu', Macros(protein: 15, carbs: 3, fat: 8, kcal: 145), servingG: 100, category: FoodCategory.legumes),
  Food('soya chunks', r'soya? chunks|soya|nutrela', Macros(protein: 52, carbs: 33, fat: 0.5, kcal: 345), servingG: 50,
      category: FoodCategory.legumes),
  Food('Greek yogurt', r'greek yog(?:h)?urt|hung curd', Macros(protein: 9.5, carbs: 4, fat: 2, kcal: 73), servingG: 150,
      category: FoodCategory.dairy),
  Food('plant milk', r'(?:almond|oat|rice) milk', Macros(protein: 0.5, carbs: 3, fat: 1.2, kcal: 25), servingG: 250,
      category: FoodCategory.dairy),
  Food('soy milk', r'soy milk', Macros(protein: 3.3, carbs: 3, fat: 1.8, kcal: 43), servingG: 250,
      category: FoodCategory.dairy),
  Food('buttermilk', r'buttermilk|chaas|chaach|chhach', Macros(protein: 1.3, carbs: 2, fat: 0.9, kcal: 22), servingG: 250,
      category: FoodCategory.dairy),
  Food('lassi', r'lassi', Macros(protein: 3, carbs: 12, fat: 3, kcal: 90), servingG: 250, category: FoodCategory.dairy),
  Food('curd', r'curd|dahi|yog(?:h)?urt|raita', Macros(protein: 3.5, carbs: 4.7, fat: 3.3, kcal: 61), servingG: 150,
      category: FoodCategory.dairy),
  Food('milk', r'milk|doodh', Macros(protein: 3.3, carbs: 4.8, fat: 3.3, kcal: 61), servingG: 250,
      category: FoodCategory.dairy),
  Food('cheese', r'(?<!cottage )cheese(?: slices?)?', Macros(protein: 20, carbs: 4, fat: 26, kcal: 330),
      servingG: 20, pieceG: 20, category: FoodCategory.dairy),
  Food('peanut butter', r'peanut butter', Macros(protein: 25, carbs: 20, fat: 50, kcal: 590), servingG: 32, pieceG: 16,
      category: FoodCategory.nuts),
  Food('peanuts', r'peanuts?|groundnuts?|moongfali', Macros(protein: 26, carbs: 16, fat: 49, kcal: 567), servingG: 30,
      category: FoodCategory.nuts),
  Food('almonds', r'almonds?|badam', Macros(protein: 21, carbs: 22, fat: 50, kcal: 580), servingG: 25, pieceG: 1.2,
      category: FoodCategory.nuts),
  Food('nuts', r'nuts|cashews?|walnuts?|kaju|akhrot|pistachios?', Macros(protein: 17, carbs: 22, fat: 52, kcal: 600),
      servingG: 25, pieceG: 2, category: FoodCategory.nuts),
  Food('sprouts', r'(?:moong )?sprouts|sprouted moong', Macros(protein: 7, carbs: 15, fat: 0.5, kcal: 95), servingG: 100,
      category: FoodCategory.legumes),
  Food('chana', r'chole|chana|chickpeas?', Macros(protein: 8.5, carbs: 25, fat: 4, kcal: 165), servingG: 150,
      category: FoodCategory.legumes),
  Food('rajma', r'rajma|kidney beans', Macros(protein: 8, carbs: 21, fat: 2, kcal: 135), servingG: 150,
      category: FoodCategory.legumes),
  Food('sambar', r'sambh?ar', Macros(protein: 3, carbs: 9, fat: 2, kcal: 65), servingG: 150,
      category: FoodCategory.legumes),
  Food('dal', r'dal(?: makhani| tadka| fry)?|daal|dhal|lentils?', Macros(protein: 6, carbs: 15, fat: 2.5, kcal: 105),
      servingG: 150, category: FoodCategory.legumes),
  Food('sattu', r'sattu', Macros(protein: 20, carbs: 60, fat: 7, kcal: 400), servingG: 40, category: FoodCategory.legumes),
  Food('hummus', r'hummus', Macros(protein: 8, carbs: 14, fat: 10, kcal: 177), servingG: 60,
      category: FoodCategory.legumes),
  Food('chilla', r'(?:(?:besan|moong(?: dal)?|dal) )?ch(?:ee|i)ll?as?', Macros(protein: 10, carbs: 25, fat: 8, kcal: 210), servingG: 80, pieceG: 80,
      category: FoodCategory.dishes),
  Food('paratha', r'(?:aloo |gobi |paneer |methi )?parathas?|parottas?', Macros(protein: 6.5, carbs: 40, fat: 13, kcal: 300),
      servingG: 80, pieceG: 80, category: FoodCategory.grains),
  Food('naan', r'naans?', Macros(protein: 9, carbs: 50, fat: 5, kcal: 290), servingG: 90, pieceG: 90,
      category: FoodCategory.grains),
  Food('roti', r'rotis?|chapatt?is?|phulkas?|fulkas?', Macros(protein: 8, carbs: 43, fat: 7, kcal: 265),
      servingG: 80, pieceG: 40, category: FoodCategory.grains),
  Food('toast', r'toasts?|breads?', Macros(protein: 11, carbs: 45, fat: 3.5, kcal: 255), servingG: 60, pieceG: 30,
      category: FoodCategory.grains),
  Food('idli', r'idl(?:i|y|ies|is)', Macros(protein: 5, carbs: 20, fat: 0.5, kcal: 98), servingG: 120, pieceG: 40,
      category: FoodCategory.dishes),
  Food('dosa', r'(?:masala |plain |rava )?dosas?|dosai', Macros(protein: 3.8, carbs: 29, fat: 5, kcal: 170),
      servingG: 80, pieceG: 80, category: FoodCategory.dishes),
  Food('upma', r'upma|uppit', Macros(protein: 3, carbs: 20, fat: 5, kcal: 140), servingG: 200,
      category: FoodCategory.dishes),
  Food('poha', r'poha|pohe|aval', Macros(protein: 2.6, carbs: 25, fat: 4.5, kcal: 150), servingG: 200,
      category: FoodCategory.dishes),
  Food('khichdi', r'(?:(?:dal|daal|moong(?: dal)?|masala|veg|sabudana) )?khich(?:di|ri)', Macros(protein: 4.5, carbs: 18, fat: 3, kcal: 120), servingG: 250,
      category: FoodCategory.dishes),
  Food('oats', r'oats|oatmeal|porridge|muesli', Macros(protein: 13, carbs: 67, fat: 7, kcal: 380), servingG: 40,
      category: FoodCategory.grains),
  Food('quinoa', r'quinoa', Macros(protein: 4.4, carbs: 21, fat: 1.9, kcal: 120), servingG: 150,
      category: FoodCategory.grains),
  Food('rice', r'(?:brown |white |jeera |fried )?rice|chawal|pulao', Macros(protein: 2.7, carbs: 28, fat: 0.3, kcal: 130),
      servingG: 150, category: FoodCategory.grains),
  Food('pasta', r'pasta|spaghetti|macaroni|noodles|maggi', Macros(protein: 5.5, carbs: 30, fat: 1.5, kcal: 155),
      servingG: 200, category: FoodCategory.grains),
  Food('sweet potato', r'sweet potato(?:es)?|shakarkandi', Macros(protein: 1.6, carbs: 20, fat: 0.1, kcal: 86),
      servingG: 130, pieceG: 130, category: FoodCategory.veg),
  Food('potato', r'potato(?:es)?|aloo', Macros(protein: 2, carbs: 17, fat: 0.1, kcal: 77), servingG: 150, pieceG: 150,
      category: FoodCategory.veg),
  Food('makhana', r'makhanas?|fox ?nuts', Macros(protein: 9.7, carbs: 77, fat: 0.1, kcal: 350), servingG: 30,
      category: FoodCategory.snacks),
  Food('banana', r'bananas?|kela', Macros(protein: 1.1, carbs: 23, fat: 0.3, kcal: 89), servingG: 118, pieceG: 118,
      category: FoodCategory.fruit),
  Food('apple', r'apples?|seb', Macros(protein: 0.3, carbs: 14, fat: 0.2, kcal: 52), servingG: 180, pieceG: 180,
      category: FoodCategory.fruit),
  Food('fruit', r'fruits?|oranges?|papaya|mangoe?s?|grapes|berries|watermelon|guavas?|pomegranate',
      Macros(protein: 0.8, carbs: 13, fat: 0.3, kcal: 55), servingG: 150, pieceG: 150, category: FoodCategory.fruit),
  Food('milk tea', r'chai|tea', Macros(protein: 1.2, carbs: 7, fat: 1.3, kcal: 45), servingG: 150,
      category: FoodCategory.drinks),
  Food('coffee', r'coffee|latte|cappuccino', Macros(protein: 1.5, carbs: 5, fat: 1.5, kcal: 40), servingG: 200,
      category: FoodCategory.drinks),
  Food('ghee or oil', r'ghee|butter|oil', Macros(protein: 0, carbs: 0, fat: 90, kcal: 810), servingG: 5, pieceG: 5,
      category: FoodCategory.fats),
  Food('vegetables', _anyVegetables, Macros(protein: 2, carbs: 8, fat: 3, kcal: 70), servingG: 150,
      category: FoodCategory.veg),

  // Foods added later come last. A dish whose name holds a food above is
  // the dish ("aloo samosa", "orange juice"; see [claimFoods]), and where a
  // food above is only part of the dish ("palak paneer", "besan chilla"),
  // the newer food's words leave it out. Values are per 100 g, or 100 ml for
  // drinks, as eaten: IFCT 2017 for Indian foods (and for Indian dishes, the
  // Indian Nutrient Databank, which is built on it), USDA FoodData Central
  // for the rest.

  // Per 100 g; USDA FoodData Central.
  Food('cottage cheese', r'cottage cheese', Macros(protein: 11, carbs: 4.3, fat: 2.3, kcal: 82), servingG: 100,
      category: FoodCategory.dairy),
  // Powder, per 100 g; USDA FoodData Central lists no casein, so this is its
  // whey-based protein powder, which is close to what casein powders list.
  Food('casein', r'(?:micellar )?casein(?: protein)?(?: (?:shake|powder))?',
      Macros(protein: 78.1, carbs: 6.3, fat: 1.6, kcal: 352), servingG: 33, pieceG: 33, category: FoodCategory.supplements),
  // Tomato juice, per 100 ml; USDA FoodData Central. Gourd, amla and the
  // other vegetable juices are about as light.
  Food('vegetable juice', r'(?:lauki|doodhi|dudhi|bottle gourd|tomato|tamatar|amla|karel[ae]|bitter gourd|cucumber|'
      r'kheer[ae]|khira|kakdi|spinach|palak|veg|vegetable|mixed veg(?:etable)?)(?: ka)? juices?',
      Macros(protein: 0.8, carbs: 4, fat: 0.2, kcal: 20), servingG: 250, category: FoodCategory.drinks),
  // Fruit juice, per 100 ml; USDA FoodData Central.
  Food('juice', r'(?:(?:fruit|orange|mosambi|sweet lime|pineapple|watermelon|mango|apple|pomegranate|anar|grape|carrot|'
      r'gajar|beetroot|beet|sugarcane|ganne)(?: ka)? )?juices?',
      Macros(protein: 0.3, carbs: 12.1, fat: 0.3, kcal: 51), servingG: 250, category: FoodCategory.drinks),
  // Regular cola, per 100 ml; USDA FoodData Central. Diet cola and soda water are left out.
  Food('soft drink', r'(?:soft|cold|fizzy|aerated) drinks?|(?<!diet |club )(?:colas?|sodas?)(?! water)',
      Macros(protein: 0, carbs: 10.4, fat: 0, kcal: 42), servingG: 250, category: FoodCategory.drinks),
  // Vanilla, per 100 g; USDA FoodData Central. A scoop is half a cup.
  Food('ice cream', r'(?:chocolate |mango |strawberry )?ice ?creams?',
      Macros(protein: 3.5, carbs: 23.6, fat: 11, kcal: 207), servingG: 66, pieceG: 66, category: FoodCategory.snacks),
  // Per 100 g; USDA FoodData Central.
  Food('samosa', r'(?:aloo |potato |veg |vegetable |paneer |chicken |mutton |matar )?samosas?',
      Macros(protein: 5.1, carbs: 33.2, fat: 17.5, kcal: 310), servingG: 75, pieceG: 75, category: FoodCategory.snacks),
  // Batata vada, per 100 g: potato in a gram-flour batter, worked out from
  // USDA FoodData Central boiled potato and chickpea flour with the oil it
  // takes up. The vada in vada pav is one; pav is a food of its own.
  Food('potato vada', r'(?:aloo |potato |batata |sabudana )(?:vadas?|wadas?|vadai)|(?:vadas?|wadas?)(?= (?:pa+vs?|pao)\b)',
      Macros(protein: 5.5, carbs: 26, fat: 9, kcal: 205), servingG: 60, pieceG: 60, category: FoodCategory.snacks),
  // Medu (urad dal) vada, per 100 g; USDA FoodData Central. Dahi vada is a vada and the curd it comes with.
  Food('vada', r'(?:dal |daal |medu )?(?:vadas?|wadas?|vadai)',
      Macros(protein: 12.8, carbs: 33.3, fat: 9.7, kcal: 266), servingG: 50, pieceG: 50, category: FoodCategory.snacks),
  // Instant dhokla, per 100 g; Indian Nutrient Databank.
  Food('dhokla', r'(?:khaman |rava |suji |besan )?dhoklas?|khaman', Macros(protein: 7.7, carbs: 24.1, fat: 9.4, kcal: 207),
      servingG: 120, pieceG: 30, category: FoodCategory.snacks),
  // Per 100 g; USDA FoodData Central.
  Food('ladoo', r'(?:(?:besan|motichoor|boondi|rava|suji|til|coconut|nariyal|atta|gond|dates|khajoor|dry fruits?|peanut|'
      r'oats|makhana)(?: ka| ke| ki)? )?(?:ladd?oos?|laddus?|ladus?)',
      Macros(protein: 6.9, carbs: 46.7, fat: 22.3, kcal: 411), servingG: 40, pieceG: 40, category: FoodCategory.snacks),
  // Methi thepla, per 100 g; Indian Nutrient Databank.
  Food('thepla', r'(?:methi |palak )?theplas?', Macros(protein: 9, carbs: 41.3, fat: 15.9, kcal: 346), servingG: 80,
      pieceG: 40, category: FoodCategory.grains),
  // Fried, per 100 g; USDA FoodData Central. Pani puri, sev puri and bhel puri are snacks of their own.
  Food('puri', r'(?<!paa?ni |sev |dahi |bhel |batata )(?:palak |methi |masala |ajwain )?(?:puris?|pooris?)',
      Macros(protein: 6.8, carbs: 39.2, fat: 24.9, kcal: 409), servingG: 90, pieceG: 30, category: FoodCategory.grains),
  // A soft bread roll, per 100 g; USDA FoodData Central.
  Food('pav', r'paa?vs?|pao', Macros(protein: 9.8, carbs: 50.1, fat: 3.9, kcal: 279), servingG: 40, pieceG: 40,
      category: FoodCategory.grains),
  // Plain, per 100 g; USDA FoodData Central.
  Food('cornflakes', r'corn ?flakes|cereals?', Macros(protein: 6.4, carbs: 79.5, fat: 1.6, kcal: 365), servingG: 30,
      category: FoodCategory.grains),
  // Cooked with milk, per 100 g; Indian Nutrient Databank.
  Food('dalia', r'(?:daliy?a|broken wheat|cracked wheat|lapsi)(?! (?:khich(?:di|ri)|upma)\b)',
      Macros(protein: 5.1, carbs: 23.8, fat: 2.8, kcal: 141), servingG: 200, category: FoodCategory.grains),
  // Plain tea biscuits, per 100 g; USDA FoodData Central.
  Food('biscuits', r'biscuits?|cookies?|rusks?', Macros(protein: 7.1, carbs: 70.5, fat: 10.6, kcal: 406), servingG: 30,
      pieceG: 6, category: FoodCategory.snacks),
  // Salted potato chips, per 100 g; USDA FoodData Central.
  Food('chips', r'(?:(?:potato|aloo|banana|kela|corn) )?(?:chips|wafers|crisps)',
      Macros(protein: 6.4, carbs: 53.8, fat: 34, kcal: 532), servingG: 30, category: FoodCategory.snacks),
  // 70 to 85% cocoa, per 100 g; USDA FoodData Central.
  Food('dark chocolate', r'dark chocolates?(?! (?:whey|protein|oats|cakes?|shakes?|milk|cookies?|biscuits?|brownies?)\b)',
      Macros(protein: 7.8, carbs: 45.9, fat: 42.6, kcal: 598), servingG: 20, pieceG: 10, category: FoodCategory.snacks),
  // Popped in oil, per 100 g; USDA FoodData Central.
  Food('popcorn', r'pop ?corn', Macros(protein: 9, carbs: 57.9, fat: 28, kcal: 498), servingG: 30,
      category: FoodCategory.snacks),
  // Bengal gram flour, per 100 g; IFCT 2017.
  Food('besan', r'(?:besan|gram flour)(?! (?:ka |ke |ki )?(?:ch(?:ee|i)ll?as?|pakor?as?|pakodas?|halwa|barfi|sev)\b)',
      Macros(protein: 21.6, carbs: 46.7, fat: 5.3, kcal: 329), servingG: 40, category: FoodCategory.legumes),
  // Lobia curry, per 100 g; Indian Nutrient Databank.
  Food('lobia', r'lobia|lobhia|chawli|rongi|black[- ]eyed (?:peas|beans)|cow ?peas?',
      Macros(protein: 6.1, carbs: 17.9, fat: 5.6, kcal: 149), servingG: 150, category: FoodCategory.legumes),
  // Raw, per 100 g; IFCT 2017. In palak paneer or a palak paratha it is part of the dish.
  Food('spinach', r'(?:spinach|palak)(?! (?:paneer|parathas?|pakor?as?|pakodas?|ch(?:ee|i)ll?as?)\b)',
      Macros(protein: 2.1, carbs: 2.1, fat: 0.6, kcal: 24), servingG: 100, category: FoodCategory.veg),
  // Boiled, per 100 g; USDA FoodData Central.
  Food('broccoli', r'broccoli', Macros(protein: 2.4, carbs: 7.2, fat: 0.4, kcal: 35), servingG: 100,
      category: FoodCategory.veg),
  // Button mushrooms, fresh, per 100 g; IFCT 2017. On a pizza, burger or sandwich they are part of the dish.
  Food('mushrooms', r'mushrooms?(?! (?:pizzas?|burgers?|sandwich(?:es)?)\b)',
      Macros(protein: 3.7, carbs: 2, fat: 0.4, kcal: 27), servingG: 100, category: FoodCategory.veg),
  // Tender sweet maize, per 100 g; IFCT 2017. A piece is one cob.
  Food('sweet corn', r'(?<!baby )(?:sweet )?corn(?! (?:flour|oil|starch|pizzas?|burgers?|sandwich(?:es)?)\b)|bhutta|bhutte',
      Macros(protein: 4.2, carbs: 16.4, fat: 1.4, kcal: 97), servingG: 100, pieceG: 100, category: FoodCategory.veg),
  // Fresh, per 100 g; IFCT 2017. In matar paneer or matar pulao they are part of the dish.
  Food('green peas', r'(?<!chick |pigeon |split )(?:(?:green |hare |hara |frozen )?peas|matar|mutter)'
      r'(?! (?:paneer|pulao|kachoris?|parathas?)\b)',
      Macros(protein: 7.3, carbs: 11.9, fat: 0.1, kcal: 81), servingG: 100, category: FoodCategory.veg),
  // Orange carrots, raw, per 100 g; IFCT 2017. Gajar halwa and carrot cake are sweets.
  Food('carrot', r'(?:carrots?|gajar)(?! (?:(?:ka |ki |ke )?halwa|cakes?)\b)',
      Macros(protein: 1, carbs: 5.6, fat: 0.5, kcal: 33), servingG: 100, pieceG: 60, category: FoodCategory.veg),
  // Raw, per 100 g; IFCT 2017.
  Food('cucumber', r'(?:cucumbers?|kheera|khira|kakdi)(?! water)', Macros(protein: 0.7, carbs: 3.5, fat: 0.2, kcal: 20),
      servingG: 100, pieceG: 150, category: FoodCategory.veg),
  // Raw, per 100 g; IFCT 2017.
  Food('beetroot', r'beet ?roots?|beets?|chukandar', Macros(protein: 2, carbs: 6.2, fat: 0.1, kcal: 36), servingG: 100,
      pieceG: 100, category: FoodCategory.veg),
  // Soft (processed) dates, per 100 g; IFCT 2017. One is "1 date", or "a
  // date" right after eating it: "ate a date", but "had a date" is not food.
  Food('dates', r'dates|(?<=\b(?:1|(?:ate|eat|eating|eaten) an?) )date|khaj(?:oo|u)rs?',
      Macros(protein: 1.2, carbs: 68, fat: 0.4, kcal: 286), servingG: 30, pieceG: 10, category: FoodCategory.fruit),
  // Golden raisins, per 100 g; IFCT 2017. A raisin is about half a gram, and
  // raisin water stays water.
  Food('raisins', r'(?:raisins?|kishmish|kismis|munakka)(?! (?:ka |ki )?water)',
      Macros(protein: 2.8, carbs: 68.8, fat: 0.4, kcal: 297), servingG: 15, pieceG: 0.45, category: FoodCategory.fruit),
  // Per 100 g; IFCT 2017. A piece is one slice.
  Food('pineapple', r'pineapples?|ananas', Macros(protein: 0.5, carbs: 9.4, fat: 0.2, kcal: 43), servingG: 150, pieceG: 85,
      category: FoodCategory.fruit),
  // Sapota, per 100 g; IFCT 2017.
  Food('chikoo', r'chikoos?|chikus?|chickoos?|sapotas?|sapodillas?', Macros(protein: 0.9, carbs: 13.9, fat: 1.3, kcal: 73),
      servingG: 100, pieceG: 100, category: FoodCategory.fruit),
  // Per 100 g; IFCT 2017.
  Food('pear', r'pears?|nashpati|nashpaati', Macros(protein: 0.4, carbs: 8.1, fat: 0.3, kcal: 38), servingG: 150,
      pieceG: 150, category: FoodCategory.fruit),
  // Per 100 g; IFCT 2017.
  Food('strawberries', r'strawberr(?:y|ies)', Macros(protein: 1, carbs: 3.4, fat: 0.6, kcal: 25), servingG: 150, pieceG: 12,
      category: FoodCategory.fruit),
  // Per 100 g; IFCT 2017. A serving is half of one.
  Food('avocado', r'avocados?', Macros(protein: 3, carbs: 1.8, fat: 13.9, kcal: 144), servingG: 75, pieceG: 150,
      category: FoodCategory.fruit),
  // Dried, per 100 g; USDA FoodData Central. Chia seed water stays water.
  Food('chia seeds', r'chia(?: seeds?)?(?! (?:seeds? |ka |ki )?water)',
      Macros(protein: 16.5, carbs: 42.1, fat: 30.7, kcal: 486), servingG: 10, category: FoodCategory.nuts),
  // Linseeds, per 100 g; IFCT 2017.
  Food('flax seeds', r'(?:flax ?seeds?|flax|linseeds?|alsi)(?! (?:seeds? |ka |ki )?water)',
      Macros(protein: 18.6, carbs: 11, fat: 35.7, kcal: 444), servingG: 10, category: FoodCategory.nuts),
  // Dried kernels, per 100 g; USDA FoodData Central.
  Food('pumpkin seeds', r'pumpkin seeds?|pepitas?', Macros(protein: 30.2, carbs: 10.7, fat: 49.1, kcal: 559), servingG: 15,
      category: FoodCategory.nuts),
  // Per 100 g; IFCT 2017.
  Food('sunflower seeds', r'sunflower seeds?', Macros(protein: 23.5, carbs: 6.9, fat: 51.9, kcal: 586), servingG: 15,
      category: FoodCategory.nuts),
  // White sesame (til), per 100 g; IFCT 2017.
  Food('sesame seeds', r'sesame(?: seeds?)?(?! oil)|til seeds?', Macros(protein: 21.7, carbs: 10.8, fat: 43.1, kcal: 520),
      servingG: 10, category: FoodCategory.nuts),
  // Coconut chutney, the usual one with idli and dosa, per 100 g: worked out
  // from USDA FoodData Central fresh coconut and roasted chana dal ground
  // with water, and a little oil for the tempering. Other chutneys are
  // read as this one.
  Food('chutney', r'(?:(?:coconut|nariyal|green|hari|mint|pudina|coriander|dhaniya|tomato|peanut|onion) )?chutneys?',
      Macros(protein: 4, carbs: 13, fat: 19, kcal: 230), servingG: 40, category: FoodCategory.dishes),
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
    return '${grams.round()} ${food.liquid ? 'ml' : 'g'} ${food.name}';
  }
}

class MealEstimate {
  const MealEstimate(this.parts, {required this.complete, this.unknown = const []});

  final List<EstimatePart> parts;

  /// False when part of the text was not recognised.
  final bool complete;

  /// The words that were not recognised, one entry for each part of the
  /// text, without the amount: "kimchi" from "paneer and 2 bowls of kimchi".
  final List<String> unknown;

  Macros get total => parts.fold(Macros.zero, (sum, p) => sum + p.macros);
  int get proteinG => total.protein.round();

  /// Carbs, fat and calories, rounded; null when a food in the meal leaves
  /// that value unknown.
  int? get carbsG => parts.every((p) => p.food.knowsCarbs) ? total.carbs.round() : null;
  int? get fatG => parts.every((p) => p.food.knowsFat) ? total.fat.round() : null;
  int? get kcal => parts.every((p) => p.food.knowsKcal) ? total.kcal.round() : null;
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

/// The built-in foods, each with what to look for, in the order they claim
/// words. Masters puts your foods in front of these (FoodBook in
/// food_book.dart).
final builtInMatchers = <(RegExp, Food)>[for (final f in foods) (RegExp('\\b(?:${f.pattern})\\b'), f)];

/// [builtInMatchers]' own patterns, to tell them from the names you wrote.
final _builtInRes = Set<RegExp>.identity()..addAll([for (final (re, _) in builtInMatchers) re]);

/// The foods [matchers] find in [text], with where each starts and ends, in
/// the order they come in [text]. Every match is found first, and one that
/// lies inside a longer match of another food gives way to it: "aloo" in
/// "aloo samosa" is the samosa's, "orange" in "orange juice" the juice's.
/// The rest claim their words in the order of [matchers], so of two that
/// overlap the one first in the list wins and the other skips them. The
/// vegetables, which take any word before "sabzi", never take a food that
/// way ("aloo sabzi" is potato), and a match that gave way still counts
/// where the longer one could not claim its words.
List<(int, int, Food)> claimFoods(String text, List<(RegExp, Food)> matchers) {
  final all = [
    for (final (re, food) in matchers)
      for (final m in re.allMatches(text)) (m.start, m.end, food),
  ];
  bool inLonger((int, int, Food) a) => all.any((b) =>
      !identical(b.$3, a.$3) &&
      b.$3.pattern != _anyVegetables &&
      b.$1 <= a.$1 &&
      a.$2 <= b.$2 &&
      b.$2 - b.$1 > a.$2 - a.$1);
  final gaveWay = [for (final a in all) inLonger(a)];
  final found = <(int, int, Food)>[];
  for (final second in [false, true]) {
    for (final (i, a) in all.indexed) {
      if (gaveWay[i] != second || found.any((f) => a.$1 < f.$2 && a.$2 > f.$1)) continue;
      found.add(a);
    }
  }
  // "Roti sabzi" and "dal sabzi" are two dishes: when a bread or a dal took
  // the word before "sabzi", the vegetables still take "sabzi" itself.
  for (final a in all) {
    if (a.$3.pattern != _anyVegetables || found.contains(a)) continue;
    final word = a.$1 + text.substring(a.$1, a.$2).lastIndexOf(' ') + 1;
    if (word <= a.$1) continue;
    final before = [for (final f in found) if (f.$1 < word && f.$2 > a.$1) f];
    if (before.isEmpty ||
        before.any((f) =>
            !(f.$3.category == FoodCategory.grains || const {'dal', 'sambar'}.contains(f.$3.name)) || f.$2 > word)) {
      continue;
    }
    if (found.any((f) => word < f.$2 && a.$2 > f.$1)) continue;
    found.add((word, a.$2, a.$3));
  }
  return found..sort((a, b) => a.$1.compareTo(b.$1));
}

final _before = RegExp('$_qty\\s*(?:$_unit\\b)?\\.?\\s*(?:of\\s+)?(?:[a-z-]+\\s+){0,3}\$');
final _after = RegExp('^\\s*(?:[a-z-]+\\s+){0,2}[-:(]?\\s*(?:x\\s*)?$_qty\\s*$_unit\\b');
final _split = RegExp(r',|;|\+|&|\band\b|\bwith\b|\bplus\b|\bn\b');

/// An amount at the start or the end of some words: "2 bowls of", "200 g".
final _leadingAmount = RegExp('^$_qty\\s*(?:$_unit\\b)?\\.?\\s*(?:of\\s+)?');
final _trailingAmount = RegExp('\\s*[-:(]?\\s*(?:x\\s*)?$_qty\\s*(?:$_unit\\b)?\\.?\\)?\$');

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

/// [text] as the estimator reads it, and as your own food names are put
/// before they are looked for: lower case, single spaces, "½" as "1/2".
String typedFoodText(String text) =>
    text.toLowerCase().replaceAll('½', ' 1/2').replaceAll(RegExp(r'\s+'), ' ').trim();

/// [words] without an amount before or after them: "2 bowls of kimchi" and
/// "kimchi 200 g" are both "kimchi".
String withoutAmount(String words) =>
    words.trim().replaceFirst(_leadingAmount, '').replaceFirst(_trailingAmount, '').trim();

/// Finds the foods in [text] and adds them up, or returns null when none is
/// recognised. "3 eggs and 2 slices whole wheat toast" → 3× egg + 2× toast.
/// [matchers] are the foods to look for, in the order they claim words:
/// the built-in list unless given (FoodBook.typed puts yours first).
MealEstimate? estimateMeal(String text, {List<(RegExp, Food)>? matchers}) {
  final (parts, unknown) = _read(text, matchers ?? builtInMatchers);
  return parts.isEmpty ? null : MealEstimate(parts, complete: unknown.isEmpty, unknown: unknown);
}

/// The words in [text] that no food in [matchers] recognises, one entry
/// for each part of the text, without amounts: "kimchi and 2 gimbap" gives
/// "kimchi" and "gimbap".
List<String> unknownFoods(String text, {List<(RegExp, Food)>? matchers}) => _read(text, matchers ?? builtInMatchers).$2;

(List<EstimatePart>, List<String>) _read(String text, List<(RegExp, Food)> matchers) {
  var lower = text.toLowerCase().replaceAll('½', ' 1/2').replaceAll(RegExp(r'\s+'), ' ');
  // Your foods with "and", "with" or "&" in their names ("mac n cheese")
  // stay whole while the text is split into its parts.
  final kept = <String>[];
  for (final (re, _) in matchers) {
    if (_builtInRes.contains(re)) continue;
    lower = lower.replaceAllMapped(re, (m) {
      if (!_split.hasMatch(m[0]!)) return m[0]!;
      kept.add(m[0]!);
      return '§${kept.length - 1}§';
    });
  }
  final parts = <EstimatePart>[];
  final unknown = <String>[];
  for (final segment in lower.split(_split)) {
    final seg = segment.replaceAllMapped(RegExp(r'§(\d+)§'), (m) => kept[int.parse(m[1]!)]).trim();
    if (seg.isEmpty) continue;
    // Each food claims its words (see [claimFoods]).
    final found = claimFoods(seg, matchers);
    if (found.isEmpty) {
      // Words like "homemade" or "masala" alone are fine; anything with letters counts as unknown food.
      if (RegExp(r'[a-z]{3,}').hasMatch(seg)) {
        final words = withoutAmount(seg);
        unknown.add(words.isEmpty ? seg : words);
      }
      continue;
    }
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
  return (parts, unknown);
}
