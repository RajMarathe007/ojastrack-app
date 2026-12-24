import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/features/masters/food_editor.dart';
import 'package:ojastrack/features/masters/food_writes.dart';
import 'package:ojastrack/features/masters/foods_screen.dart';
import 'package:ojastrack/features/masters/my_meals_screen.dart';
import 'package:ojastrack/features/meals/meal_sheets.dart';

import 'support/interviews_rig.dart' show settle, until, waitFor;
import 'support/masters_rig.dart';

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

  /// A page with a button that opens the meal sheet.
  Widget mealPage() => Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(onPressed: () => showMealEntrySheet(context), child: const Text('open')),
          ),
        ),
      );

  Finder field(String label) => find.widgetWithText(TextField, label);

  /// Scrolls the open food editor until [finder] shows.
  Future<void> reach(WidgetTester tester, Finder finder) => tester.scrollUntilVisible(
        finder,
        150,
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

  testWidgets('an estimate saved as a combination becomes one of your meals made of its foods', (tester) async {
    usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async => rig = await MastersRig.open());
    await tester.pumpWidget(rig.wrap(mealPage()));
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'What did you eat?'), '2 eggs and a roti');
    await tester.pump();
    await tester.tap(find.text('Save as combination'));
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
}
