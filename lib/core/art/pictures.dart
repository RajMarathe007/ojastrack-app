/// Which bundled picture goes with a food, an activity, a prep track or a
/// workout. The resolvers read plain words, Hindi food names included, and
/// return a key from the emoji catalog (emoji_catalog.dart). A food or a
/// workout with nothing that fits gets null, so the caller keeps its icon;
/// activities and tracks always get a picture.
library;

import '../../domain/exercise_library.dart';
import '../../domain/food_book.dart';
import '../../domain/food_estimate.dart';
import '../../domain/schedule_types.dart';
import '../../domain/training_types.dart';

// ---- Foods ----

/// Each food the meal estimator knows (by its name in [foods], lower case)
/// with the closest honest picture: roti, naan and dosa are flatbreads, dal
/// is a curry, sambar and khichdi a pot of stew, dhokla a sponge cake and
/// seeds a seedling.
const _foodNamePictures = <String, String>{
  'black coffee or tea': 'hot_drink',
  'egg white': 'egg',
  'egg': 'egg',
  'omelette': 'fried_egg',
  'whey': 'cold_drink',
  'protein bar': 'chocolate',
  'biryani': 'shallow_pan',
  'chicken curry': 'curry',
  'chicken breast': 'chicken',
  'sandwich': 'sandwich',
  'burger': 'burger',
  'pizza': 'pizza',
  'chicken': 'chicken',
  'fish': 'fish',
  'prawns': 'shrimp',
  'mutton': 'meat',
  'beef': 'steak',
  'paneer': 'cheese',
  'tofu': 'beans',
  'soya chunks': 'beans',
  'greek yogurt': 'bowl',
  'plant milk': 'milk',
  'soy milk': 'milk',
  'buttermilk': 'milk',
  'lassi': 'milk',
  'curd': 'bowl',
  'milk': 'milk',
  'cheese': 'cheese',
  'peanut butter': 'peanuts',
  'peanuts': 'peanuts',
  'almonds': 'nuts',
  'nuts': 'nuts',
  'sprouts': 'seedling',
  'chana': 'beans',
  'rajma': 'beans',
  'sambar': 'stew',
  'dal': 'curry',
  'sattu': 'cold_drink',
  'hummus': 'bowl',
  'chutney': 'bowl',
  'chilla': 'flatbread',
  'paratha': 'flatbread',
  'naan': 'flatbread',
  'roti': 'flatbread',
  'toast': 'bread',
  'idli': 'rice',
  'dosa': 'flatbread',
  'upma': 'bowl',
  'poha': 'rice',
  'khichdi': 'stew',
  'oats': 'bowl',
  'quinoa': 'bowl',
  'rice': 'rice',
  'pasta': 'spaghetti',
  'sweet potato': 'sweet_potato',
  'potato': 'potato',
  'makhana': 'popcorn',
  'banana': 'banana',
  'apple': 'apple',
  'fruit': 'grapes',
  'milk tea': 'hot_drink',
  'coffee': 'hot_drink',
  'ghee or oil': 'butter',
  'vegetables': 'broccoli',
  'cottage cheese': 'cheese',
  'casein': 'cold_drink',
  'juice': 'juice',
  'vegetable juice': 'juice',
  'soft drink': 'cold_drink',
  'ice cream': 'ice_cream',
  'samosa': 'dumpling',
  'potato vada': 'falafel',
  'vada': 'falafel',
  'dhokla': 'cake',
  'ladoo': 'candy',
  'thepla': 'flatbread',
  'puri': 'flatbread',
  'pav': 'bread',
  'cornflakes': 'bowl',
  'dalia': 'bowl',
  'biscuits': 'cookie',
  'chips': 'fries',
  'dark chocolate': 'chocolate',
  'popcorn': 'popcorn',
  'besan': 'beans',
  'lobia': 'beans',
  'spinach': 'leafy_greens',
  'broccoli': 'broccoli',
  'mushrooms': 'mushroom',
  'sweet corn': 'corn',
  'green peas': 'pea_pod',
  'carrot': 'carrot',
  'cucumber': 'cucumber',
  'beetroot': 'broccoli',
  'dates': 'grapes',
  'raisins': 'grapes',
  'pineapple': 'pineapple',
  'chikoo': 'grapes',
  'pear': 'pear',
  'strawberries': 'strawberry',
  'avocado': 'avocado',
  'chia seeds': 'seedling',
  'flax seeds': 'seedling',
  'pumpkin seeds': 'seedling',
  'sunflower seeds': 'seedling',
  'sesame seeds': 'seedling',
};

