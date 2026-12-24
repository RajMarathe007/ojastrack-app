/// Activity types, Routines, Water sizes, their editors and sheets, and the
/// Plan tab and Log water sheet that lead to them, at the largest text size
/// the phone offers, on its 412 dp wide screen. It uses the app's own fonts,
/// as the phone does, and lives in its own file because loaded fonts stay
/// for the rest of a file.
library;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/bits.dart' show PillButton;
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/routines.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/interviews/interview_widgets.dart' show InterviewLabel, TallPill;
import 'package:ojastrack/features/masters/activity_type_editor.dart';
import 'package:ojastrack/features/masters/activity_type_writes.dart';
import 'package:ojastrack/features/masters/activity_types_screen.dart';
import 'package:ojastrack/features/masters/masters_screen.dart';
import 'package:ojastrack/features/masters/routine_editor.dart';
import 'package:ojastrack/features/masters/routine_sheets.dart';
import 'package:ojastrack/features/masters/routine_writes.dart';
import 'package:ojastrack/features/masters/routines_screen.dart';
import 'package:ojastrack/features/masters/water_size_editor.dart';
import 'package:ojastrack/features/masters/water_size_writes.dart';
import 'package:ojastrack/features/masters/water_sizes_screen.dart';
import 'package:ojastrack/features/plan/plan_screen.dart';
import 'package:ojastrack/features/water/water_sheets.dart';

import 'support/interviews_rig.dart' show settle, until;
import 'support/masters_rig.dart';

