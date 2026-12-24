/// Masters lists: a meal made of foods or a routine with items deleted from
/// each place that offers it, and Undo bringing back exactly what went with
/// it; a copied routine taken back with Undo; the headings screen readers
/// jump between; the one-tap water wording; a water size that couldn't be
/// saved; the Plan tab's two kinds of routine told apart; the My meals log
/// pill's name; and the hub's counts, easy to read in every look.
library;

import 'dart:math' as math;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/theme/tokens.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/widgets/glass_card.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/domain/routines.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/fuel/fuel_screen.dart';
import 'package:ojastrack/features/interviews/interview_widgets.dart' show TallPill;
import 'package:ojastrack/features/masters/food_writes.dart';
import 'package:ojastrack/features/masters/masters_screen.dart';
import 'package:ojastrack/features/masters/my_meals_screen.dart';
import 'package:ojastrack/features/masters/routine_writes.dart';
import 'package:ojastrack/features/masters/routines_screen.dart';
import 'package:ojastrack/features/masters/water_size_editor.dart';
import 'package:ojastrack/features/masters/water_size_writes.dart';
import 'package:ojastrack/features/masters/water_sizes_screen.dart';
import 'package:ojastrack/features/plan/plan_screen.dart';

import 'support/interviews_rig.dart' show settle, until, waitFor;
import 'support/masters_rig.dart';

const _plate = 'Paneer roti plate';
const _gym = 'Gym day';

/// When a part or an item was taken out, long before the delete that Undo
/// takes back.
final _longAgo = DateTime(2026, 1, 1);

void _usePhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// A meal of paneer, rotis and dal, the dal taken out of it long ago.
/// Returns its id.
Future<String> _addPlate(MastersRig rig) async {
  final book = rig.masters.foodBook;
  final id = await rig.addMeal(_plate, parts: [
    MealPartDraft.of(book.byId(builtinId('paneer'))!),
    MealPartDraft.of(book.byId(builtinId('roti'))!, amount: 2),
    MealPartDraft.of(book.byId(builtinId('dal'))!),
  ]);
  final dal = rig.masters.partsOf(id).singleWhere((p) => p.foodId == builtinId('dal'));
  await (rig.db.update(rig.db.savedMealParts)..where((p) => p.id.equals(dal.id)))
      .write(SavedMealPartsCompanion(deletedAt: Value(_longAgo), updatedAt: Value(_longAgo)));
  await until(rig.masters, () => rig.masters.partsOf(id).length == 2);
  return id;
}

/// When each part of the meal [id] was deleted (null: it is in the meal),
/// by its food.
Future<Map<String?, int?>> _partsOf(MastersRig rig, String id) async => {
      for (final p in await (rig.db.select(rig.db.savedMealParts)..where((p) => p.savedMealId.equals(id))).get())
        p.foodId: p.deletedAt?.millisecondsSinceEpoch,
    };

/// A routine of a warm-up, lifting and a stretch, the stretch taken out of
/// it long ago. Returns its id.
Future<String> _addGymDay(MastersRig rig) async {
  RoutineItemDraft item(String title, int start) =>
      RoutineItemDraft(title: title, category: KCategory.workout, startMin: start, minutes: 20);
  final id = await rig.masters.saveRoutineForm(
    null,
    RoutineForm(name: _gym, items: [item('Warm up', 17 * 60), item('Lift', 17 * 60 + 20), item('Stretch', 18 * 60)]),
  );
  await until(rig.masters, () => rig.masters.itemsOf(id).length == 3);
  final stretch = rig.masters.itemsOf(id).singleWhere((i) => i.title == 'Stretch');
  await (rig.db.update(rig.db.routineItems)..where((i) => i.id.equals(stretch.id)))
      .write(RoutineItemsCompanion(deletedAt: Value(_longAgo), updatedAt: Value(_longAgo)));
  await until(rig.masters, () => rig.masters.itemsOf(id).length == 2);
  return id;
}