/// Dishes and drinks named by more than one word, read before the foods
/// inside them: egg fried rice is rice, chicken salad a salad, gajar halwa
/// a pudding, cold coffee a cold drink. Most take any word in front.
const _dishWords = <(String, String)>[
  (r'(?:[a-z]+ )?biri?yani', 'shallow_pan'),
  (r'(?:green|herbal|matcha|jasmine|chamomile|tulsi|mint) tea|matcha', 'green_tea'),
  (r'(?:lemon|ginger|adrak|elaichi|honey|cutting) (?:tea|chai)', 'hot_drink'),
  (r'cold coffee|iced (?:coffee|tea|latte)|frappes?|frappuccinos?', 'cold_drink'),
  (r'(?:[a-z]+ )?(?:milk ?)?shakes?|smoothies?', 'cold_drink'),
  (r'coconut water|nariyal pani|tender coconut', 'coconut'),
  (r'(?:[a-z]+ )?juices?|nimbu pani|shikanji|sharbat|sherbet|lemonade|jaljeera', 'juice'),
  (r'ice ?creams?|kulfi|gelato|sundaes?|frozen yog(?:h)?urt', 'ice_cream'),
  (r'pan ?cakes?|waffles?|crepes?|hot ?cakes?', 'pancakes'),
  (r'(?:[a-z]+ )?(?:cakes?|cupcakes?|cheesecakes?|pastr(?:y|ies)|brownies?|muffins?|doughnuts?|donuts?)', 'cake'),
  (r'(?:[a-z]+ )?(?:puddings?|kheer|payasam|custard|halwa|phirni|mousse|shrikhand|rabri)', 'pudding'),
  (r'(?:[a-z]+ )?(?:noodles?|ramen|maggi|chow ?mein|hakka|udon|soba)', 'noodles'),
  (r'(?:[a-z]+ ){0,2}salads?', 'salad'),
  (r'(?:[a-z]+ ){0,2}soups?|broth|rasam|shorba', 'stew'),
  (r'(?:[a-z]+ )?(?:momos?|dumplings?|dim ?sums?|gyozas?|samosas?|kachoris?|ravioli|modaks?)', 'dumpling'),
  (r'(?:[a-z]+ )?(?:wraps?|rolls?|frank(?:ie|y)s?|burritos?|tacos?|shawarmas?|quesadillas?)', 'burrito'),
  (r'(?:french )?fries|chips|wafers|nachos|crisps', 'fries'),
  (r'olive oil|olives?', 'olive'),
  (r'(?:[a-z]+ ){0,2}pizzas?', 'pizza'),
  (r'(?:[a-z]+ )?burgers?', 'burger'),
  (r'(?:[a-z]+ ){0,2}sandwich(?:es)?', 'sandwich'),
  (r'(?:[a-z]+ )?omelet(?:te)?s?', 'fried_egg'),
  (r'(?:[a-z]+ )?(?:curry|curries|gravy|korma|kadhi)', 'curry'),
  (r'(?:[a-z]+ )?(?:parathas?|parottas?|theplas?|naans?|rotis?|chapatt?is?|phulkas?|fulkas?|kulchas?)', 'flatbread'),
  (r'(?:[a-z]+ )?(?:dosas?|dosai|uttapams?|uthappams?)', 'flatbread'),
  (r'(?:[a-z]+ )?ch(?:ee|i)ll?as?', 'flatbread'),
  (r'(?:[a-z]+ )?(?:upma|uppit)', 'bowl'),
  (r'(?:[a-z]+ )?(?:poha|pohe)', 'rice'),
  (r'(?:[a-z]+ )?idl(?:i|y|ies|is)', 'rice'),
  (r'(?:[a-z]+ )?khich(?:di|ri)', 'stew'),
  (r'(?:[a-z]+ )?raitas?', 'bowl'),
  (r'(?:[a-z]+ )?(?:lassi|chaa?s|chaach|chhach|buttermilk)', 'milk'),
  (r'(?:(?:[a-z]+ )?fried|lemon|tomato|curd|coconut|tamarind|ghee|jeera|veg|egg|mushroom|schezwan|garlic) rice'
      r'|rice bowls?|(?:[a-z]+ )?(?:pulao|pilaf)', 'rice'),
];

