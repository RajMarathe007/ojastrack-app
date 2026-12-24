import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/masters_repository.dart';
import 'package:ojastrack/domain/food_estimate.dart';
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/domain/nutrition.dart';
import 'package:ojastrack/features/interviews/interview_widgets.dart' show TallPill;
import 'package:ojastrack/features/masters/food_editor.dart';
import 'package:ojastrack/features/masters/food_writes.dart';
import 'package:ojastrack/features/masters/foods_screen.dart';
import 'package:ojastrack/features/masters/meal_editor.dart';
import 'package:ojastrack/features/masters/my_meals_screen.dart';
import 'package:ojastrack/features/meals/meal_sheets.dart';

import 'support/interviews_rig.dart' show settle, until, waitFor;
import 'support/masters_rig.dart';

/// Masters whose first new food isn't saved, as when the phone is full.
class _FailsOnce extends MastersRepository {
  _FailsOnce(super.db);

  bool _failed = false;

  @override
  Future<String> addFood(FoodItemsCompanion food) {
    if (_failed) return super.addFood(food);
    _failed = true;
    return Future.error(StateError('No room left'));
  }
}

/// Names as long as the search field takes, and shorter, that find no food.
const _food60 = 'Homemade napa cabbage kimchi with radish and sliced scallion';
const _food40 = 'Homemade napa cabbage kimchi with radish';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  void usePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1236, 2676); // Galaxy S24 Ultra at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  /// A page with a button that opens the meal sheet, for a new meal or to
  /// edit [entry].
  Widget mealPage({MealLogRow? entry}) => Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(onPressed: () => showMealEntrySheet(context, entry: entry), child: const Text('open')),
          ),
        ),
      );

  /// Whether the meal sheet's "Save to my meals" is on.
  bool starOn(WidgetTester tester) => tester.widget<Switch>(find.byType(Switch)).value;

  Finder field(String label) => find.widgetWithText(TextField, label);

  /// Scrolls the open food editor until [finder] shows: down, or up with a
  /// negative [by].
  Future<void> reach(WidgetTester tester, Finder finder, {double by = 150}) => tester.scrollUntilVisible(
        finder,
        by,
        scrollable: find.descendant(of: find.byType(FoodEditor), matching: find.byType(Scrollable)).first,
      );

  testWidgets('the food editor wants a name no food has and the protein, then adds the food', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    await tester.pumpWidget(rig.wrap(const FoodsScreen()));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('built in · 0 yours'), findsOneWidget);

    await tester.tap(find.byTooltip('Add a food'));
    await settle(tester);
    expect(find.text('New food'), findsOneWidget);
    final name = find.descendant(of: find.byType(FoodEditor), matching: find.byType(TextField)).first;

    await tester.tap(find.text('Add food'));
    await settle(tester);
    expect(find.text('Give it a name'), findsWidgets);

    await tester.enterText(name, 'Paneer');
    await tester.pump();
    expect(find.text('There is already a food called paneer'), findsOneWidget);

    await tester.enterText(name, 'Gimbap');
    await tester.pump();
    await tester.tap(find.text('Add food'));
    await settle(tester);
    expect(find.text('Add the protein'), findsWidgets);
    expect(rig.masters.foodBook.named('Gimbap'), isNull);

    await reach(tester, field('Calories'));
    await tester.enterText(field('Protein'), '6.5');
    await tester.enterText(field('Calories'), '150');
    await tester.pump();
    await tester.tap(find.text('Add food'));
    await waitFor(tester, () => rig.masters.foodBook.named('Gimbap') != null);
    await settle(tester);
    final gimbap = rig.masters.foodBook.named('Gimbap')!;
    expect(gimbap.isYours, isTrue);
    expect(gimbap.food.per100.protein, 6.5);
    expect(gimbap.food.knowsCarbs, isFalse);
    expect(gimbap.food.per100.kcal, 150);
    expect(find.text('New food'), findsNothing);
    expect(find.textContaining('built in · 1 yours'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Search foods'), 'gimbap');
    await settle(tester);
    expect(find.descendant(of: find.byType(FoodRow), matching: find.text('Gimbap')), findsOneWidget);
    expect(find.text('Yours'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('values typed for one piece are kept per 100 g', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    await tester.pumpWidget(rig.wrap(const Scaffold(body: SizedBox(key: Key('page')))));
    showFoodEditor(tester.element(find.byKey(const Key('page'))), name: 'Protein cookie');
    await settle(tester);
    await tester.tap(find.text('1 piece'));
    await tester.pump();
    await tester.enterText(field('Protein'), '10'); // 10 g in one cookie
    await tester.pump();
    await reach(tester, find.text('ONE PIECE'));
    await tester.enterText(field('Size').last, '50'); // one piece: 50 g
    await tester.pump();
    await tester.tap(find.text('Add food'));
    await waitFor(tester, () => rig.masters.foodBook.named('Protein cookie') != null);
    final cookie = rig.masters.foodBook.named('Protein cookie')!;
    expect(cookie.food.per100.protein, 20);
    expect(cookie.food.pieceG, 50);
    expect(cookie.summary, startsWith('1 piece (50 g) · 10 g protein'));
    await settle(tester);
    await closeRig(tester, rig);
  });

  testWidgets('values typed before their size is filled in stay when "Values per" changes', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    await tester.pumpWidget(rig.wrap(const Scaffold(body: SizedBox(key: Key('page')))));
    showFoodEditor(tester.element(find.byKey(const Key('page'))), name: 'Granola bar');
    await settle(tester);
    await tester.tap(find.text('1 piece')); // its size isn't filled in
    await tester.pump();
    const label = {'Protein': '24', 'Carbs': '3', 'Fat': '2', 'Calories': '120'};
    for (final MapEntry(key: name, value: typed) in label.entries) {
      await reach(tester, field(name));
      await tester.enterText(field(name), typed);
      await tester.pump();
    }
    await reach(tester, find.text('100 g'), by: -150);
    await tester.tap(find.text('100 g'));
    await tester.pump();
    for (final MapEntry(key: name, value: typed) in label.entries) {
      final c = tester.widget<TextField>(find.widgetWithText(TextField, name, skipOffstage: false)).controller!;
      expect(c.text, typed, reason: name);
    }
    // They are now for 100 g, and kept as that.
    await tester.tap(find.text('Add food'));
    await waitFor(tester, () => rig.masters.foodBook.named('Granola bar') != null);
    final m = rig.masters.foodBook.named('Granola bar')!.food.per100;
    expect([m.protein, m.carbs, m.fat, m.kcal], [24, 3, 2, 120]);
    await settle(tester);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('Foods: other names are found; hidden foods wait at the end; a change can be reset', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await rig.addFood(FoodDraft(name: 'Kimchi', aliases: 'kimchee', protein: 1.1));
      final paneer = rig.masters.foodBook.byId(builtinId('paneer'))!;
      await rig.masters.saveFood(paneer, FoodDraft.of(paneer)..protein = 20);
      final tofu = rig.masters.foodBook.byId(builtinId('tofu'))!;
      await rig.masters.saveFood(tofu, FoodDraft.of(tofu)..hidden = true);
      await until(rig.masters, () => rig.masters.foodBook.changedCount == 1 && rig.masters.foodBook.hiddenCount == 1);
    });
    await tester.pumpWidget(rig.wrap(const FoodsScreen()));
    await settle(tester);
    expect(find.textContaining('1 yours · 1 changed'), findsOneWidget);

    final search = find.widgetWithText(TextField, 'Search foods');
    await tester.enterText(search, 'kimchee');
    await settle(tester);
    expect(find.text('Kimchi'), findsOneWidget);
    expect(find.text('Yours'), findsOneWidget);

    Finder row(String name) => find.descendant(of: find.byType(FoodRow), matching: find.text(name));
    await tester.enterText(search, 'tofu');
    await settle(tester);
    expect(find.text('HIDDEN · 1'), findsOneWidget);
    expect(row('tofu'), findsOneWidget);

    await tester.enterText(search, 'paneer');
    await settle(tester);
    expect(find.text('Changed'), findsOneWidget);
    expect(find.textContaining('20 g protein'), findsOneWidget);

    await tester.longPress(row('paneer'));
    await settle(tester);
    await tester.tap(find.text('Reset to built-in'));
    await waitFor(tester, () => !rig.masters.foodBook.byId(builtinId('paneer'))!.isChanged);
    await settle(tester);
    expect(find.text('Built in'), findsOneWidget);
    expect(find.textContaining('18 g protein'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('Duplicate gives a long name a copy\'s name that fits, and leaves the other names behind',
      (tester) async {
    usePhone(tester);
    const long = 'Homemade paneer tikka wrap with mint chutney and onion rings'; // 60 letters
    const copy = 'Homemade paneer tikka wrap with mint chutney and onio (copy)';
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await rig.addFood(FoodDraft(name: long, aliases: 'tikka wrap, paneer roll', protein: 12));
    });
    await tester.pumpWidget(rig.wrap(const FoodsScreen()));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Search foods'), 'tikka wrap');
    await settle(tester);
    await tester.longPress(find.descendant(of: find.byType(FoodRow), matching: find.text(long)));
    await settle(tester);
    await tester.tap(find.text('Duplicate'));
    await settle(tester);
    expect(find.text('New food'), findsOneWidget);
    expect(find.text(copy), findsOneWidget);
    expect(find.textContaining('There is already a food called'), findsNothing);
    await reach(tester, find.text('OTHER NAMES'));
    final otherNames = find.widgetWithText(TextField, 'With commas between, like chapati, phulka');
    expect(tester.widget<TextField>(otherNames).controller!.text, isEmpty);

    await tester.tap(find.text('Add food'));
    await waitFor(tester, () => rig.masters.foodBook.yoursCount == 2);
    await settle(tester);
    final book = rig.masters.foodBook;
    expect(book.named(copy)!.aliases, isEmpty);
    // The other names still find the food they were given to.
    for (final words in ['tikka wrap', 'paneer roll']) {
      expect(estimateMeal(words, matchers: book.typed)!.parts.single.food.name, long, reason: words);
    }
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('My meals: the editor refuses a name in use and adds up the foods picked', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await rig.addMeal('Protein oats', protein: 30);
    });
    await tester.pumpWidget(rig.wrap(const MyMealsScreen()));
    await settle(tester);
    expect(find.text('Protein oats'), findsOneWidget);
    expect(find.text('Totals only'), findsOneWidget);
    expect(find.text('+ 30 g'), findsOneWidget);

    await tester.tap(find.byTooltip('Add a meal'));
    await settle(tester);
    expect(find.text('New meal'), findsOneWidget);
    final name = find.widgetWithText(TextField, 'Name, like Protein oats');
    await tester.enterText(name, 'protein OATS');
    await tester.pump();
    expect(find.text('You already have a meal called Protein oats'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Egg bowl');
    await tester.pump();

    await tester.tap(find.text('Add food'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Search foods'), 'egg');
    await settle(tester);
    await tester.tap(find.text('egg').last);
    await settle(tester);
    expect(find.text('1 egg'), findsOneWidget);
    await tester.tap(find.byTooltip('More egg'));
    await tester.pump();
    await tester.tap(find.byTooltip('More egg'));
    await tester.pump();
    expect(find.text('2 eggs'), findsOneWidget);
    expect(find.text('13 g protein'), findsOneWidget); // 100 g of egg: 12.6 g

    await tester.tap(find.text('Save meal'));
    await waitFor(tester, () => rig.meals.saved.any((s) => s.description == 'Egg bowl'));
    final bowl = rig.meals.saved.firstWhere((s) => s.description == 'Egg bowl');
    expect(bowl.proteinG, 13);
    await waitFor(tester, () => rig.masters.partsOf(bowl.id).length == 1);
    expect(rig.masters.partsOf(bowl.id).single.foodId, builtinId('egg'));
    await settle(tester);
    expect(find.text('2 eggs'), findsOneWidget); // the list shows its foods
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('the meal sheet adds a food it doesn\'t know, then estimates with it', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    await tester.pumpWidget(rig.wrap(mealPage()));
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'What did you eat?'), 'gimbap');
    await tester.pump();
    expect(find.textContaining('Not in the food list'), findsOneWidget);

    await tester.tap(find.text('Add food'));
    await settle(tester);
    expect(find.text('New food'), findsOneWidget);
    expect(find.text('Gimbap'), findsOneWidget); // the typed words, as its name
    await tester.enterText(field('Protein'), '6');
    await tester.pump();
    await tester.tap(find.text('Add food').last);
    await waitFor(tester, () => rig.masters.foodBook.named('Gimbap') != null);
    await settle(tester);
    expect(find.text('New food'), findsNothing);
    expect(find.textContaining('Estimate: 100 g Gimbap 6 g'), findsOneWidget);
    expect(find.text('Log 6 g'), findsOneWidget);

    await tester.tap(find.text('Log 6 g'));
    await waitFor(tester, () => rig.meals.todayProteinG == 6);
    await settle(tester);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('From my meals logs half of one of your meals', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await rig.addMeal('Protein oats', protein: 30);
    });
    await tester.pumpWidget(rig.wrap(mealPage()));
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.text('From my meals'));
    await settle(tester);
    await tester.tap(find.text('×½'));
    await tester.pump();
    expect(find.text('15 g protein'), findsOneWidget);
    await tester.tap(find.text('Protein oats').last);
    await settle(tester);
    expect(find.text('½ × Protein oats'), findsOneWidget);
    expect(find.text('From my meals: 15 g protein'), findsOneWidget);

    await tester.tap(find.text('Log 15 g'));
    await waitFor(tester, () => rig.meals.todayProteinG == 15);
    await settle(tester);
    expect(rig.meals.logs.single.description, '½ × Protein oats');
    // The saved meal itself is untouched, and half of it isn't saved.
    expect(rig.meals.saved.map((s) => (s.description, s.proteinG)), [('Protein oats', 30)]);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('an estimate\'s foods saved as a meal become one of your meals made of them', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    await tester.pumpWidget(rig.wrap(mealPage()));
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'What did you eat?'), '2 eggs and a roti');
    await tester.pump();
    // Not the switch, which saves the meal with its totals.
    expect(find.text('Save to my meals'), findsOneWidget);
    await tester.tap(find.text('Save these foods as a meal'));
    await settle(tester);
    expect(find.text('New meal'), findsOneWidget);
    expect(find.text('2 eggs'), findsOneWidget);
    expect(find.text('1 roti'), findsOneWidget);
    await tester.tap(find.text('Save meal'));
    await waitFor(tester, () => rig.meals.saved.length == 1);
    final saved = rig.meals.saved.single;
    expect(saved.description, '2 eggs and a roti');
    expect(saved.proteinG, 16); // 12.6 + 3.2
    await waitFor(tester, () => rig.masters.partsOf(saved.id).length == 2);
    await settle(tester);
    expect(find.text('Log 16 g'), findsOneWidget);
    await tester.tap(find.text('Log 16 g'));
    await waitFor(tester, () => rig.meals.todayProteinG == 16);
    await settle(tester);
    expect(rig.meals.saved, hasLength(1)); // not saved twice
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  /// Opens the app with "Protein oats" (32 g) in My meals, logged once
  /// today; returns the log.
  Future<(MastersRig, MealLogRow)> loggedOats(WidgetTester tester) async {
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await rig.addMeal('Protein oats', protein: 32);
      await rig.meals.add(const MealValues(slot: 'Breakfast', description: 'Protein oats', proteinG: 32));
      await until(rig.meals, () => rig.meals.logs.length == 1);
    });
    return (rig, rig.meals.logs.single);
  }

  testWidgets('editing a log of one of your meals leaves the saved meal as it is', (tester) async {
    usePhone(tester);
    final (rig, log) = await loggedOats(tester);
    await tester.pumpWidget(rig.wrap(mealPage(entry: log)));
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(starOn(tester), isTrue); // it is one of my meals
    await tester.enterText(find.widgetWithText(TextField, '32'), '25'); // a smaller bowl today
    await tester.pump();
    await tester.tap(find.text('Save'));
    await waitFor(tester, () => rig.meals.logs.single.proteinG == 25);
    await settle(tester);
    expect(rig.meals.saved.map((s) => (s.description, s.proteinG)), [('Protein oats', 32)]);
    expect(find.text('Meal updated'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('turning Save to my meals on for a meal of that name gives it the new numbers', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await rig.addMeal('Protein oats', protein: 32);
    });
    await tester.pumpWidget(rig.wrap(mealPage()));
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'What did you eat?'), 'Protein oats');
    await tester.pump();
    expect(starOn(tester), isFalse);
    await tester.enterText(find.widgetWithText(TextField, '32'), '40'); // a new recipe
    await tester.pump();
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.text('Log 40 g'));
    await waitFor(tester, () => rig.meals.saved.single.proteinG == 40);
    await settle(tester);
    expect(rig.meals.saved, hasLength(1));
    expect(rig.meals.logs.single.proteinG, 40);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  /// Puts "Protein oats" made of four foods in My meals; returns its id.
  Future<String> oatsOfFoods(MastersRig rig) {
    final book = rig.masters.foodBook;
    return rig.addMeal('Protein oats', parts: [
      for (final food in ['oats', 'milk', 'whey', 'banana']) MealPartDraft.of(book.byId(builtinId(food))!),
    ]);
  }

  testWidgets('turning the star off for one of your meals can be undone, with its foods', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    late String id;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      id = await oatsOfFoods(rig);
    });
    final protein = rig.meals.saved.single.proteinG;
    await tester.pumpWidget(rig.wrap(mealPage()));
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.text('From my meals'));
    await settle(tester);
    await tester.tap(find.text('Protein oats').last);
    await settle(tester);
    expect(starOn(tester), isTrue);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.text('Log $protein g'));
    await waitFor(tester, () => rig.meals.logs.length == 1 && rig.meals.saved.isEmpty);
    await waitFor(tester, () => rig.masters.partsOf(id).isEmpty);
    await settle(tester);
    expect(find.textContaining('removed from my meals'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await waitFor(tester, () => rig.meals.logs.isEmpty && rig.meals.saved.length == 1);
    await waitFor(tester, () => rig.masters.partsOf(id).length == 4);
    expect(rig.meals.saved.single.id, id);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('turning the star off while editing a log can be undone too, with its foods', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    late String id;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      id = await oatsOfFoods(rig);
      final s = rig.meals.saved.single;
      await rig.meals.add(MealValues(slot: 'Breakfast', description: s.description, proteinG: s.proteinG));
      await until(rig.meals, () => rig.meals.logs.length == 1);
    });
    final protein = rig.meals.saved.single.proteinG;
    await tester.pumpWidget(rig.wrap(mealPage(entry: rig.meals.logs.single)));
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(starOn(tester), isTrue);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await waitFor(tester, () => rig.meals.saved.isEmpty && rig.masters.partsOf(id).isEmpty);
    await settle(tester);
    expect(find.text('Meal updated · removed from my meals'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await waitFor(tester, () => rig.meals.saved.length == 1 && rig.masters.partsOf(id).length == 4);
    expect([rig.meals.saved.single.id, rig.meals.saved.single.proteinG], [id, protein]);
    expect(rig.meals.logs, hasLength(1)); // the log itself stays
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('half of a meal with a very long name still logs, emoji and all', (tester) async {
    usePhone(tester);
    final long = 'Protein oats ${'x' * 187}';
    final emoji = '🥣' * 100; // 100 letters, 200 as the database counts them
    expect([long.length, emoji.length], [mealNameMaxLength, mealNameMaxLength]);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await rig.addMeal(long, protein: 30);
      await rig.addMeal(emoji, protein: 20);
    });
    await tester.pumpWidget(rig.wrap(mealPage()));
    for (final (name, half) in [(long, 15), (emoji, 10)]) {
      await tester.tap(find.text('open'));
      await settle(tester);
      await tester.tap(find.text('From my meals'));
      await settle(tester);
      await tester.tap(find.text('×½'));
      await tester.pump();
      await tester.tap(find.text(name).last);
      await settle(tester);
      await tester.tap(find.text('Log $half g'));
      await waitFor(tester, () => rig.meals.logs.any((l) => l.proteinG == half));
      await settle(tester);
    }
    final logged = [for (final l in rig.meals.logs) l.description];
    expect(logged, unorderedEquals([
      '½ × ${long.substring(0, 195)}…', // 200 as the database counts them
      '½ × ${'🥣' * 97}…', // cut between letters, not inside one
    ]));
    expect(logged.every((d) => d.length <= mealNameMaxLength), isTrue);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('copying a meal with a very long name gives a name that fits', (tester) async {
    usePhone(tester);
    final long = 'Protein oats ${'x' * 187}';
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await rig.addMeal(long, protein: 30);
    });
    await tester.pumpWidget(rig.wrap(const Scaffold(body: SizedBox(key: Key('page')))));
    showMealEditor(tester.element(find.byKey(const Key('page'))), meal: rig.meals.saved.single, copy: true);
    await settle(tester);
    final copy = '${long.substring(0, 192)}… (copy)';
    expect(copy.length, mealNameMaxLength);
    expect(find.text(copy), findsOneWidget);
    await tester.tap(find.text('Save meal'));
    await waitFor(tester, () => rig.meals.saved.length == 2);
    await settle(tester);
    expect(rig.meals.saved.map((s) => s.description), containsAll([long, copy]));
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('the meal editor refuses a name too long to keep, and can save again after a failed save',
      (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    await tester.pumpWidget(rig.wrap(const Scaffold(body: SizedBox(key: Key('page')))));
    // A part with no name can't be written, so the first save fails.
    showMealEditor(
      tester.element(find.byKey(const Key('page'))),
      parts: [MealPartDraft(foodId: null, foodName: '', amount: 50, unit: PartUnit.g)],
    );
    await settle(tester);
    final name = find.widgetWithText(TextField, 'Name, like Protein oats');
    await tester.enterText(name, '🥣' * 101); // 101 letters, 202 as the database counts them
    await tester.pump();
    await tester.tap(find.text('Save meal'));
    await settle(tester);
    expect(find.text('At most 200 letters'), findsWidgets);

    await tester.enterText(name, 'Mystery bowl');
    await tester.pump();
    await tester.tap(find.text('Save meal'));
    await settle(tester);
    expect(find.text("Couldn't save the meal"), findsOneWidget);
    expect(rig.meals.saved, isEmpty);
    expect(find.text('New meal'), findsOneWidget); // still open

    await tester.tap(find.text('Totals only'));
    await tester.pump();
    await tester.tap(find.text('Save meal'));
    await waitFor(tester, () => rig.meals.saved.length == 1);
    await settle(tester);
    expect(rig.meals.saved.single.description, 'Mystery bowl');
    expect(find.text('New meal'), findsNothing);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('the food editor can save again after a failed save, and refuses other names too long to keep',
      (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open(repository: _FailsOnce.new));
    await tester.pumpWidget(rig.wrap(const Scaffold(body: SizedBox(key: Key('page')))));
    showFoodEditor(tester.element(find.byKey(const Key('page'))), from: FoodDraft(name: 'Trail mix', protein: 15));
    await settle(tester);
    await tester.tap(find.text('Add food'));
    await waitFor(tester, () => find.text("Couldn't save the food").evaluate().isNotEmpty);
    expect(find.text('New food'), findsOneWidget); // still open, with what was typed
    expect(rig.masters.foodBook.named('Trail mix'), isNull);

    // 40 names fit the field, but each comma is kept with a space after it.
    final many = [for (var i = 0; i < 40; i++) 'n${'$i'.padLeft(3, '0')}'].join(',');
    final otherNames = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'With commas between, like chapati, phulka',
    );
    await reach(tester, find.text('OTHER NAMES'));
    await tester.enterText(otherNames, many);
    await tester.pump();
    await tester.tap(find.text('Add food'));
    await settle(tester);
    final tooLong = find.descendant(of: find.byType(FoodEditor), matching: find.text('At most 200 letters in all'));
    expect(tooLong, findsOneWidget);

    await tester.enterText(otherNames, 'gorp, scroggin');
    await tester.pump();
    expect(tooLong, findsNothing); // gone as you type
    await tester.tap(find.text('Add food'));
    await waitFor(tester, () => rig.masters.foodBook.named('Trail mix') != null);
    await settle(tester);
    expect(rig.masters.foodBook.named('Trail mix')!.aliases, ['gorp', 'scroggin']);
    expect(find.text('New food'), findsNothing);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('Foods finds built-in foods by their everyday words', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    await tester.pumpWidget(rig.wrap(const FoodsScreen()));
    await settle(tester);
    Finder row(String name) => find.descendant(of: find.byType(FoodRow), matching: find.text(name));
    final search = find.widgetWithText(TextField, 'Search foods');
    await tester.enterText(search, 'dahi');
    await settle(tester);
    expect(row('curd'), findsOneWidget);
    await tester.enterText(search, 'Chapati');
    await settle(tester);
    expect(row('roti'), findsOneWidget);
    expect(find.text('Not the one you meant?'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('a food of small pieces goes into a meal as a serving and counts in whole pieces', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    await tester.pumpWidget(rig.wrap(const Scaffold(body: SizedBox(key: Key('page')))));
    showMealEditor(tester.element(find.byKey(const Key('page'))), name: 'Trail mix');
    await settle(tester);
    await tester.tap(find.text('Add food'));
    await settle(tester);
    // The food picker finds raisins by their everyday word too.
    await tester.enterText(find.widgetWithText(TextField, 'Search foods'), 'kishmish');
    await settle(tester);
    await tester.tap(find.text('raisins'));
    await settle(tester);
    expect(find.text('1 serving of raisins'), findsOneWidget);
    // Serving, then grams, then pieces: 15 g is 33 whole raisins.
    await tester.tap(find.text('serving'));
    await tester.pump();
    await tester.tap(find.text('g'));
    await tester.pump();
    expect(find.text('33 raisins'), findsOneWidget);
    await tester.tap(find.byTooltip('More raisins'));
    await tester.pump();
    expect(find.text('34 raisins'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('TalkBack reads each switch of the food editor with its name', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(rig.wrap(const Scaffold(body: SizedBox(key: Key('page')))));
    showFoodEditor(tester.element(find.byKey(const Key('page'))), name: 'Kombucha');
    await settle(tester);
    final drink = find.bySemanticsLabel(RegExp(r'^A drink\b'));
    expect(drink, findsOneWidget);
    expect(tester.getSemantics(drink), isSemantics(hasToggledState: true, isToggled: false, hasTapAction: true));
    await tester.tap(drink);
    await tester.pump();
    expect(tester.getSemantics(drink), isSemantics(isToggled: true));
    await reach(tester, find.text('Hide it'));
    final hide = find.bySemanticsLabel(RegExp(r'^Hide it\b'));
    expect(hide, findsOneWidget);
    expect(tester.getSemantics(hide), isSemantics(hasToggledState: true, isToggled: false, hasTapAction: true));
    semantics.dispose();
    await closeRig(tester, rig);
  });

  testWidgets('TalkBack reads the meal sheet\'s protein buttons and its star with their names', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(rig.wrap(mealPage()));
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'What did you eat?'), 'Gimbap');
    await tester.pump();
    final less = find.bySemanticsLabel('Less protein'), more = find.bySemanticsLabel('More protein');
    expect(less, findsOneWidget);
    expect(more, findsOneWidget);
    for (final tip in ['Less protein', 'More protein']) {
      expect(find.byWidgetPredicate((w) => w is Tooltip && w.message == tip), findsOneWidget, reason: tip);
    }
    await tester.tap(more);
    await tester.tap(more);
    await tester.tap(less);
    await tester.pump();
    expect(find.text('Log 1 g'), findsOneWidget);

    final star = find.bySemanticsLabel(RegExp(r'^Save to my meals\b'));
    expect(star, findsOneWidget);
    expect(tester.getSemantics(star), isSemantics(hasToggledState: true, isToggled: false, hasTapAction: true));
    await tester.tap(star);
    await tester.pump();
    expect(tester.getSemantics(star), isSemantics(isToggled: true));
    expect(starOn(tester), isTrue);
    semantics.dispose();
    await closeRig(tester, rig);
  });

  // Last in the file: the app's fonts, loaded from here on, stay for the
  // rest of it.
  testWidgets('values that weigh more than the food are refused, said in full at twice the text size',
      (tester) async {
    usePhone(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    await tester.pumpWidget(rig.wrap(const Scaffold(body: SizedBox(key: Key('page')))));
    await tester.runAsync(GoogleFonts.pendingFonts);
    showFoodEditor(tester.element(find.byKey(const Key('page'))), name: 'Oat bar');
    await settle(tester);
    // A label's values per 100 g, typed for one 60 g serving.
    await reach(tester, find.text('1 serving'));
    await tester.tap(find.text('1 serving'));
    await tester.pump();
    for (final (name, typed) in [('Protein', '33'), ('Carbs', '37'), ('Fat', '12')]) {
      await reach(tester, field(name));
      await tester.enterText(field(name), typed);
      await tester.pump();
    }
    await reach(tester, find.text('ONE SERVING'));
    await tester.enterText(field('Size').first, '60');
    await tester.pump();
    await tester.tap(find.text('Add food'));
    await settle(tester);
    final said = find.descendant(
      of: find.byType(FoodEditor),
      matching: find.text('Protein, carbs and fat weigh more than the food'),
    );
    await reach(tester, said, by: -150);
    expectNotCut(said, 'under protein');
    expect(rig.masters.foodBook.named('Oat bar'), isNull);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('the meal sheet\'s meal chips and its protein show whole at twice the text size', (tester) async {
    usePhone(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    await tester.pumpWidget(rig.wrap(mealPage()));
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.runAsync(GoogleFonts.pendingFonts); // the sheet's numbers too
    await settle(tester);
    for (final slot in ['Breakfast', 'Lunch', 'Snack']) {
      expectNotCut(find.text(slot), 'the $slot chip');
    }
    // Still one row, which scrolls sideways, so the sheet stays short.
    expect(tester.getCenter(find.text('Other')).dy, tester.getCenter(find.text('Breakfast')).dy);
    // The most protein a meal can have, as large as the rest of the text.
    final protein = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == '0');
    await tester.enterText(protein, '999');
    await tester.pump();
    final number = tester.state<ScrollableState>(find.descendant(of: protein, matching: find.byType(Scrollable)));
    expect(number.position.maxScrollExtent, 0, reason: 'the protein number is cut');
    expectNotCut(protein, 'the protein');
    expect(find.text('Log 999 g'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  for (final (scale, typed) in [(1.0, _food60), (2.0, _food40)]) {
    testWidgets('a long search that finds no food offers to add it, wrapped to fit, at text size $scale',
        (tester) async {
      expect([_food60.length, _food40.length], [foodNameMaxLength, 40]);
      usePhone(tester);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      late MastersRig rig;
      await tester.runAsync(() async => rig = await MastersRig.open());
      await tester.pumpWidget(rig.wrap(const FoodsScreen()));
      await tester.runAsync(GoogleFonts.pendingFonts);
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Search foods'), typed);
      await settle(tester);
      expect(tester.takeException(), isNull, reason: 'Foods');
      final add = find.widgetWithText(TallPill, 'Add "$typed"');
      expect(add, findsOneWidget);
      expectNotCut(add, 'Add in Foods');

      // The meal editor's food picker offers a new food by the same words.
      await tester.pumpWidget(rig.wrap(const Scaffold(body: SizedBox(key: Key('page')))));
      showFoodPicker(tester.element(find.byKey(const Key('page'))));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Search foods'), typed);
      await settle(tester);
      expect(tester.takeException(), isNull, reason: 'the food picker');
      final newFood = find.widgetWithText(TallPill, 'New food "$typed"');
      expect(newFood, findsOneWidget);
      expectNotCut(newFood, 'New food in the food picker');
      await closeRig(tester, rig);
    });
  }
}
