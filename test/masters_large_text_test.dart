/// Masters, Foods and My meals at the largest text size the phone offers,
/// on its 412 dp wide screen: the lists, their quick changes, the food and
/// meal editors, the food picker, From my meals, and the meal sheet with an
/// estimate. It uses the app's own fonts, as the phone does: the test font
/// draws every letter a full square wide, so it would overflow where the
/// phone never does. It lives in its own file because loaded fonts stay for
/// the rest of a file.
library;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/bits.dart' show PillButton;
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/features/interviews/interview_widgets.dart' show ChoicePill, TallPill;
import 'package:ojastrack/features/masters/food_editor.dart';
import 'package:ojastrack/features/masters/food_writes.dart';
import 'package:ojastrack/features/masters/foods_screen.dart';
import 'package:ojastrack/features/masters/masters_screen.dart';
import 'package:ojastrack/features/masters/meal_editor.dart';
import 'package:ojastrack/features/masters/my_meals_screen.dart';
import 'package:ojastrack/features/meals/meal_sheets.dart';

import 'support/interviews_rig.dart' show settle;
import 'support/masters_rig.dart';

const _kimchi = 'Homemade napa cabbage kimchi with radish';
const _brunch = 'Kimchi eggs for a long and lazy Sunday breakfast with friends';

/// The list in the sheet on top, found through its ListView so that it is
/// still found when the rows it starts with have scrolled away.
Finder _listInTopSheet() => find
    .descendant(
      of: find.descendant(of: find.byType(BottomSheet).last, matching: find.byType(ListView)).first,
      matching: find.byType(Scrollable),
    )
    .first;