/// Foods the estimator does not count but a meal name may hold: sweets,
/// drinks, more meat and seafood, breads, fruit and vegetables.
const _moreFoods = <(String, String)>[
  (r'(?:[a-z]+ )?(?:laddoos?|ladoos?|laddus?|barfis?|burfis?|jalebis?|gulab jamuns?|rasgullas?|rasmalai|pedas?)', 'candy'),
  (r'mithai|sweets|candy|candies|toffees?|lollipops?', 'candy'),
  (r'chocolates?|cocoa|nutella', 'chocolate'),
  (r'cookies?|biscuits?|rusks?|crackers?|oreos?', 'cookie'),
  (r'popcorn', 'popcorn'),
  (r'cereal|corn ?flakes|granola|daliya|dalia', 'bowl'),
  (r'(?:cold|soft) drinks?|sodas?|colas?|cokes?|pepsi|sprite|fanta|thums up|limca|energy drinks?', 'cold_drink'),
  (r'beers?|lager', 'beer'),
  (r'wines?', 'wine'),
  (r'(?:seekh |shami |galouti )?kebabs?|kababs?|keema|kheema|meatballs?|sausages?|ham|bacon|salami|pepperoni|pork|ribs',
      'meat'),
  (r'turkey|duck|wings?|drumsticks?|nuggets?', 'chicken'),
  (r'crabs?|lobsters?|squid|calamari|oysters?|mussels?|clams?', 'shrimp'),
  (r'pakoras?|pakodas?|bhajj?iyas?|vadas?|wadas?|falafels?|cutlets?|tikkis?|bondas?', 'falafel'),
  (r'thalis?|tiffins?|lunch ?box(?:es)?|dabbas?|bento|meal box(?:es)?', 'bento'),
  (r'kulchas?|bhaturas?|bhature|puris?|pooris?|appams?|bhakri|rumali', 'flatbread'),
  (r'pav|buns?|bagels?|croissants?|baguettes?', 'bread'),
  (r'oranges?|santra|mosambi|sweet limes?|tangerines?|clementines?|mandarins?', 'orange'),
  (r'lemons?|limes?|nimbu', 'lemon'),
  (r'mangoe?s?|aamras', 'mango'),
  (r'grapes?|raisins?|kishmish', 'grapes'),
  (r'strawberr(?:y|ies)', 'strawberry'),
  (r'blueberr(?:y|ies)|berries|blackberr(?:y|ies)|raspberr(?:y|ies)', 'blueberries'),
  (r'watermelons?|tarbooz|tarbuj', 'watermelon'),
  (r'(?:musk ?)?melons?|kharbuja|cantaloupes?', 'melon'),
  (r'pineapples?|ananas', 'pineapple'),
  (r'cherr(?:y|ies)', 'cherries'),
  (r'kiwis?', 'kiwi'),
  (r'coconuts?|nariyal', 'coconut'),
  (r'pears?|nashpati', 'pear'),
  (r'avocados?', 'avocado'),
  (r'broccoli', 'broccoli'),
  (r'carrots?|gajar', 'carrot'),
  (r'tomato(?:es)?|tamatar', 'tomato'),
  (r'cucumbers?|kheera|kakdi', 'cucumber'),
  (r'(?:sweet )?corn|bhutta|makka', 'corn'),
  (r'spinach|palak|methi|lettuce|kale|cabbage|greens|saag|sarson', 'leafy_greens'),
  (r'eggplants?|brinjals?|baingan|aubergines?', 'eggplant'),
  (r'shimla mirch|capsicums?|bell peppers?|peppers?', 'bell_pepper'),
  (r'chill?(?:i|ies|y)|mirchi|jalapenos?', 'chili'),
  (r'onions?|pyaa?z', 'onion'),
  (r'garlic|lahsun|lehsun', 'garlic'),
  (r'mushrooms?', 'mushroom'),
  (r'(?:green )?peas|matar|mutter', 'pea_pod'),
  (r'(?:green |french |black |baked )?beans|lobia|chawli', 'beans'),
];

/// Fruit and vegetables with no picture of their own get a general one.
/// "Veg" in front of a dish ("veg pulao") names the dish, not vegetables.
const _generalFoods = <(String, String)>[
  (r'fruits?|papayas?|guavas?|pomegranates?|anar|amrood|chikoo|chiku|sapota|lychees?|litchis?|figs?|anjeer|dates'
      r'|khajoor|jamun|plums?|peach(?:es)?|apricots?|dragon ?fruit', 'grapes'),
  (r'sabzi|sabji|subzi|bhaji|veg(?:gie|etable)?s?(?! +[a-z])|okra|bhindi|gobi|cauliflower|beetroots?|radish|mooli'
      r'|pumpkins?|zucchini|gourd|lauki|tinda|karela', 'broccoli'),
];