/// The contrast of [a] and [b] as WCAG counts it, from 1 to 21. Small text
/// wants 4.5 or more.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// When each item of the routine [id] was deleted (null: it is in the
/// routine), by its title.
Future<Map<String, int?>> _itemsOf(MastersRig rig, String id) async => {
      for (final i in await (rig.db.select(rig.db.routineItems)..where((i) => i.routineId.equals(id))).get())
        i.title: i.deletedAt?.millisecondsSinceEpoch,
    };

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  group('deleting a meal made of foods, then Undo', () {
    Future<void> deleteAndUndo(
      WidgetTester tester, {
      required Widget screen,
      required Future<void> Function(MastersRig rig, String id) delete,
      required String snack,
    }) async {
      _usePhone(tester);
      late MastersRig rig;
      late String id;
      await tester.runAsync(() async {
        rig = await MastersRig.open();
        await addProfile(rig);
        id = await _addPlate(rig);
      });
      await tester.pumpWidget(rig.wrap(screen));
      await settle(tester);
      await delete(rig, id);
      await waitFor(tester, () => rig.meals.saved.isEmpty);
      await settle(tester);
      expect(find.text(snack), findsOneWidget);
      final gone = (await tester.runAsync(() => _partsOf(rig, id)))!;
      expect(gone.values.every((at) => at != null), isTrue, reason: 'the meal goes with its parts');

      await tester.tap(find.text('Undo'));
      await waitFor(tester, () => rig.meals.saved.length == 1 && rig.masters.partsOf(id).length == 2);
      await settle(tester);
      expect(find.text(_plate), findsWidgets);
      final back = (await tester.runAsync(() => _partsOf(rig, id)))!;
      expect(back[builtinId('paneer')], isNull);
      expect(back[builtinId('roti')], isNull);
      expect(back[builtinId('dal')], _longAgo.millisecondsSinceEpoch, reason: 'taken out before, it stays out');
      expect(tester.takeException(), isNull);
      await closeRig(tester, rig);
    }

    testWidgets('My meals: swiped away', (tester) async {
      await deleteAndUndo(
        tester,
        screen: const MyMealsScreen(),
        delete: (rig, id) async {
          await tester.drag(find.text(_plate), const Offset(-600, 0));
          await settle(tester);
        },
        snack: 'Deleted $_plate',
      );
    });

    testWidgets('My meals: Delete in its quick changes', (tester) async {
      await deleteAndUndo(
        tester,
        screen: const MyMealsScreen(),
        delete: (rig, id) async {
          await tester.longPress(find.text(_plate));
          await settle(tester);
          await tester.tap(find.text('Delete'));
          await settle(tester);
        },
        snack: 'Deleted $_plate',
      );
    });

    testWidgets("Fuel's My meals card: swiped away", (tester) async {
      FuelScreen.view.value = FuelView.meals;
      addTearDown(() => FuelScreen.view.value = FuelView.water);
      await deleteAndUndo(
        tester,
        screen: const Scaffold(body: FuelScreen()),
        delete: (rig, id) async {
          final row = find.byKey(ValueKey('saved-$id'));
          await tester.scrollUntilVisible(row, 300, scrollable: find.byType(Scrollable).first);
          await settle(tester);
          await tester.drag(row, const Offset(-600, 0));
          await settle(tester);
        },
        snack: 'Removed from my meals',
      );
    });
  });

  group('deleting a routine with items, then Undo', () {
    for (final (how, longPress) in [('swiped away', false), ('Delete in its quick changes', true)]) {
      testWidgets(how, (tester) async {
        _usePhone(tester);
        late MastersRig rig;
        late String id;
        await tester.runAsync(() async {
          rig = await MastersRig.open();
          id = await _addGymDay(rig);
        });
        await tester.pumpWidget(rig.wrap(const RoutinesScreen()));
        await settle(tester);
        if (longPress) {
          await tester.longPress(find.text(_gym));
          await settle(tester);
          await tester.tap(find.text('Delete'));
        } else {
          await tester.drag(find.text(_gym), const Offset(-600, 0));
        }
        await settle(tester);
        await waitFor(tester, () => rig.masters.routines.isEmpty);
        await settle(tester);
        expect(find.text('Deleted $_gym'), findsOneWidget);
        expect((await tester.runAsync(() => _itemsOf(rig, id)))!.values.every((at) => at != null), isTrue);

        await tester.tap(find.text('Undo'));
        await waitFor(tester, () => rig.masters.routines.length == 1 && rig.masters.itemsOf(id).length == 2);
        await settle(tester);
        expect(find.text(_gym), findsOneWidget);
        final back = (await tester.runAsync(() => _itemsOf(rig, id)))!;
        expect(back['Warm up'], isNull);
        expect(back['Lift'], isNull);
        expect(back['Stretch'], _longAgo.millisecondsSinceEpoch, reason: 'taken out before, it stays out');
        expect(tester.takeException(), isNull);
        await closeRig(tester, rig);
      });
    }
  });

  testWidgets('a routine copied from its quick changes goes again with Undo', (tester) async {
    _usePhone(tester);
    late MastersRig rig;
    late String id;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      id = await _addGymDay(rig);
    });
    await tester.pumpWidget(rig.wrap(const RoutinesScreen()));
    await settle(tester);
    await tester.longPress(find.text(_gym));
    await settle(tester);
    await tester.tap(find.text('Duplicate'));
    await waitFor(tester, () => rig.masters.routines.length == 2);
    await settle(tester);
    expect(find.text('Copied $_gym'), findsOneWidget);
    final copy = rig.masters.routines.singleWhere((r) => r.id != id);
    expect(rig.masters.itemsOf(copy.id), hasLength(2));

    await tester.tap(find.text('Undo'));
    await waitFor(tester, () => rig.masters.routines.length == 1);
    await settle(tester);
    expect(rig.masters.routines.single.id, id);
    expect(rig.masters.routineById(copy.id), isNull);
    expect(find.text(copy.name), findsNothing);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets('Water sizes: titles, group labels and field labels are headings; one tap is named as it shows',
      (tester) async {
    _usePhone(tester);
    final semantics = tester.ensureSemantics();
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      await rig.masters.saveWaterSizeForOneTap(null, WaterSizeForm(name: 'Steel bottle', ml: 750));
      await until(rig.masters, () => rig.masters.waterSizes.oneTapMl == 750);
    });
    await tester.pumpWidget(rig.wrap(const WaterSizesScreen()));
    await settle(tester);
    expect(tester.getSemantics(find.text('Water sizes')), isSemantics(isHeader: true));
    expect(tester.getSemantics(find.text('IN THE LOG WATER SHEET · 7')), isSemantics(isHeader: true));
    // The alert's and the widget's button read "+750 ml"; none says "Drank water".
    expect(
      find.text('The "+750 ml" button on the home-screen widget and on water alerts, and saying "drank water", '
          'add it. Tap the round mark beside a size to change it.'),
      findsOneWidget,
    );
    expect(find.textContaining('Drank water'), findsNothing);

    await tester.tap(find.text('Steel bottle'));
    await settle(tester);
    expect(find.byType(WaterSizeEditor), findsOneWidget);
    expect(tester.getSemantics(find.text('AMOUNT')), isSemantics(isHeader: true));
    final oneTap = find.text('The widget and water alerts show "+750 ml" for it, and saying "drank water" adds it');
    await tester.scrollUntilVisible(oneTap, 200, scrollable: listIn(WaterSizeEditor));
    expect(oneTap, findsOneWidget);
    expect(find.textContaining('Drank water'), findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await closeRig(tester, rig);
  });

  testWidgets("a water size that couldn't be saved says so, and Save works again", (tester) async {
    _usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      // The first try is refused, as on a phone with no room left.
      await rig.db.customStatement(
          "CREATE TRIGGER refuse BEFORE INSERT ON water_presets BEGIN SELECT RAISE(ABORT, 'no room'); END");
    });
    await tester.pumpWidget(opener(rig, 'new', (context) => showWaterSizeEditor(context, name: 'Steel bottle')));
    await settle(tester);
    await tester.tap(find.text('new'));
    await settle(tester);
    final add = find.widgetWithText(TallPill, 'Add size');
    await tester.tap(add);
    await waitFor(tester, () => find.text("Couldn't save the size").evaluate().isNotEmpty);
    expect(find.byType(WaterSizeEditor), findsOneWidget, reason: 'the editor stays, with what was typed');
    expect(rig.masters.waterSizes.yoursCount, 0);

    await tester.runAsync(() => rig.db.customStatement('DROP TRIGGER refuse'));
    await tester.tap(add);
    await waitFor(tester, () => rig.masters.waterSizes.yoursCount == 1);
    await settle(tester);
    expect(find.byType(WaterSizeEditor), findsNothing);
    expect(find.text('Added Steel bottle'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });

  testWidgets("the Plan tab's Routines button has a tooltip, and the card of repeats has a name of its own",
      (tester) async {
    _usePhone(tester);
    final semantics = tester.ensureSemantics();
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      await rig.today.addActivity(ActivitiesCompanion.insert(
        title: 'Morning run',
        category: KCategory.workout,
        startMin: 6 * 60,
        durationMin: 40,
        repeat: RepeatKind.days,
      ));
      await until(rig.today, () => rig.today.activities.length == 1);
    });
    await tester.pumpWidget(rig.wrap(const Scaffold(body: PlanScreen())));
    await settle(tester);
    // Its icon says it to screen readers, so the tooltip is for the eye
    // only, which find.byTooltip can't see.
    final button = find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Routines');
    expect(button, findsOneWidget);
    // Only the button is called Routines; the card says what it shows.
    expect(find.bySemanticsLabel('Routines'), findsOneWidget);
    final card = find.text('How your activities repeat');
    await tester.scrollUntilVisible(card, 300, scrollable: listIn(PlanScreen));
    expect(card, findsOneWidget);
    expect(find.text('Routines'), findsNothing);
    await tester.scrollUntilVisible(button, -300, scrollable: listIn(PlanScreen));
    await tester.tap(button);
    await settle(tester);
    expect(find.byType(RoutinesScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await closeRig(tester, rig);
  });

  testWidgets('the log pill of a meal says which meal it logs, in My meals and on Fuel', (tester) async {
    _usePhone(tester);
    final semantics = tester.ensureSemantics();
    FuelScreen.view.value = FuelView.meals;
    addTearDown(() => FuelScreen.view.value = FuelView.water);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      await rig.addMeal('Protein oats', protein: 30);
    });
    const label = 'Log Protein oats, 30 g protein';
    await tester.pumpWidget(rig.wrap(const MyMealsScreen()));
    await settle(tester);
    expect(find.bySemanticsLabel(label), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(label));
    await waitFor(tester, () => rig.meals.logsOn(rig.meals.today).length == 1);
    expect(rig.meals.logsOn(rig.meals.today).single.proteinG, 30);

    await tester.pumpWidget(rig.wrap(const Scaffold(body: FuelScreen())));
    await settle(tester);
    final pill = find.bySemanticsLabel(label);
    await tester.scrollUntilVisible(pill, 300, scrollable: find.byType(Scrollable).first);
    expect(pill, findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await closeRig(tester, rig);
  });

  testWidgets("the hub's counts are easy to read in every look, each marked in its list's colour", (tester) async {
    _usePhone(tester);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
    });
    final looks = [
      for (final phase in DayPhase.values) (ThemePack.livingSky, phase),
      for (final pack in [ThemePack.aurora, ThemePack.amoled, ThemePack.paper]) (pack, DayPhase.day),
    ];
    for (final (pack, phase) in looks) {
      final look = '${pack.name}, ${phase.name}';
      await tester.pumpWidget(rig.wrap(Theme(data: ojasTheme(pack, phase), child: const MastersScreen())));
      await settle(tester);
      await backToTop(tester, listIn(MastersScreen));
      final context = tester.element(find.byType(MastersScreen));
      final k = context.k;
      for (final (_, links) in masterGroups) {
        for (final link in links) {
          final card = find.ancestor(of: find.text(link.title), matching: find.byType(GlassCard));
          await tester.scrollUntilVisible(card, 200, scrollable: listIn(MastersScreen));
          final count = find.descendant(of: card, matching: find.text(link.count!(context)!));
          final color = tester.renderObject<RenderParagraph>(count).text.style!.color!;
          // On the card's glass, from the top of the look's sky to the
          // bottom.
          for (final sky in k.gradient) {
            expect(
              _contrast(color, Color.alphaBlend(k.glassFill, sky)),
              greaterThanOrEqualTo(4.5),
              reason: '$look: the count of ${link.title}',
            );
          }
          final dot = find.descendant(
            of: card,
            matching: find.byWidgetPredicate((w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration! as BoxDecoration).shape == BoxShape.circle &&
                (w.decoration! as BoxDecoration).color == link.color),
          );
          expect(dot, findsOneWidget, reason: "$look: ${link.title}'s count is marked in its colour");
        }
      }
    }
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });
}
