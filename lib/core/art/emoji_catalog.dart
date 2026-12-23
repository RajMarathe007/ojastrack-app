/// Every picture bundled with the app: Noto Emoji images, 128 px PNGs in
/// assets/emoji, each saved under a readable key (assets/emoji/apple.png).
/// They ship with the app, so nothing is downloaded while it runs.
library;

/// The shelf a picture sits on in the gallery.
enum EmojiGroup {
  food('Food and drink'),
  day('Your day'),
  move('Move'),
  learn('Learn');

  const EmojiGroup(this.label);

  /// The shelf's heading in the gallery.
  final String label;
}

/// One bundled picture: its [key] (the file name), the emoji's code points
/// as Noto names its file (`emoji_u<codepoints>.png`), and its shelf.
class EmojiEntry {
  const EmojiEntry(this.key, this.codepoints, this.group);

  /// Readable name, such as "apple"; the file is `assets/emoji/<key>.png`.
  final String key;

  /// Lower-case hex code points joined by underscores, without fe0f.
  final String codepoints;

  /// The gallery shelf it sits on.
  final EmojiGroup group;

  /// The emoji itself, to check the table against.
  String get emoji => String.fromCharCodes([for (final c in codepoints.split('_')) int.parse(c, radix: 16)]);

  /// The picture's file in the app's assets.
  String get asset => 'assets/emoji/$key.png';
}

const _food = EmojiGroup.food, _day = EmojiGroup.day, _move = EmojiGroup.move, _learn = EmojiGroup.learn;