/// Words that only say it was a meal, for a name with no food in it.
const _mealWords = <(String, String)>[
  (r'breakfast|brunch|lunch|dinner|supper|snacks?|meals?|food|khana|dish', 'plate'),
];

List<(RegExp, String)> _compile(List<(String, String)> rules, {bool wholeWords = true}) => [
      for (final (pattern, picture) in rules)
        (RegExp(wholeWords ? '\\b(?:$pattern)\\b' : '\\b(?:$pattern)'), picture),
    ];

final _dishRules = _compile(_dishWords);
final _moreRules = _compile(_moreFoods);
final _generalRules = _compile(_generalFoods);

/// Most specific first, like the estimator's own table: a rule claims its
/// words, and later rules skip words already claimed. Your foods, and the
/// other names you gave built-in foods, come first. Built-in foods keep
/// their place, with a picture you chose for one taking over its own;
/// "fruit" and "vegetables" get a rule only when you chose a picture for
/// them, just before the general rules, so particular fruit and vegetables
/// keep their own pictures.
List<(RegExp, String)> _foodRulesOf(FoodBook book) {
  String? pictureOf(FoodEntry e) => e.picture ?? _foodNamePictures[e.name.toLowerCase()];
  final builtIn = book.entries.where((e) => e.isBuiltin).toList();
  bool general(FoodEntry e) => e.name == 'fruit' || e.name == 'vegetables';
  return [
    for (final (re, food) in book.yourMatchers(typedFoodText))
      if (book.entryOf(food) case final e?)
        if (pictureOf(e) case final picture?) (re, picture),
    ..._dishRules,
    for (final (i, e) in builtIn.indexed)
      if (!general(e))
        if (pictureOf(e) case final picture?) (builtInMatchers[i].$1, picture),
    ..._moreRules,
    for (final (i, e) in builtIn.indexed)
      if (general(e) && e.picture != null) (builtInMatchers[i].$1, e.picture!),
    ..._generalRules,
  ];
}

/// The rules for each book of foods asked about.
final _foodRulesFor = Expando<List<(RegExp, String)>>();
final _mealRules = _compile(_mealWords);
final _separators = RegExp(r',|;|\+|&|/|\band\b|\bwith\b|\bplus\b|\bor\b|\bn\b');

/// The first food named in [text], as rules claim their words: in "tomato
/// rice" the rice rule claims both words, so the tomato is not seen.
String? _firstNamed(String text, List<(RegExp, String)> rules) {
  final claims = <(int, int, String)>[];
  for (final (re, picture) in rules) {
    for (final m in re.allMatches(text)) {
      if (claims.any((c) => m.start < c.$2 && m.end > c.$1)) continue;
      claims.add((m.start, m.end, picture));
    }
  }
  if (claims.isEmpty) return null;
  return claims.reduce((a, b) => b.$1 < a.$1 ? b : a).$3;
}

/// The newest book of foods asked about, so answers from older ones go.
var _newestBook = 0;

/// A picture for a food or a meal: a food's name from the estimator
/// ("roti"), or what you typed ("2 rotis with dal"), whose first food
/// sets the picture. Null when no food in it has a picture. With [foods]
/// (from Masters), a picture you chose for a food comes first, and your own
/// foods are known by their names.
String? foodPicture(String name, {FoodBook? foods}) {
  final text = name.toLowerCase().replaceAll('½', ' 1/2').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty) return null;
  final book = foods ?? FoodBook.builtIn;
  if (book.version > _newestBook) {
    // Your foods changed: what was worked out with the older ones goes.
    _newestBook = book.version;
    final kept = 'f${FoodBook.builtIn.version}:';
    _answers.removeWhere((key, _) => key.startsWith('f') && !key.startsWith(kept));
  }
  return _remember('f${book.version}:$text', () {
    final exact = book.named(text);
    if (exact != null) {
      final picture = exact.picture ?? _foodNamePictures[exact.name.toLowerCase()];
      if (picture != null) return picture;
    }
    final rules = _foodRulesFor[book] ??= _foodRulesOf(book);
    for (final part in text.split(_separators)) {
      final picture = _firstNamed(part.trim(), rules);
      if (picture != null) return picture;
    }
    return _firstNamed(text, _mealRules);
  });
}

// ---- Activities ----