const _type = 'Evening walk with the neighbours around the lake';
const _routine = 'Long office day with an evening class and dinner';
const _class = 'Evening class on data structures and graphs';
const _size = 'Insulated steel bottle for the gym';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('Activity types, Routines, Water sizes and their editors fit twice the text size', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      await rig.masters.saveActivityType(
        null,
        ActivityTypeForm(
          name: _type,
          category: KCategory.workout,
          icon: 'walk',
          minutes: 45,
          alertBefore: 15,
          note: 'Bring a torch after dark, and water for the way back',
          words: 'lake walk, neighbours',
        ),
      );
      await rig.masters.saveRoutineForm(
        null,
        RoutineForm(name: _routine, icon: 'work', days: DayMask.weekdays, items: [
          const RoutineItemDraft(
            title: 'Wake up and drink a big glass of water',
            category: KCategory.routine,
            icon: 'wake',
            startMin: 390,
            minutes: 15,
            note: '500 ml water, then stretch for five minutes',
          ),
          const RoutineItemDraft(title: _class, category: KCategory.focus, icon: 'study', startMin: 19 * 60, minutes: 90),
        ]),
      );
      await rig.masters.saveWaterSizeForOneTap(null, WaterSizeForm(name: _size, ml: 750, words: 'gym bottle, flask'));
      // Something the routine's class overlaps, for the apply sheet's clashes.
      await rig.today.addActivity(ActivitiesCompanion.insert(
        title: 'Team call with the people in the other office',
        category: KCategory.focus,
        startMin: 19 * 60 + 30,
        durationMin: 60,
        repeat: RepeatKind.days,
      ));
      await until(rig.today, () => rig.today.activities.length == 1);
      await until(
        rig.masters,
        () =>
            rig.masters.activityTypeBook.yoursCount == 1 &&
            rig.masters.routines.length == 1 &&
            rig.masters.itemsOf(rig.masters.routines.single.id).length == 2 &&
            rig.masters.waterSizes.oneTapMl == 750,
      );
    });
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    Future<void> close() async {
      await tester.tap(find.byTooltip('Close'));
      await settle(tester);
    }

    Future<void> back() async {
      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
    }

    await tester.pumpWidget(rig.wrap(const MastersScreen()));
    await tester.runAsync(GoogleFonts.pendingFonts);
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the hub');
    final hub = listIn(MastersScreen);
    await scrollThrough(tester, hub, 'the hub');
    await backToTop(tester, hub);

    // Activity types: the list, your type's editor, a built-in one's.
    await tester.scrollUntilVisible(find.text('Activity types'), 200, scrollable: hub);
    await settle(tester);
    expect(find.text('16 built in · 1 yours'), findsOneWidget);
    await tester.tap(find.text('Activity types'));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the list of activity types');
    final types = listIn(ActivityTypesScreen);
    await scrollThrough(tester, types, 'the list of activity types');
    await backToTop(tester, types);
    await tester.enterText(find.widgetWithText(TextField, 'Search activity types'), 'lake');
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'your type in the list');
    await tester.tap(find.descendant(of: find.byType(ActivityTypeTile), matching: find.text(_type)));
    await settle(tester);
    expect(find.byType(ActivityTypeEditor), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the editor of your type');
    await scrollThrough(tester, listIn(ActivityTypeEditor), 'the editor of your type');
    await close();
    await tester.enterText(find.widgetWithText(TextField, 'Search activity types'), 'gym');
    await settle(tester);
    await tester.longPress(find.descendant(of: find.byType(ActivityTypeTile), matching: find.text('Gym')));
    await settle(tester);
    expect(find.text('Duplicate'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the quick changes of a type');
    await tester.tap(find.text('Edit'));
    await settle(tester);
    expect(find.byType(ActivityTypeEditor), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the editor of a built-in type');
    await scrollThrough(tester, listIn(ActivityTypeEditor), 'the editor of a built-in type');
    await close();
    await backToTop(tester, types);
    await back();

    // Routines: the list, applying the Starter routine and yours, the editor
    // and one item.
    await tester.scrollUntilVisible(find.text('Routines'), 200, scrollable: hub);
    await settle(tester);
    expect(find.text('Starter built in · 1 yours'), findsOneWidget);
    await tester.tap(find.text('Routines'));
    await settle(tester);
    expect(find.byType(RoutinesScreen), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the list of routines');
    final routines = listIn(RoutinesScreen);
    await scrollThrough(tester, routines, 'the list of routines');
    await backToTop(tester, routines);
    final starter = find.widgetWithText(TallPill, 'Apply').first;
    await tester.ensureVisible(starter);
    await settle(tester);
    await tester.tap(starter);
    await settle(tester);
    expect(find.byType(RoutineApplySheet), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'applying the Starter routine');
    await scrollThrough(tester, listIn(RoutineApplySheet), 'applying the Starter routine');
    await close();
    // Your routine's card comes after the Starter one, further down.
    await tester.scrollUntilVisible(find.text(_routine), 200, scrollable: routines);
    await settle(tester);
    final mine = find.widgetWithText(TallPill, 'Apply').last;
    await tester.ensureVisible(mine);
    await settle(tester);
    await tester.tap(mine);
    await settle(tester);
    // A short title beside Close, and the routine's name whole, in the list.
    final applying = find.byType(RoutineApplySheet);
    final applyTitle = find.descendant(of: applying, matching: find.text('Add to your plan'));
    expect(applyTitle, findsOneWidget);
    expectNotCut(applyTitle, 'the title of the apply sheet');
    expectNotCut(find.descendant(of: applying, matching: find.text(_routine)), 'the name of the routine applied');
    expect(tester.takeException(), isNull, reason: 'applying your routine');
    // What the class overlaps shows further down the sheet.
    await tester.scrollUntilVisible(find.text('1 overlaps your plan'), 200, scrollable: listIn(RoutineApplySheet));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'what your routine overlaps');
    await backToTop(tester, listIn(RoutineApplySheet));
    await scrollThrough(tester, listIn(RoutineApplySheet), 'applying your routine');
    await backToTop(tester, listIn(RoutineApplySheet));
    await tester.tap(find.text('One date'));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'applying your routine on one date');
    await scrollThrough(tester, listIn(RoutineApplySheet), 'applying your routine on one date');
    await close();
    await tester.ensureVisible(find.text(_routine));
    await settle(tester);
    await tester.tap(find.text(_routine));
    await settle(tester);
    expect(find.byType(RoutineEditorScreen), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the routine editor');
    final editor = listIn(RoutineEditorScreen);
    // The Items label, and under it the summary on a line of its own.
    final editorScreen = find.byType(RoutineEditorScreen);
    final summary = find.descendant(of: editorScreen, matching: find.textContaining('2 items'));
    await tester.scrollUntilVisible(summary, 200, scrollable: editor);
    await settle(tester);
    expectNotCut(find.descendant(of: editorScreen, matching: find.byType(InterviewLabel)), 'the label of the items');
    expectNotCut(summary, 'the summary of the items');
    await backToTop(tester, editor);
    await scrollThrough(tester, editor, 'the routine editor');
    await backToTop(tester, editor);
    await tester.ensureVisible(find.text(_class));
    await settle(tester);
    await tester.tap(find.text(_class));
    await settle(tester);
    expect(find.byType(RoutineItemSheet), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'an item of a routine');
    await scrollThrough(tester, listIn(RoutineItemSheet), 'an item of a routine');
    await close();
    // A new item: your types' row scrolls sideways, so a long name fits.
    final addItem = find.widgetWithText(TallPill, 'Add item');
    await tester.ensureVisible(addItem);
    await settle(tester);
    await tester.tap(addItem);
    await settle(tester);
    expect(find.byType(RoutineItemSheet), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'a new item of a routine');
    final yourType = find.descendant(
      of: find.byType(RoutineItemSheet),
      matching: find.widgetWithText(PillButton, _type),
    );
    expect(yourType, findsOneWidget);
    expectNotCut(yourType, 'your type among the chips');
    await scrollThrough(tester, listIn(RoutineItemSheet), 'a new item of a routine');
    await close();
    // Back sits at the top of each screen's list.
    await backToTop(tester, editor);
    await back();
    await backToTop(tester, routines);
    await back();

    // Water sizes: the list, your size's editor, a built-in one's quick
    // changes and a copy of it.
    await tester.scrollUntilVisible(find.text('Water sizes'), 200, scrollable: hub);
    await settle(tester);
    expect(find.text('6 built in · 1 yours · one tap 750 ml'), findsOneWidget);
    await tester.tap(find.text('Water sizes'));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the list of water sizes');
    final sizes = listIn(WaterSizesScreen);
    await scrollThrough(tester, sizes, 'the list of water sizes');
    await backToTop(tester, sizes);
    await tester.ensureVisible(find.text(_size));
    await settle(tester);
    await tester.tap(find.text(_size));
    await settle(tester);
    expect(find.byType(WaterSizeEditor), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the editor of your size');
    await scrollThrough(tester, listIn(WaterSizeEditor), 'the editor of your size');
    await close();
    await tester.ensureVisible(find.text('Mug'));
    await settle(tester);
    await tester.longPress(find.text('Mug'));
    await settle(tester);
    expect(find.text('Use for one tap'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the quick changes of a size');
    await tester.tap(find.text('Duplicate'));
    await settle(tester);
    expect(find.byType(WaterSizeEditor), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'a new size copied from a built-in one');
    await scrollThrough(tester, listIn(WaterSizeEditor), 'a new size copied from a built-in one');
    await close();
    await backToTop(tester, sizes);
    await back();

    // The Plan tab, with Routines and Save as routine.
    await tester.pumpWidget(rig.wrap(const Scaffold(body: PlanScreen())));
    await settle(tester);
    expect(find.text('Save as routine'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the Plan tab');
    await scrollThrough(tester, listIn(PlanScreen), 'the Plan tab');

    // The Log water sheet, with your sizes and Edit sizes.
    await tester.pumpWidget(opener(rig, 'log', (context) => showWaterEntrySheet(context)));
    await settle(tester);
    await tester.tap(find.text('log'));
    await settle(tester);
    expect(find.text('Edit sizes'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the Log water sheet');
    await scrollThrough(
      tester,
      find.ancestor(of: find.text('Edit sizes'), matching: find.byType(Scrollable)).first,
      'the Log water sheet',
    );

    await closeRig(tester, rig);
  });
}