/// Closes the sheet or dialog that [inIt] is in.
Future<void> _close(WidgetTester tester, Finder inIt) async {
  Navigator.of(tester.element(inIt.first)).pop();
  await settle(tester);
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('Masters, its lists and their editors fit twice the text size', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      final kimchi = await rig.addFood(FoodDraft(
        name: _kimchi,
        aliases: 'kimchee',
        protein: 1.1,
        servingG: 150,
        servingWord: 'small bowl',
      ));
      final egg = rig.masters.foodBook.byId(builtinId('egg'))!;
      await rig.addMeal(
        _brunch,
        parts: [MealPartDraft.of(kimchi), MealPartDraft.of(egg, amount: 2)],
        slot: 'Breakfast',
      );
      await rig.addMeal('Protein oats', protein: 30);
    });
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final sheetPills = find.descendant(of: find.byType(BottomSheet), matching: find.byType(TallPill));

    await tester.pumpWidget(rig.wrap(const MastersScreen()));
    await tester.runAsync(GoogleFonts.pendingFonts);
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the hub');
    expect(find.text('Foods'), findsOneWidget);
    expect(find.textContaining('built in · 1 yours'), findsOneWidget);
    expect(find.textContaining('2 saved · 1 made of foods'), findsOneWidget);

    // Foods, with a long name of yours.
    await tester.tap(find.text('Foods'));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the list of foods');
    // The groups keep their counts.
    expect(
      find.descendant(of: find.byType(ChoicePill), matching: find.textContaining('Grains & breads · ')),
      findsOneWidget,
    );
    expectNotCut(find.byType(ChoicePill), 'the groups of foods');
    final foods = listIn(FoodsScreen);
    await scrollThrough(tester, foods, 'the list of foods');
    await backToTop(tester, foods);
    // Foods of yours with no group wait at the end, under Other.
    await tester.enterText(find.widgetWithText(TextField, 'Search foods'), 'kimchee');
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'a long name of yours');
    final mine = find.descendant(of: find.byType(FoodRow), matching: find.text(_kimchi));
    expect(mine, findsOneWidget);

    // Your food's editor, then a name another food has.
    await tester.tap(mine);
    await settle(tester);
    expect(find.text('Edit food'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the editor of your food');
    await scrollThrough(tester, listIn(FoodEditor), 'the editor of your food');
    await backToTop(tester, listIn(FoodEditor));
    await tester.enterText(find.widgetWithText(TextField, _kimchi), 'Egg');
    await settle(tester);
    final taken = find.text('There is already a food called egg');
    expect(taken, findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'a name another food has');
    expectNotCut(taken, 'a name another food has');
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);

    // A built-in food's quick changes and editor.
    await tester.enterText(find.widgetWithText(TextField, 'Search foods'), 'egg');
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the foods found');
    final egg = find.descendant(of: find.byType(FoodRow), matching: find.text('egg'));
    await tester.longPress(egg);
    await settle(tester);
    expect(find.text('Duplicate'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the quick changes of a food');
    expectNotCut(sheetPills, 'the quick changes of a food');
    await _close(tester, find.text('Duplicate'));
    await tester.tap(egg);
    await settle(tester);
    expect(find.text('Edit food'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the editor of a built-in food');
    await scrollThrough(tester, listIn(FoodEditor), 'the editor of a built-in food');
    await backToTop(tester, listIn(FoodEditor));
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    await backToTop(tester, foods);
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);

    // My meals: each log pill goes under its meal's name, which keeps the
    // name wide enough to read.
    await tester.tap(find.text('My meals'));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'my meals');
    final meals = listIn(MyMealsScreen);
    await scrollThrough(tester, meals, 'my meals');
    await backToTop(tester, meals);
    final oats = find.text('Protein oats');
    await tester.scrollUntilVisible(oats, 300, scrollable: meals);
    await settle(tester);
    expect(
      tester.getTopLeft(find.widgetWithText(PillButton, '+ 30 g')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(oats).dy),
    );
    await backToTop(tester, meals);
    await tester.longPress(find.text(_brunch));
    await settle(tester);
    expect(find.text('Log now'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the quick changes of a meal');
    expectNotCut(sheetPills, 'the quick changes of a meal');
    await _close(tester, find.text('Log now'));

    // The editor of a meal made of foods, and the food picker behind its
    // Add food.
    await tester.tap(find.text(_brunch));
    await settle(tester);
    expect(find.text('Edit meal'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the meal editor');
    final editor = listIn(MealEditor);
    await scrollThrough(tester, editor, 'the meal editor');
    await backToTop(tester, editor);
    final addFood = find.widgetWithText(TallPill, 'Add food');
    await tester.scrollUntilVisible(addFood, 300, scrollable: editor);
    await settle(tester);
    await tester.tap(addFood);
    await settle(tester);
    expect(find.text('Add a food'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the food picker');
    await scrollThrough(tester, _listInTopSheet(), 'the food picker');
    await _close(tester, find.text('Add a food'));
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    await backToTop(tester, meals);
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);

    // The meal sheet: From my meals, and an estimate with a food it doesn't
    // know, which offers Add food and saving the foods as one of your meals.
    await tester.pumpWidget(opener(rig, 'log', (context) => showMealEntrySheet(context)));
    await settle(tester);
    await tester.tap(find.text('log'));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the meal sheet');
    await tester.tap(find.text('From my meals'));
    await settle(tester);
    expect(find.text('From my meals'), findsNWidgets(2), reason: 'the picker on the sheet');
    expect(tester.takeException(), isNull, reason: 'From my meals');
    await scrollThrough(tester, _listInTopSheet(), 'From my meals');
    await _close(tester, find.text(_brunch));
    await tester.enterText(find.widgetWithText(TextField, 'What did you eat?'), 'egg and 2 roti and zorble');
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the estimate');
    final actions = find.ancestor(of: find.text('Add food'), matching: find.byType(Wrap)).first;
    expect(find.descendant(of: actions, matching: find.byWidgetPredicate((w) => w is TextButton)), findsNWidgets(2));
    expectNotCut(actions, 'what the estimate offers');
    await scrollThrough(
      tester,
      find.ancestor(of: find.widgetWithText(TextField, 'What did you eat?'), matching: find.byType(Scrollable)).first,
      'the meal sheet with an estimate',
    );

    await closeRig(tester, rig);
  });
}