/// Words in an activity's title, in order: the first that matches wins.
/// What you do (call, cook, read, walk) comes before when or with whom
/// (lunch, family), so "Walk after dinner" is a walk and "Call mom" a call.
const _activityWords = <(String, String)>[
  (r'deep work|focus', 'bullseye'),
  // Work meetings named like a run: "Sprint planning" is not a sprint.
  (r'sprint (?:planning|review|retro|demo)|retrospective', 'people'),
  (r'protein shake|whey|shake|smoothie', 'cold_drink'),
  (r'(?:pre|post)[- ]?(?:workout|gym) (?:meal|snack|food)', 'plate'),
  (r'meal prep|cook|bake\b|baking', 'chef'),
  (r'coffee|tea\b|chai\b', 'hot_drink'),
  (r'walk the dog|dogs?\b|pupp', 'dog'),
  (r'cats?\b|kitten', 'cat'),
  (r'plants?\b(?![- ]based)|garden', 'potted_plant'),
  (r'wake|morning routine|rise and', 'sunrise'),
  (r'alarm|remind', 'alarm_clock'),
  (r'doctor|dentist|clinic|hospital|check-?up|therapy|physio', 'stethoscope'),
  (r'shower|bath(?!room)', 'shower'),
  (r'brush(?! up)|teeth|floss', 'toothbrush'),
  (r'skin ?care|lotion|sunscreen|moisturi|face ?wash|groom', 'lotion'),
  (r'medic|meds\b|vitamin|supplement|tablet|pills?\b|insulin', 'pill'),
  (r'errand|shop|grocer|market(?!ing)|mall\b', 'shopping_cart'),
  (r'yoga', 'yoga'),
  (r'stretch|mobility|warm ?up|cool ?down', 'cartwheel'),
  (r'meditat|breath|mindful|pranayam', 'yoga'),
  (r'puja|pooja|aarti|arti\b|diya|temple', 'diya'),
  (r'pray|namaz|salah\b|church|gurudwara|bhajan|chant', 'folded_hands'),
  (r'hike|hiking|trek', 'hiking_boot'),
  (r'cricket', 'cricket'),
  (r'football|soccer|futsal', 'football'),
  (r'badminton', 'badminton'),
  (r'basketball', 'basketball'),
  (r'table tennis|ping ?pong', 'table_tennis'),
  (r'tennis|squash\b|padel|pickleball', 'tennis'),
  (r'volleyball', 'volleyball'),
  (r'boxing|kickbox|sparring', 'boxing_glove'),
  (r'martial|karate|judo|taekwondo|mma\b|jiu|kung ?fu', 'martial_arts'),
  (r'climb|boulder', 'climbing'),
  (r'swim', 'swimming'),
  (r'cycl|bike|biking|spin\b', 'cycling'),
  (r'rowing', 'rowing'),
  (r'danc|zumba', 'dancing'),
  (r'hiit|interval|tabata|circuit', 'stopwatch'),
  (r'run\b|running|jog|sprint|marathon|cardio', 'running'),
  // A walk before a distance: "Walk 10k steps" is a walk, "5k" alone a run.
  (r'walk(?!through)|steps\b|stroll', 'walking'),
  (r'5k\b|10k\b', 'running'),
  (r'gym|work ?out|push\b|pull\b|legs?\b|chest\b|strength|lift|weights|training|abs\b|core\b', 'lifting'),
  (r'guitar', 'guitar'),
  (r'music|piano|sing\b|singing|violin|flute|drums|tabla', 'music'),
  (r'podcast|audiobook|listen', 'headphones'),
  (r'dsa\b|leetcode|algorithm', 'puzzle'),
  (r'interview', 'handshake'),
  (r'read\b|reading|reads\b|books?\b', 'open_book'),
  (r'class|course|lecture|exam|tuition|school|college', 'graduation_cap'),
  (r'code|coding|program|side project|hackathon|debug', 'coder'),
  (r'study|learn|revis|homework|prep\b|practi', 'books'),
  (r'call\b|calls\b|phone', 'phone'),
  (r'e-?mails?|inbox', 'email'),
  (r'meeting|stand-?up|sync\b|1:1|one on one|client', 'people'),
  (r'bus\b', 'bus'),
  (r'metro|subway|local train', 'metro'),
  (r'flight|airport|fly\b|travel|trip\b|vacation|holiday', 'airplane'),
  (r'commute|drive|driving|cab\b|uber', 'car'),
  (r'office|jobs?\b|shift\b|business', 'briefcase'),
  (r'work', 'laptop'),
  (r'journal|diary|gratitude', 'journal'),
  (r'writ|blog|essay', 'writing_hand'),
  (r'plan\b|planning|review|schedule|agenda', 'calendar'),
  (r'notes\b|to-?do|list\b', 'memo'),
  (r'puzzle|chess|sudoku|crossword|board games?', 'puzzle'),
  (r'wind down|relax|unwind|rest\b|chill', 'moon'),
  (r'sleep|bed(?!room)|lights out|nap\b', 'sleeping'),
  (r'breakfast|brunch', 'fried_egg'),
  (r'lunch', 'bento'),
  (r'dinner|supper', 'plate'),
  (r'snack', 'peanuts'),
  (r'family|kids\b|parents|mom\b|mum\b|dad\b|mother|father|grandparents', 'family'),
  (r'friends?\b|hang ?out|date\b|social', 'friends'),
  (r'clean|chores|tidy|dishes|sweep|mop\b|vacuum|declutter', 'broom'),
  (r'laundry|ironing', 'basket'),
  (r'tv\b|movie|film|netflix|series|youtube|anime', 'tv'),
  (r'gaming|video games?|games?\b|playstation|xbox', 'video_game'),
  (r'birthday', 'birthday_cake'),
  (r'party|celebrat|festival|wedding', 'party'),
  (r'budget|financ|money|bills?\b|pay\b|rent\b|invest|tax\b|taxes|bank', 'money_bag'),
  (r'sun\b|sunlight|outside|outdoors|fresh air', 'sun'),
  (r'water|hydrat|drink', 'droplet'),
  (r'goal|target|habit', 'bullseye'),
  (r'eat|meal|food|khana', 'plate'),
];

