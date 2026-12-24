import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/art/emoji_art.dart';
import 'package:ojastrack/core/art/emoji_catalog.dart';
import 'package:ojastrack/core/art/pictures.dart';
import 'package:ojastrack/core/theme/colors.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/theme/tokens.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/food_estimate.dart';
import 'package:ojastrack/domain/prep_library.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/domain/training_types.dart' show Muscle;
import 'package:ojastrack/features/dev/emoji_gallery_screen.dart';
import 'package:ojastrack/features/today/data/today_models.dart' show activityIcons;
import 'package:ojastrack/state/app_state.dart';

/// The PNG files in assets/emoji, by key.
Map<String, File> _files() => {
      for (final f in Directory('assets/emoji').listSync().whereType<File>())
        if (f.path.endsWith('.png')) f.uri.pathSegments.last.replaceAll('.png', ''): f,
    };

/// A widget with the app's color tokens, without the rest of the app (or
/// its fonts, which load late and would outlive a short test).
Widget _plain(Widget child) => MaterialApp(
      theme: ThemeData(extensions: [OjasTokens.forPhase(DayPhase.day)]),
      home: Scaffold(body: Center(child: child)),
    );

/// The picture in the gallery cell captioned [key].
Finder _cellArt(String key) => find.descendant(
      of: find.ancestor(of: find.text(key), matching: find.byType(InkWell)).first,
      matching: find.byType(EmojiArt),
    );

/// The resize an [EmojiArt] asked its picture to be decoded at.
ResizeImage _decoded(WidgetTester tester) =>
    tester.widget<Image>(find.byType(Image)).image as ResizeImage;

