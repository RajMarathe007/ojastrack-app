/// Masters, Foods and My meals at the largest text size the phone offers,
/// on its 412 dp wide screen. It uses the app's own fonts, as the phone
/// does: the test font draws every letter a full square wide, so it would
/// overflow where the phone never does. It lives in its own file because
/// loaded fonts stay for the rest of a file.
library;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/features/masters/food_writes.dart';
import 'package:ojastrack/features/masters/foods_screen.dart';
import 'package:ojastrack/features/masters/masters_screen.dart';

import 'support/interviews_rig.dart' show settle;
import 'support/masters_rig.dart';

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
        name: 'Homemade napa cabbage kimchi with radish',
        aliases: 'kimchee',
        protein: 1.1,
        servingG: 150,
        servingWord: 'small bowl',
      ));
      final egg = rig.masters.foodBook.byId(builtinId('egg'))!;
      await rig.addMeal(
        'Kimchi eggs for a long and lazy Sunday breakfast with friends',
        parts: [MealPartDraft.of(kimchi), MealPartDraft.of(egg, amount: 2)],
        slot: 'Breakfast',
      );
      await rig.addMeal('Protein oats', protein: 30);
    });
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(rig.wrap(const MastersScreen()));
    await tester.runAsync(GoogleFonts.pendingFonts);
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the hub');
    expect(find.text('Foods'), findsOneWidget);
    expect(find.textContaining('built in · 1 yours'), findsOneWidget);
    expect(find.textContaining('2 saved · 1 made of foods'), findsOneWidget);

    // Foods, with a long name of yours, and the editor of a built-in food.
    await tester.tap(find.text('Foods'));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the list of foods');
    // Foods of yours with no group wait at the end, under Other.
    await tester.enterText(find.widgetWithText(TextField, 'Search foods'), 'kimchee');
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'a long name of yours');
    expect(find.descendant(of: find.byType(FoodRow), matching: find.text('Homemade napa cabbage kimchi with radish')),
        findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Search foods'), 'egg');
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the foods found');
    await tester.tap(find.descendant(of: find.byType(FoodRow), matching: find.text('egg')));
    await settle(tester);
    expect(find.text('Edit food'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the food editor');
    await tester.drag(find.text('VALUES PER'), const Offset(0, -1600));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the food editor, further down');
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);

    // My meals, and the editor of a meal made of foods.
    await tester.tap(find.text('My meals'));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'my meals');
    await tester.tap(find.text('Kimchi eggs for a long and lazy Sunday breakfast with friends'));
    await settle(tester);
    expect(find.text('Edit meal'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the meal editor');
    await tester.drag(find.text('USUALLY EATEN AT'), const Offset(0, -1600));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the meal editor, further down');

    await closeRig(tester, rig);
  });
}