/// The icon keys an activity can store (activityIcons in today_models.dart)
/// with their pictures, for titles that say nothing a rule knows.
const _activityIconPictures = <String, String>{
  'wake': 'sunrise',
  'sun': 'sun',
  'stretch': 'cartwheel',
  'yoga': 'yoga',
  'walk': 'walking',
  'run': 'running',
  'gym': 'lifting',
  'meal': 'plate',
  'coffee': 'hot_drink',
  'cook': 'chef',
  'water': 'droplet',
  'read': 'open_book',
  'work': 'laptop',
  'focus': 'bullseye',
  'study': 'books',
  'meditate': 'yoga',
  'journal': 'journal',
  'music': 'music',
  'meds': 'pill',
  'shower': 'shower',
  'family': 'family',
  'call': 'phone',
  'clean': 'broom',
  'commute': 'car',
  'winddown': 'moon',
  'sleep': 'sleeping',
  'alarm': 'alarm_clock',
};

/// The picture for an activity with nothing more specific.
String categoryPicture(KCategory category) => switch (category) {
      KCategory.routine => 'sparkles',
      KCategory.focus => 'bullseye',
      KCategory.meal => 'plate',
      KCategory.water => 'droplet',
      KCategory.workout => 'lifting',
    };

final _activityRules = _compile(_activityWords, wholeWords: false);

/// A picture for an activity in Today and Plan: from words in its [title]
/// ("Morning walk" is a walk), then from the icon picked in its editor
/// ([iconKey]), then the [category]'s own.
String activityPicture(String title, KCategory category, {String? iconKey}) => _remember(
      'a:${category.name}:$iconKey:${title.toLowerCase()}',
      () => _firstMatch(title, _activityRules) ?? _activityIconPictures[iconKey] ?? categoryPicture(category),
    )!;

// ---- Prep tracks ----