Future<void> _until(Listenable l, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  l.addListener(check);
  try {
    await done.future.timeout(const Duration(seconds: 5));
  } finally {
    l.removeListener(check);
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('the bundled pictures', () {
    test('every catalog entry has its file, and every file its entry', () {
      final files = _files();
      expect(emojiCatalog, hasLength(emojiKeys.length), reason: 'keys are unique');
      expect(files.keys.toSet(), emojiKeys);
      expect(emojiCatalog.length, inInclusiveRange(150, 220));
    });

    test('each file is a 128 px PNG, and each code point is real', () {
      final files = _files();
      // Where emoji live: the symbol and dingbat blocks, the emoji planes,
      // and the joiner between the parts of a sequence.
      bool isEmojiCodePoint(int c) => c == 0x200D || (c >= 0x2300 && c <= 0x27BF) || (c >= 0x1F000 && c <= 0x1FAFF);
      for (final e in emojiCatalog) {
        final bytes = files[e.key]!.readAsBytesSync();
        expect(bytes.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A], reason: e.key);
        final header = ByteData.sublistView(bytes, 16, 24);
        expect((header.getUint32(0), header.getUint32(4)), (128, 128), reason: e.key);
        expect(e.codepoints, matches(RegExp(r'^[0-9a-f]{4,5}(?:_[0-9a-f]{4,5})*$')), reason: e.key);
        expect(e.codepoints, isNot(contains('fe0f')), reason: e.key);
        expect(e.emoji.runes.length, e.codepoints.split('_').length, reason: e.key);
        for (final c in e.emoji.runes) {
          expect(isEmojiCodePoint(c), isTrue, reason: '${e.key}: U+${c.toRadixString(16)}');
        }
        // A sequence starts and ends with a picture, never with the joiner.
        expect(e.emoji.runes.first, isNot(0x200D), reason: e.key);
        expect(e.emoji.runes.last, isNot(0x200D), reason: e.key);
        expect(e.asset, EmojiArt.assetOf(e.key));
      }
    });

    test('the license and its notes ship with them', () {
      final license = File('assets/emoji/LICENSE').readAsStringSync();
      expect(license, startsWith('Copyright 2013 Google LLC'));
      expect(license, contains('SIL OPEN FONT LICENSE Version 1.1'));
      expect(File('assets/emoji/README.md').readAsStringSync(), contains('googlefonts/noto-emoji'));
    });

    test('every picture a resolver can return is bundled, and every bundled one is used', () {
      final files = _files();
      for (final key in resolverPictures) {
        expect(emojiKeys, contains(key), reason: key);
        expect(files[key], isNotNull, reason: key);
      }
      expect(emojiKeys.difference(resolverPictures), isEmpty, reason: 'pictures no rule can return');
    });
  });

  group('foods', () {
    test('every food the estimator knows has a picture', () {
      for (final f in foods) {
        expect(foodPicture(f.name), isNotNull, reason: f.name);
        expect(foodPicture(f.name.toUpperCase()), foodPicture(f.name), reason: f.name);
      }
    });

    test('typed meals get the picture of their first food', () {
      const cases = {
        'roti': 'flatbread',
        '2 chapatis': 'flatbread',
        'Butter naan': 'flatbread',
        'Aloo paratha': 'flatbread',
        'Masala dosa': 'flatbread',
        'Besan chilla': 'flatbread',
        'Dal tadka': 'curry',
        'Moong dal khichdi': 'stew',
        'Idli sambar': 'rice',
        'Kanda poha': 'rice',
        'Upma': 'bowl',
        'Rajma chawal': 'beans',
        'Chole bhature': 'beans',
        'Chicken biryani': 'shallow_pan',
        'Egg biryani': 'shallow_pan',
        'Paneer bhurji with 2 rotis': 'cheese',
        '3 eggs and 2 slices toast': 'egg',
        'Bread omelette': 'fried_egg',
        'Protein shake': 'cold_drink',
        'Whey protein': 'cold_drink',
        'Greek yogurt with berries': 'bowl',
        'Oats with milk and banana': 'bowl',
        'Curd rice': 'rice',
        'Veg pulao': 'rice',
        'Egg fried rice': 'rice',
        'Chicken salad': 'salad',
        'Tomato soup': 'stew',
        'Fish curry': 'curry',
        'Grilled fish': 'fish',
        'Prawns fry': 'shrimp',
        'Beef steak': 'steak',
        'Mutton kebab': 'meat',
        'Tofu stir fry': 'beans',
        'Mango lassi': 'milk',
        'Masala chai': 'hot_drink',
        'Black coffee': 'hot_drink',
        'Green tea': 'green_tea',
        'Cold coffee': 'cold_drink',
        'Coconut water': 'coconut',
        'Orange juice': 'juice',
        '2 bananas': 'banana',
        'Papaya': 'grapes',
        'Watermelon': 'watermelon',
        'Bhindi sabzi': 'broccoli',
        'Mixed veg': 'broccoli',
        'Veg noodles': 'noodles',
        'Maggi': 'noodles',
        'Pasta': 'spaghetti',
        'Mushroom pizza': 'pizza',
        'Veg burger': 'burger',
        'Peanut butter sandwich': 'sandwich',
        'Paneer wrap': 'burrito',
        'Momos': 'dumpling',
        'Vada pav': 'falafel',
        'Gajar halwa': 'pudding',
        'Gulab jamun': 'candy',
        'Chocolate cake': 'cake',
        'Ice cream': 'ice_cream',
        'Biscuits with chai': 'cookie',
        'Makhana': 'popcorn',
        'Almonds': 'nuts',
        'Palak paneer': 'leafy_greens',
        'Sweet corn': 'corn',
        'Veg thali': 'bento',
        'Lunch': 'plate',
        'Breakfast: 2 eggs, toast': 'egg',
      };
      for (final MapEntry(key: name, value: picture) in cases.entries) {
        expect(foodPicture(name), picture, reason: name);
      }
    });

    test('nothing known gives no picture', () {
      expect(foodPicture(''), isNull);
      expect(foodPicture('   '), isNull);
      expect(foodPicture('Something new'), isNull);
    });
  });

  group('activities', () {
    test('words in the title, then the picked icon, then the category', () {
      const cases = <(String, KCategory, String?, String)>[
        ('Morning walk', KCategory.workout, null, 'walking'),
        ('Walk after dinner', KCategory.routine, null, 'walking'),
        ('Run 5k', KCategory.workout, null, 'running'),
        ('Brunch', KCategory.meal, null, 'fried_egg'),
        ('Gym', KCategory.workout, null, 'lifting'),
        ('Strength training', KCategory.workout, null, 'lifting'),
        ('Yoga', KCategory.workout, null, 'yoga'),
        ('Meditate', KCategory.routine, null, 'yoga'),
        ('Mobility & stretch', KCategory.routine, null, 'cartwheel'),
        ('Read 20 pages', KCategory.focus, null, 'open_book'),
        ('Get ready for work', KCategory.routine, null, 'laptop'),
        ('Study session', KCategory.focus, null, 'books'),
        ('Deep work', KCategory.focus, null, 'bullseye'),
        ('Code review', KCategory.focus, null, 'coder'),
        ('Team meeting', KCategory.focus, null, 'people'),
        ('Call mom', KCategory.routine, null, 'phone'),
        ('Cook dinner', KCategory.meal, null, 'chef'),
        ('Breakfast', KCategory.meal, null, 'fried_egg'),
        ('Lunch', KCategory.meal, null, 'bento'),
        ('Dinner', KCategory.meal, null, 'plate'),
        ('Snack', KCategory.meal, null, 'peanuts'),
        ('Lights out', KCategory.routine, null, 'sleeping'),
        ('Wind down', KCategory.routine, null, 'moon'),
        ('Wake up & hydrate', KCategory.routine, null, 'sunrise'),
        ('Shower', KCategory.routine, null, 'shower'),
        ('Commute', KCategory.routine, null, 'car'),
        ('Clean the kitchen', KCategory.routine, null, 'broom'),
        ('Grocery shopping', KCategory.routine, null, 'shopping_cart'),
        ('Run errands', KCategory.routine, null, 'shopping_cart'),
        ('Evening prayer', KCategory.routine, null, 'folded_hands'),
        ('Puja', KCategory.routine, null, 'diya'),
        ('Gratitude journal', KCategory.focus, null, 'journal'),
        ('Drink water', KCategory.water, null, 'droplet'),
        ('Water the plants', KCategory.routine, null, 'potted_plant'),
        ('Walk the dog', KCategory.routine, null, 'dog'),
        ('Protein shake', KCategory.meal, null, 'cold_drink'),
        ('Mock interview', KCategory.focus, null, 'handshake'),
        ('Guitar practice', KCategory.focus, null, 'guitar'),
        // Words inside other words, and words that mean something else here.
        ('Walk 10k steps', KCategory.workout, null, 'walking'),
        ('Parkrun 5k', KCategory.workout, null, 'running'),
        ('Sprint planning', KCategory.focus, null, 'people'),
        ('Chair yoga', KCategory.workout, null, 'yoga'),
        ('Chai break', KCategory.routine, null, 'hot_drink'),
        ('Clean the bathroom', KCategory.routine, null, 'broom'),
        ('Tidy the bedroom', KCategory.routine, null, 'broom'),
        ('Brush up on DSA', KCategory.focus, null, 'puzzle'),
        ('Brush teeth', KCategory.routine, null, 'toothbrush'),
        ('Marketing call', KCategory.focus, null, 'phone'),
        ('Plant-based dinner', KCategory.meal, null, 'plate'),
        ('Code walkthrough', KCategory.focus, null, 'coder'),
        ('Apply to jobs', KCategory.focus, null, 'briefcase'),
        ('Pay rent', KCategory.routine, 'alarm', 'money_bag'),
        ('Pick up the parcel', KCategory.routine, 'alarm', 'alarm_clock'),
        ('Evening', KCategory.focus, 'music', 'music'),
        ('Evening', KCategory.routine, 'not-a-key', 'sparkles'),
        ('Something else', KCategory.focus, null, 'bullseye'),
        ('Something else', KCategory.meal, null, 'plate'),
        ('Something else', KCategory.water, null, 'droplet'),
        ('Something else', KCategory.workout, null, 'lifting'),
        ('', KCategory.routine, null, 'sparkles'),
      ];
      for (final (title, category, iconKey, picture) in cases) {
        expect(activityPicture(title, category, iconKey: iconKey), picture, reason: '$title, $iconKey');
      }
    });

    test('every icon an activity can store has a picture of its own', () {
      for (final key in activityIcons.keys) {
        final picture = activityPicture('', KCategory.routine, iconKey: key);
        expect(picture, isNot('sparkles'), reason: key);
        expect(emojiKeys, contains(picture), reason: key);
      }
    });
  });

  group('prep tracks', () {
    test('topics before languages, and a book for the rest', () {
      const cases = <(String, String?, String)>[
        ('Go backend', null, 'hamster'),
        ('Golang Learning Roadmap', null, 'hamster'),
        ('DSA in Go', null, 'puzzle'),
        ('Algorithms', null, 'puzzle'),
        ('SQL & PostgreSQL', null, 'elephant'),
        ('Databases', null, 'file_cabinet'),
        ('System design', null, 'construction'),
        ('Docker & Kubernetes', null, 'whale'),
        ('Redis & Kafka', null, 'lightning'),
        ('Microservices & gRPC', null, 'bricks'),
        ('Behavioral & resume', null, 'speaking'),
        ('Computer networking', null, 'antenna'),
        ('Mock interviews', null, 'handshake'),
        ('English speaking', null, 'abc'),
        ('Maths for ML', null, 'abacus'),
        ('Python basics', null, 'snake'),
        ('Linux', null, 'penguin'),
        ('Flutter', null, 'bird'),
        ('Something new', null, 'open_book'),
        ('My own track', 'go', 'hamster'),
        ('My own track', 'unknown', 'open_book'),
      ];
      for (final (name, iconKey, picture) in cases) {
        expect(trackPicture(name, iconKey: iconKey), picture, reason: name);
      }
    });

    test('every bundled track has a picture of its own', () {
      for (final t in trackTemplates) {
        expect(trackPicture(t.name), isNot(defaultTrackPicture), reason: t.name);
        expect(trackPicture('Renamed', iconKey: t.iconKey), isNot(defaultTrackPicture), reason: t.iconKey);
      }
    });
  });

  group('workouts', () {
    test('names first, then the exercise library, then the kind', () {
      const cases = <(String, WorkoutKind?, String?)>[
        ('Push day', null, 'lifting'),
        ('Leg day', null, 'leg'),
        ('Upper body', null, 'lifting'),
        ('Bench press', null, 'lifting'),
        ('Bicep curl', null, 'biceps'),
        ('Leg curl', null, 'leg'),
        ('Push-ups', null, 'biceps'),
        ('Back squat', null, 'leg'),
        ('Romanian deadlift', null, 'leg'),
        ('Deadlift', null, 'lifting'),
        ('OHP', null, 'lifting'),
        ('Lateral raise', null, 'lifting'),
        ('5k run', null, 'running'),
        ('Treadmill', null, 'running'),
        ('Spin class', null, 'cycling'),
        ('Rowing machine', null, 'rowing'),
        ('Barbell row', null, 'lifting'),
        ('Swimming', null, 'swimming'),
        ('Brisk walk', null, 'walking'),
        ("Farmer's walk", null, 'lifting'),
        ('Mountain climbers', null, 'stopwatch'),
        ('Stair climber', null, 'running_shoe'),
        ('Jump rope', null, 'running_shoe'),
        ('HIIT', null, 'stopwatch'),
        ('Yoga', null, 'yoga'),
        ('Stretching', null, 'cartwheel'),
        ('Cricket', null, 'cricket'),
        ('Table tennis', null, 'table_tennis'),
        ('Tennis', null, 'tennis'),
        ('Boxing', null, 'boxing_glove'),
        ('Plank', null, 'lifting'),
        ('Something new', null, null),
        ('Something new', WorkoutKind.strength, 'lifting'),
        ('Something new', WorkoutKind.cardio, 'running'),
        ('Something new', WorkoutKind.mobility, 'cartwheel'),
        ('Something new', WorkoutKind.sport, 'medal'),
      ];
      for (final (name, kind, picture) in cases) {
        expect(workoutPicture(name, kind: kind), picture, reason: '$name, $kind');
      }
    });

    test('the kind of a workout comes from the same words', () {
      expect(workoutKindOf('Cricket'), WorkoutKind.sport);
      expect(workoutKindOf('Running'), WorkoutKind.cardio);
      expect(workoutKindOf('Yoga'), WorkoutKind.mobility);
      expect(workoutKindOf('Bench press'), WorkoutKind.strength);
      expect(workoutKindOf('Lateral raise'), WorkoutKind.strength);
      expect(workoutKindOf('Something new'), isNull);
    });

    test('an exercise of yours is pictured by its muscle group', () {
      // No rule and no built-in exercise knows battle ropes, so without
      // its muscle group a strength workout's lifter would show.
      expect(workoutPicture('Battle ropes', kind: WorkoutKind.strength), 'lifting');
      expect(workoutPicture('Battle ropes', kind: WorkoutKind.strength, muscle: Muscle.cardio), 'running_shoe');
      expect(workoutPicture('Battle ropes', muscle: Muscle.legs), 'leg');
      expect(workoutKindOf('Battle ropes'), isNull);
      expect(workoutKindOf('Battle ropes', muscle: Muscle.cardio), WorkoutKind.cardio);
      // A name a rule knows keeps its own picture.
      expect(workoutPicture('Cricket', muscle: Muscle.cardio), 'cricket');
    });
  });

  group('EmojiArt', () {
    testWidgets('decodes its picture at the size it is drawn on this screen', (tester) async {
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_plain(const EmojiArt('apple', size: 32)));
      final image = _decoded(tester);
      expect((image.imageProvider as AssetImage).assetName, 'assets/emoji/apple.png');
      expect(image.width, 96);
      expect(tester.getSize(find.byType(EmojiArt)), const Size(32, 32));

      // Never larger than the 128 px source.
      await tester.pumpWidget(_plain(const EmojiArt('apple', size: 48)));
      expect(_decoded(tester).width, 128);

      // Nor smaller than a pixel: Image asserts on a cache width of 0.
      await tester.pumpWidget(_plain(const EmojiArt('apple', size: 0)));
      expect(tester.takeException(), isNull);
      expect(_decoded(tester).width, 1);
    });

    testWidgets('a backdrop is a soft tile with the picture inside', (tester) async {
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_plain(const EmojiArt('apple', size: 40, backdrop: KColors.protein)));
      final tile = tester.widget<Container>(find.descendant(of: find.byType(EmojiArt), matching: find.byType(Container)));
      final box = tile.decoration! as BoxDecoration;
      expect(box.color, KColors.protein.withValues(alpha: 0.18));
      expect(box.borderRadius, BorderRadius.circular(40 * 0.34));
      expect(tester.getSize(find.byType(Image)), const Size.square(40 * EmojiArt.backdropFill));
      expect(_decoded(tester).width, (40 * EmojiArt.backdropFill * 2).ceil());

      // Small tiles give the picture a little more room.
      expect(EmojiArt.fillFor(48), EmojiArt.backdropFill);
      expect(EmojiArt.fillFor(30), closeTo(0.67, 1e-9));
      expect(EmojiArt.fillFor(24), closeTo(0.70, 1e-9));
      expect(EmojiArt.fillFor(12), closeTo(0.70, 1e-9));
    });

    testWidgets('an unknown picture falls back to an icon', (tester) async {
      await tester.pumpWidget(_plain(const Column(children: [
        EmojiArt('no_such_picture', fallback: Icons.restaurant_rounded),
        EmojiArt(null, backdrop: KColors.water),
      ])));
      expect(find.byType(Image), findsNothing);
      expect(find.byIcon(Icons.restaurant_rounded), findsOneWidget);
      final icon = tester.widget<Icon>(find.byIcon(Icons.auto_awesome_rounded));
      expect(icon.color, KColors.water);
      expect(EmojiArt.has('apple'), isTrue);
      expect(EmojiArt.has('no_such_picture'), isFalse);
      expect(EmojiArt.has(null), isFalse);
    });

    testWidgets('a screen reader hears the label, or nothing', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_plain(const Column(children: [
        EmojiArt('apple', semanticLabel: 'Apple'),
        EmojiArt('banana'),
      ])));
      expect(find.bySemanticsLabel('Apple'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('banana')), findsNothing);
      semantics.dispose();
    });

    test('the license is listed once in Settings › Licenses', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      LicenseRegistry.reset();
      registerArtLicenses();
      registerArtLicenses();
      final entries = await LicenseRegistry.licenses.toList();
      final noto = [for (final e in entries) if (e.packages.contains('Noto Emoji')) e];
      expect(noto, hasLength(1));
      final text = noto.single.paragraphs.map((p) => p.text).join('\n');
      expect(text, contains('Copyright 2013 Google LLC'));
      expect(text, contains('SIL OPEN FONT LICENSE Version 1.1'));
      expect(text, contains('Apache License'));
    });
  });

  testWidgets('the gallery shows every shelf, sizes, and a closer look', (tester) async {
    tester.view.physicalSize = const Size(1236, 2745);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    late AppState app;
    late OjasClock clock;
    await tester.runAsync(() async {
      app = AppState(OjasDatabase(NativeDatabase.memory()));
      clock = OjasClock();
      await _until(app, () => app.loaded);
    });
    await tester.pumpWidget(ClockScope(
      clock: clock,
      child: AppScope(
        state: app,
        child: MaterialApp(theme: ojasTheme(ThemePack.livingSky, DayPhase.day), home: const EmojiGalleryScreen()),
      ),
    ));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Pictures'), findsOneWidget);
    expect(find.text('${emojiCatalog.length} pictures'), findsOneWidget);
    final food = emojiCatalog.where((e) => e.group == EmojiGroup.food).length;
    expect(find.text('FOOD AND DRINK · $food'), findsOneWidget);
    expect(find.text('apple'), findsOneWidget);
    expect(tester.getSize(_cellArt('apple')), const Size(32, 32));

    // Bigger, on tiles.
    await tester.tap(find.text('48 px'));
    await tester.tap(find.text('On tiles'));
    await tester.pump(const Duration(milliseconds: 300));
    final art = tester.widget<EmojiArt>(_cellArt('apple'));
    expect((art.picture, art.size, art.backdrop), ('apple', 48.0, KColors.protein));

    // A closer look.
    await tester.tap(find.text('apple'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('U+1F34E · Food and drink'), findsOneWidget);
    expect(find.text('24 px'), findsWidgets);
    Navigator.of(tester.element(find.text('U+1F34E · Food and drink'))).pop();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // The other shelves are further down, in order, each with its pictures.
    for (final group in EmojiGroup.values.skip(1)) {
      final entries = [for (final e in emojiCatalog) if (e.group == group) e];
      final heading = find.text('${group.label.toUpperCase()} · ${entries.length}');
      await tester.scrollUntilVisible(heading, 300, scrollable: find.byType(Scrollable).first);
      expect(heading, findsOneWidget);
      final first = find.text(entries.first.key.replaceAll('_', '_\u200B'));
      await tester.scrollUntilVisible(first, 300, scrollable: find.byType(Scrollable).first);
      expect(first, findsOneWidget, reason: group.label);
    }

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      clock.dispose();
      app.dispose();
    });
  });
}