/// The pictures, shelf by shelf. Adding one means adding its PNG too: a test
/// checks that every entry has its file and every file has its entry.
const emojiCatalog = <EmojiEntry>[
  // Fruit
  EmojiEntry('apple', '1f34e', _food),
  EmojiEntry('banana', '1f34c', _food),
  EmojiEntry('orange', '1f34a', _food),
  EmojiEntry('lemon', '1f34b', _food),
  EmojiEntry('mango', '1f96d', _food),
  EmojiEntry('grapes', '1f347', _food),
  EmojiEntry('strawberry', '1f353', _food),
  EmojiEntry('blueberries', '1fad0', _food),
  EmojiEntry('watermelon', '1f349', _food),
  EmojiEntry('melon', '1f348', _food),
  EmojiEntry('pineapple', '1f34d', _food),
  EmojiEntry('cherries', '1f352', _food),
  EmojiEntry('kiwi', '1f95d', _food),
  EmojiEntry('coconut', '1f965', _food),
  EmojiEntry('pear', '1f350', _food),
  EmojiEntry('avocado', '1f951', _food),
  // Vegetables
  EmojiEntry('broccoli', '1f966', _food),
  EmojiEntry('carrot', '1f955', _food),
  EmojiEntry('tomato', '1f345', _food),
  EmojiEntry('cucumber', '1f952', _food),
  EmojiEntry('corn', '1f33d', _food),
  EmojiEntry('leafy_greens', '1f96c', _food),
  EmojiEntry('eggplant', '1f346', _food),
  EmojiEntry('bell_pepper', '1fad1', _food),
  EmojiEntry('chili', '1f336', _food),
  EmojiEntry('onion', '1f9c5', _food),
  EmojiEntry('garlic', '1f9c4', _food),
  EmojiEntry('mushroom', '1f344_200d_1f7eb', _food),
  EmojiEntry('pea_pod', '1fadb', _food),
  EmojiEntry('potato', '1f954', _food),
  EmojiEntry('sweet_potato', '1f360', _food),
  EmojiEntry('salad', '1f957', _food),
  EmojiEntry('olive', '1fad2', _food),
  // Protein and dairy
  EmojiEntry('egg', '1f95a', _food),
  EmojiEntry('fried_egg', '1f373', _food),
  EmojiEntry('chicken', '1f357', _food),
  EmojiEntry('meat', '1f356', _food),
  EmojiEntry('steak', '1f969', _food),
  EmojiEntry('fish', '1f41f', _food),
  EmojiEntry('shrimp', '1f990', _food),
  EmojiEntry('cheese', '1f9c0', _food),
  EmojiEntry('milk', '1f95b', _food),
  EmojiEntry('bowl', '1f963', _food),
  EmojiEntry('butter', '1f9c8', _food),
  EmojiEntry('peanuts', '1f95c', _food),
  EmojiEntry('nuts', '1f330', _food),
  EmojiEntry('beans', '1fad8', _food),
  EmojiEntry('seedling', '1f331', _food),
  EmojiEntry('falafel', '1f9c6', _food),
  // Breads, rice and dishes
  EmojiEntry('flatbread', '1fad3', _food),
  EmojiEntry('bread', '1f35e', _food),
  EmojiEntry('rice', '1f35a', _food),
  EmojiEntry('curry', '1f35b', _food),
  EmojiEntry('stew', '1f372', _food),
  EmojiEntry('shallow_pan', '1f958', _food),
  EmojiEntry('spaghetti', '1f35d', _food),
  EmojiEntry('noodles', '1f35c', _food),
  EmojiEntry('sandwich', '1f96a', _food),
  EmojiEntry('burger', '1f354', _food),
  EmojiEntry('pizza', '1f355', _food),
  EmojiEntry('burrito', '1f32f', _food),
  EmojiEntry('fries', '1f35f', _food),
  EmojiEntry('dumpling', '1f95f', _food),
  EmojiEntry('pancakes', '1f95e', _food),
  EmojiEntry('bento', '1f371', _food),
  EmojiEntry('plate', '1f37d', _food),
  // Sweets and snacks
  EmojiEntry('popcorn', '1f37f', _food),
  EmojiEntry('cookie', '1f36a', _food),
  EmojiEntry('cake', '1f370', _food),
  EmojiEntry('ice_cream', '1f368', _food),
  EmojiEntry('pudding', '1f36e', _food),
  EmojiEntry('candy', '1f36c', _food),
  EmojiEntry('chocolate', '1f36b', _food),
  // Drinks
  EmojiEntry('hot_drink', '2615', _food),
  EmojiEntry('green_tea', '1f375', _food),
  EmojiEntry('cold_drink', '1f964', _food),
  EmojiEntry('juice', '1f9c3', _food),
  EmojiEntry('beer', '1f37a', _food),
  EmojiEntry('wine', '1f377', _food),

  // Rest and care
  EmojiEntry('sunrise', '1f305', _day),
  EmojiEntry('alarm_clock', '23f0', _day),
  EmojiEntry('sun', '2600', _day),
  EmojiEntry('moon', '1f319', _day),
  EmojiEntry('sleeping', '1f634', _day),
  EmojiEntry('shower', '1f6bf', _day),
  EmojiEntry('toothbrush', '1faa5', _day),
  EmojiEntry('lotion', '1f9f4', _day),
  EmojiEntry('droplet', '1f4a7', _day),
  EmojiEntry('pill', '1f48a', _day),
  EmojiEntry('stethoscope', '1fa7a', _day),
  // Home and errands
  EmojiEntry('broom', '1f9f9', _day),
  EmojiEntry('basket', '1f9fa', _day),
  EmojiEntry('shopping_cart', '1f6d2', _day),
  EmojiEntry('car', '1f697', _day),
  EmojiEntry('bus', '1f68c', _day),
  EmojiEntry('metro', '1f687', _day),
  EmojiEntry('airplane', '2708', _day),
  EmojiEntry('chef', '1f9d1_200d_1f373', _day),
  // Mind and people
  EmojiEntry('folded_hands', '1f64f', _day),
  EmojiEntry('diya', '1fa94', _day),
  EmojiEntry('journal', '1f4d4', _day),
  EmojiEntry('writing_hand', '270d', _day),
  EmojiEntry('calendar', '1f5d3', _day),
  EmojiEntry('family', '1f46a', _day),
  EmojiEntry('friends', '1f9d1_200d_1f91d_200d_1f9d1', _day),
  EmojiEntry('phone', '1f4de', _day),
  EmojiEntry('people', '1f465', _day),
  EmojiEntry('email', '1f4e7', _day),
  // Play
  EmojiEntry('music', '1f3b5', _day),
  EmojiEntry('guitar', '1f3b8', _day),
  EmojiEntry('headphones', '1f3a7', _day),
  EmojiEntry('tv', '1f4fa', _day),
  EmojiEntry('video_game', '1f3ae', _day),
  EmojiEntry('dog', '1f415', _day),
  EmojiEntry('cat', '1f408', _day),
  EmojiEntry('potted_plant', '1fab4', _day),
  EmojiEntry('party', '1f389', _day),
  EmojiEntry('birthday_cake', '1f382', _day),
  EmojiEntry('money_bag', '1f4b0', _day),
  // Work and the day's defaults
  EmojiEntry('briefcase', '1f4bc', _day),
  EmojiEntry('bullseye', '1f3af', _day),
  EmojiEntry('sparkles', '2728', _day),

  // Strength
  EmojiEntry('lifting', '1f3cb', _move),
  EmojiEntry('biceps', '1f4aa', _move),
  EmojiEntry('leg', '1f9b5', _move),
  // Cardio
  EmojiEntry('running', '1f3c3', _move),
  EmojiEntry('walking', '1f6b6', _move),
  EmojiEntry('hiking_boot', '1f97e', _move),
  EmojiEntry('running_shoe', '1f45f', _move),
  EmojiEntry('cycling', '1f6b4', _move),
  EmojiEntry('swimming', '1f3ca', _move),
  EmojiEntry('rowing', '1f6a3', _move),
  EmojiEntry('stopwatch', '23f1', _move),
  EmojiEntry('dancing', '1f483', _move),
  // Mobility
  EmojiEntry('yoga', '1f9d8', _move),
  EmojiEntry('cartwheel', '1f938', _move),
  // Sport
  EmojiEntry('boxing_glove', '1f94a', _move),
  EmojiEntry('martial_arts', '1f94b', _move),
  EmojiEntry('climbing', '1f9d7', _move),
  EmojiEntry('medal', '1f3c5', _move),
  EmojiEntry('cricket', '1f3cf', _move),
  EmojiEntry('football', '26bd', _move),
  EmojiEntry('badminton', '1f3f8', _move),
  EmojiEntry('basketball', '1f3c0', _move),
  EmojiEntry('tennis', '1f3be', _move),
  EmojiEntry('table_tennis', '1f3d3', _move),
  EmojiEntry('volleyball', '1f3d0', _move),

  // Study
  EmojiEntry('open_book', '1f4d6', _learn),
  EmojiEntry('books', '1f4da', _learn),
  EmojiEntry('memo', '1f4dd', _learn),
  EmojiEntry('graduation_cap', '1f393', _learn),
  EmojiEntry('brain', '1f9e0', _learn),
  EmojiEntry('coder', '1f9d1_200d_1f4bb', _learn),
  EmojiEntry('laptop', '1f4bb', _learn),
  // Tracks
  EmojiEntry('hamster', '1f439', _learn),
  EmojiEntry('puzzle', '1f9e9', _learn),
  EmojiEntry('construction', '1f3d7', _learn),
  EmojiEntry('elephant', '1f418', _learn),
  EmojiEntry('file_cabinet', '1f5c4', _learn),
  EmojiEntry('antenna', '1f4e1', _learn),
  EmojiEntry('whale', '1f433', _learn),
  EmojiEntry('lightning', '26a1', _learn),
  EmojiEntry('bricks', '1f9f1', _learn),
  EmojiEntry('handshake', '1f91d', _learn),
  EmojiEntry('speaking', '1f5e3', _learn),
  EmojiEntry('document', '1f4c4', _learn),
  EmojiEntry('abc', '1f524', _learn),
  EmojiEntry('abacus', '1f9ee', _learn),
  // Languages and tools
  EmojiEntry('snake', '1f40d', _learn),
  EmojiEntry('crab', '1f980', _learn),
  EmojiEntry('penguin', '1f427', _learn),
  EmojiEntry('cloud', '2601', _learn),
  EmojiEntry('lock', '1f512', _learn),
  EmojiEntry('bird', '1f426', _learn),
  EmojiEntry('robot', '1f916', _learn),
  EmojiEntry('globe', '1f310', _learn),
  EmojiEntry('gear', '2699', _learn),
];

/// Every key in [emojiCatalog], for quick checks.
final emojiKeys = {for (final e in emojiCatalog) e.key};