/// Words in a track's name, in order: topics before languages, so "DSA in
/// Go" is a puzzle and "Go backend" the gopher's stand-in, a hamster.
const _trackWords = <(String, String)>[
  (r'dsa\b|algorithm|data structure|leetcode|coding (?:round|interview|practice)|problem solving|competitive', 'puzzle'),
  (r'system design|architecture|design', 'construction'),
  (r'postgres', 'elephant'),
  (r'sql|database|dbms?\b|mysql|sqlite|mongo|nosql|dynamo', 'file_cabinet'),
  (r'docker|kubernetes|k8s\b|container|helm\b', 'whale'),
  (r'kafka|redis|cach(?:e|ing)|queue|stream|rabbit|pub ?sub|event', 'lightning'),
  (r'grpc|rpc\b|microservice|protobuf|service mesh', 'bricks'),
  (r'network|tcp\b|udp\b|dns\b|ip\b|socket|protocol', 'antenna'),
  (r'http|web\b|websites?|internet|browser|front ?end|html|css\b|javascript|typescript|react\b|node', 'globe'),
  (r'behavio|soft skill|star (?:method|stories|answers)|communication|public speaking|presentation|spoken', 'speaking'),
  (r'resume|cv\b|portfolio|cover letter', 'document'),
  (r'interview|mock|offer|negotiat|hiring|job\b|jobs\b|career', 'handshake'),
  (r'english|grammar|vocabulary|ielts|toefl|spelling', 'abc'),
  (r'writing|blog', 'writing_hand'),
  (r'math|calculus|algebra|statistic|probability|aptitude|quant|geometry', 'abacus'),
  (r'machine learning|deep learning|neural|data science|ml\b|android', 'robot'),
  (r'python', 'snake'),
  (r'rust\b', 'crab'),
  (r'linux|unix|shell\b|bash\b|terminal|command line', 'penguin'),
  (r'aws\b|azure|gcp\b|cloud|serverless', 'cloud'),
  (r'security|secure|auth\b|authentication|authorization|crypto|oauth|jwt\b|encrypt|hacking', 'lock'),
  (r'flutter|dart\b|swift\b|ios\b', 'bird'),
  (r'java\b|jvm\b|spring boot|kotlin', 'hot_drink'),
  (r'operating system|os\b|compiler|devops|ci ?/ ?cd|git\b|tooling', 'gear'),
  (r'brain|memory|psychology|neuro', 'brain'),
  (r'notes\b|revision|cheat ?sheet|flash ?cards?', 'memo'),
  (r'go\b|golang|gopher', 'hamster'),
  (r'exam|degree|university|college|course|certif|semester', 'graduation_cap'),
  (r'coding|programming|code\b|computer science|cs\b|developer|software|back ?end', 'coder'),
];

/// The icon keys of the bundled track templates (prep_library.dart).
const _trackIconPictures = <String, String>{
  'go': 'hamster',
  'dsa': 'puzzle',
  'sql': 'file_cabinet',
  'design': 'construction',
  'docker': 'whale',
  'kafka': 'lightning',
  'grpc': 'bricks',
  'talk': 'speaking',
  'study': 'books',
};

/// A track that names nothing a rule knows is a book.
const defaultTrackPicture = 'open_book';

final _trackRules = _compile(_trackWords, wholeWords: false);

/// A picture for a prep track in Prep, from its name, then its template's
/// icon ([iconKey]), else a book.
String trackPicture(String trackName, {String? iconKey}) => _remember(
      't:$iconKey:${trackName.toLowerCase()}',
      () => _firstMatch(trackName, _trackRules) ?? _trackIconPictures[iconKey] ?? defaultTrackPicture,
    )!;

// ---- Workouts ----

/// What a workout is mostly about, each with its own default picture: for a
/// workout or exercise whose name says nothing more.
enum WorkoutKind {
  strength('lifting'),
  cardio('running'),
  mobility('cartwheel'),
  sport('medal');

  const WorkoutKind(this.picture);

  /// The picture for a workout of this kind.
  final String picture;
}

const _strength = WorkoutKind.strength,
    _cardio = WorkoutKind.cardio,
    _mobility = WorkoutKind.mobility,
    _sport = WorkoutKind.sport;

/// Words in a workout's or an exercise's name, in order, with their kind.
/// Moves named like something else come first (a "Farmer's walk" is a
/// carry, "Mountain climbers" are not climbing), then sports and cardio, so
/// a "Rowing machine" is not a barbell row.
const _workoutWords = <(String, String, WorkoutKind)>[
  (r'farmer|carry|kettlebell|clean\b|snatch|thruster', 'lifting', _strength),
  (r'stair', 'running_shoe', _cardio),
  (r'mountain climbers?|burpees?|jumping jacks?|high knees', 'stopwatch', _cardio),
  (r'yoga|pilates', 'yoga', _mobility),
  (r'stretch|mobility|flexib|foam roll|recovery|cool ?down|warm ?up', 'cartwheel', _mobility),
  (r'cricket|nets\b', 'cricket', _sport),
  (r'football|soccer|futsal', 'football', _sport),
  (r'badminton|shuttle', 'badminton', _sport),
  (r'basketball|hoops', 'basketball', _sport),
  (r'table tennis|ping ?pong|tt\b', 'table_tennis', _sport),
  (r'tennis|squash\b|padel|pickleball', 'tennis', _sport),
  (r'volleyball', 'volleyball', _sport),
  (r'boxing|kickbox|punch|sparring|heavy bag', 'boxing_glove', _sport),
  (r'martial|karate|judo|taekwondo|mma\b|jiu|kung ?fu|muay', 'martial_arts', _sport),
  (r'climb|boulder', 'climbing', _sport),
  (r'sport|match\b|tournament|race\b', 'medal', _sport),
  (r'hiit|interval|tabata|circuit|crossfit|emom\b|amrap\b', 'stopwatch', _cardio),
  (r'danc|zumba|aerobics', 'dancing', _cardio),
  (r'swim', 'swimming', _cardio),
  (r'rowing|rower|erg\b', 'rowing', _cardio),
  (r'cycl|bike|biking|spin\b|spinning', 'cycling', _cardio),
  (r'hike|hiking|trek', 'hiking_boot', _cardio),
  (r'run\b|runs\b|running|jog|treadmill|sprint|marathon|\d+ ?k\b', 'running', _cardio),
  (r'walk|steps\b', 'walking', _cardio),
  (r'cardio|elliptical|cross ?trainer|stair|skipping|jump ?rope|skip ?rope', 'running_shoe', _cardio),
  (r'legs?\b|squat|lunge|calf|calves|glute|hamstring|quad|lower body|hip thrust|step.?ups?', 'leg', _strength),
  (r'push.?ups?|pull.?ups?|chin.?ups?|dips?\b|arms?\b|bicep|tricep|curl|forearm', 'biceps', _strength),
  (r'gym|weights?\b|strength|lift|push\b|pull\b|upper|chest|back\b|shoulder|bench|press|rows?\b|full body|power'
      r'|hypertrophy|bodybuilding|core\b|abs\b|plank|crunch', 'lifting', _strength),
];

final _workoutRules = [
  for (final (pattern, picture, kind) in _workoutWords) (RegExp('\\b(?:$pattern)'), picture, kind),
];

/// The picture for an exercise the library knows, by the muscle it trains.
String _musclePicture(Muscle muscle) => switch (muscle) {
      Muscle.legs => 'leg',
      Muscle.arms => 'biceps',
      Muscle.cardio => 'running_shoe',
      _ => 'lifting',
    };

/// A picture for a workout or an exercise in Train: from its name ("Leg
/// day", "Bench press", "Cricket"), then [muscle] (the muscle group of an
/// exercise of yours by that name), then the exercise library ("RDL" trains
/// the legs), then [kind]'s default. Null when none of them knows it.
String? workoutPicture(String name, {WorkoutKind? kind, Muscle? muscle}) =>
    _remember('w:${kind?.name}:${muscle?.name}:${name.toLowerCase()}', () {
      final t = name.toLowerCase();
      for (final (re, picture, _) in _workoutRules) {
        if (re.hasMatch(t)) return picture;
      }
      final m = muscle ?? guessExercise(t)?.muscle;
      return m == null ? kind?.picture : _musclePicture(m);
    });

/// What kind of workout a name describes, or null when it says nothing a
/// rule, [muscle] (as for [workoutPicture]) or the exercise library knows.
WorkoutKind? workoutKindOf(String name, {Muscle? muscle}) {
  final t = name.toLowerCase();
  for (final (re, _, kind) in _workoutRules) {
    if (re.hasMatch(t)) return kind;
  }
  final m = muscle ?? guessExercise(t)?.muscle;
  if (m == null) return null;
  return m == Muscle.cardio ? WorkoutKind.cardio : WorkoutKind.strength;
}

// ---- Shared ----

/// The first rule in order whose words appear in [text].
String? _firstMatch(String text, List<(RegExp, String)> rules) {
  final t = text.toLowerCase();
  for (final (re, picture) in rules) {
    if (re.hasMatch(t)) return picture;
  }
  return null;
}

/// Answers already worked out: lists ask about the same names on every build.
final _answers = <String, String?>{};

String? _remember(String key, String? Function() work) {
  if (_answers.containsKey(key)) return _answers[key];
  if (_answers.length >= 600) _answers.clear();
  return _answers[key] = work();
}

/// Every picture the resolvers here can return, so a test can check each
/// has its file and that every bundled file is used.
Set<String> get resolverPictures => {
      ..._foodNamePictures.values,
      for (final rules in [_dishWords, _moreFoods, _generalFoods, _mealWords, _activityWords, _trackWords])
        for (final (_, picture) in rules) picture,
      ..._activityIconPictures.values,
      for (final c in KCategory.values) categoryPicture(c),
      ..._trackIconPictures.values,
      defaultTrackPicture,
      for (final (_, picture, _) in _workoutWords) picture,
      for (final m in Muscle.values) _musclePicture(m),
      for (final k in WorkoutKind.values) k.picture,
    };
