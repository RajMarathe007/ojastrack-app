/// More of Masters at the largest text size the phone offers, on its 412 dp
/// wide screen: a long search's Add pill (at the usual size too), the New
/// routine sheet and its weekday pickers, a routine's quick changes, choice
/// chips, screen titles, group labels and the hub's descriptions shown
/// whole, Quick add, the hydration view's Quick add, the rename dialog, the
/// Moves like picker, and the type pills of the activity editor and Remind
/// me. It uses the app's own fonts, as the phone does, and lives in its own
/// file because loaded fonts stay for the rest of a file.
library;

import 'dart:math' as math;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/bits.dart' show PillButton;
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/exercise_book.dart';
import 'package:ojastrack/domain/exercise_muscles.dart';
import 'package:ojastrack/domain/routines.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/training.dart';
import 'package:ojastrack/domain/training_types.dart';
import 'package:ojastrack/features/alerts/reminder_sheet.dart';
import 'package:ojastrack/features/interviews/interview_widgets.dart' show ChoicePill, InterviewLabel, TallPill;
import 'package:ojastrack/features/masters/activity_type_writes.dart';
import 'package:ojastrack/features/masters/activity_types_screen.dart';
import 'package:ojastrack/features/masters/exercise_editor.dart';
import 'package:ojastrack/features/masters/exercise_writes.dart';
import 'package:ojastrack/features/masters/exercises_screen.dart';
import 'package:ojastrack/features/masters/masters_screen.dart';
import 'package:ojastrack/features/masters/masters_widgets.dart' show MasterHeader;
import 'package:ojastrack/features/masters/routine_sheets.dart';
import 'package:ojastrack/features/masters/routine_writes.dart';
import 'package:ojastrack/features/masters/routines_screen.dart';
import 'package:ojastrack/features/masters/water_size_writes.dart';
import 'package:ojastrack/features/masters/water_sizes_screen.dart';
import 'package:ojastrack/features/masters/workout_plans_screen.dart';
import 'package:ojastrack/features/plan/activity_editor.dart';
import 'package:ojastrack/features/shell/quick_add.dart';
import 'package:ojastrack/features/water/hydration_view.dart';

import 'support/interviews_rig.dart' show settle, until, waitFor;
import 'support/masters_rig.dart';

/// The longest names the fields take, and shorter ones.
const _exercise40 = 'Sled push with a slow walk back each lap';
const _exercise60 = 'Sled push with a slow walk back each lap, then a longer rest';
const _type40 = 'Walk to the market and back for the milk';
const _type60 = 'Walk to the market and back for the milk, bread and the eggs';
const _routine60 = 'Long office day with a late class, a quick dinner and a walk';
const _size40 = 'Insulated steel water bottle for the gym';

void _usePhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void _textAt(WidgetTester tester, double scale) {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Pumps [app] and waits for the app's fonts.
Future<void> _show(WidgetTester tester, Widget app) async {
  await tester.pumpWidget(app);
  await tester.runAsync(GoogleFonts.pendingFonts);
  await settle(tester);
}

/// Goes through [list] from its top to its end a screen at a time. At each
/// stretch nothing may overflow, and the text in [scope] that is built must
/// show whole; [scope] must be found somewhere on the way.
Future<void> _checkThrough(WidgetTester tester, Finder list, Finder scope, String reason) async {
  // Found once, as [list] may be found through rows that scroll away.
  final at = tester.state<ScrollableState>(list).position;
  at.jumpTo(0);
  await settle(tester);
  var seen = false;
  for (var i = 0; i < 60; i++) {
    expect(tester.takeException(), isNull, reason: reason);
    if (scope.evaluate().isNotEmpty) {
      seen = true;
      expectNotCut(scope, reason);
    }
    if (at.pixels >= at.maxScrollExtent) break;
    at.jumpTo(math.min(at.pixels + 500, at.maxScrollExtent));
    await settle(tester);
  }
  expect(seen, isTrue, reason: '$reason: nothing to check');
  at.jumpTo(0);
  await settle(tester);
}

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

  test('the long names are as long as the fields take', () {
    expect([_exercise40.length, _type40.length, _size40.length], [40, 40, 40]);
    expect([_exercise60.length, _type60.length, _routine60.length], [60, 60, 60]);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('a long search that finds nothing offers to add it, wrapped to fit, at text size $scale',
        (tester) async {
      _usePhone(tester);
      _textAt(tester, scale);
      late MastersRig rig;
      await tester.runAsync(() async => rig = await MastersRig.open());
      for (final (screen, hint, searches) in [
        (const ExercisesScreen(), 'Search exercises', [_exercise40, _exercise60]),
        (const ActivityTypesScreen(), 'Search activity types', [_type40, _type60]),
      ]) {
        await _show(tester, rig.wrap(screen));
        for (final q in searches) {
          final reason = '"$q" in ${screen.runtimeType} at $scale';
          await tester.enterText(find.widgetWithText(TextField, hint), q);
          await settle(tester);
          expect(tester.takeException(), isNull, reason: reason);
          final add = find.widgetWithText(TallPill, 'Add "$q"');
          expect(add, findsOneWidget, reason: reason);
          // Up to three lines: the longest name ends in "…" only with twice
          // the text, and the search field above holds all of it.
          if (scale == 1 || q.length <= 40) expectNotCut(add, reason);
        }
      }
      await closeRig(tester, rig);
    });
  }

  testWidgets("the New routine sheet, its weekday pickers, a routine's quick changes and the Apply sheet's choices "
      'fit twice the text size', (tester) async {
    _usePhone(tester);
    _textAt(tester, 2);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      // Something the routine's class overlaps, for the choice to leave it out.
      await rig.today.addActivity(ActivitiesCompanion.insert(
        title: 'Team call with the people in the other office',
        category: KCategory.focus,
        startMin: 19 * 60 + 30,
        durationMin: 60,
        repeat: RepeatKind.days,
      ));
      await rig.masters.saveRoutineForm(
        null,
        RoutineForm(name: _routine60, items: [
          const RoutineItemDraft(title: 'Evening class', category: KCategory.focus, startMin: 19 * 60, minutes: 90),
        ]),
      );
      await until(rig.today, () => rig.today.activities.length == 1);
      await until(rig.masters, () => rig.masters.routines.length == 1);
    });
    await _show(tester, rig.wrap(const RoutinesScreen()));
    expect(tester.takeException(), isNull, reason: 'the list of routines');
    final sheetPills = find.descendant(of: find.byType(BottomSheet), matching: find.byType(TallPill));

    Future<void> newRoutine() async {
      await backToTop(tester, listIn(RoutinesScreen));
      await tester.tap(find.byTooltip('Add a routine'));
      await settle(tester);
      expect(find.text('New routine'), findsOneWidget);
    }

    await newRoutine();
    expect(tester.takeException(), isNull, reason: 'the New routine sheet');
    expect(sheetPills, findsNWidgets(3));
    expectNotCut(sheetPills, 'the New routine sheet');

    for (final (choice, title) in [
      ('From a day of your plan', 'Save a day as a routine'),
      ('Copy the Starter routine', 'Copy the Starter routine'),
    ]) {
      if (find.text('New routine').evaluate().isEmpty) await newRoutine();
      await tester.tap(find.widgetWithText(TallPill, choice));
      await settle(tester);
      expect(find.text(title), findsOneWidget, reason: choice);
      expect(tester.takeException(), isNull, reason: 'the weekday picker of "$choice"');
      expect(sheetPills, findsNWidgets(7));
      expectNotCut(sheetPills, 'the weekday picker of "$choice"');
      await _close(tester, find.text(title));
    }

    await tester.ensureVisible(find.text(_routine60));
    await settle(tester);
    await tester.longPress(find.text(_routine60));
    await settle(tester);
    expect(find.text('Duplicate'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the quick changes of a routine');
    expectNotCut(sheetPills, 'the quick changes of a routine');
    await _close(tester, find.text('Duplicate'));

    final apply = find.widgetWithText(TallPill, 'Apply').last;
    await tester.ensureVisible(apply);
    await settle(tester);
    await tester.tap(apply);
    await settle(tester);
    expect(find.byType(RoutineApplySheet), findsOneWidget);
    await _checkThrough(tester, listIn(RoutineApplySheet), find.byType(ChoicePill), 'the choices of the Apply sheet');
    final leaveOut = find.widgetWithText(ChoicePill, 'Leave out the one that overlaps');
    await tester.scrollUntilVisible(leaveOut, 300, scrollable: listIn(RoutineApplySheet));
    await settle(tester);
    expectNotCut(leaveOut, 'the choice to leave out what overlaps');
    await closeRig(tester, rig);
  });

  testWidgets('screen titles, group labels, choice chips and the hub show whole at twice the text size',
      (tester) async {
    _usePhone(tester);
    _textAt(tester, 2);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      await rig.masters.saveExercise(
        null,
        ExerciseForm(
          name: _exercise60,
          muscle: Muscle.shoulders,
          main: {MuscleRegion.frontDelts},
          helping: {MuscleRegion.sideDelts, MuscleRegion.triceps},
          equipment: Equipment.kettlebell,
        ),
      );
      await rig.masters.saveActivityType(
        null,
        ActivityTypeForm(name: _type60, category: KCategory.routine, icon: 'walk', minutes: 30),
      );
      await rig.masters.saveWaterSize(null, WaterSizeForm(name: _size40, ml: 750));
      await until(
        rig.masters,
        () =>
            rig.masters.exerciseBook.yoursCount == 1 &&
            rig.masters.activityTypeBook.yoursCount == 1 &&
            rig.masters.waterSizes.yoursCount == 1,
      );
    });

    // The hub: every card's title, description and count.
    await _show(tester, rig.wrap(const MastersScreen()));
    await _checkThrough(tester, listIn(MastersScreen), find.byType(MastersScreen), 'the hub');

    // Each list's title and group labels.
    for (final (screen, title, labels) in [
      (const ExercisesScreen(), 'Exercises', InterviewLabel),
      (const WorkoutPlansScreen(), 'Workout plans', MasterHeader),
      (const ActivityTypesScreen(), 'Activity types', InterviewLabel),
      (const RoutinesScreen(), 'Routines', InterviewLabel),
      (const WaterSizesScreen(), 'Water sizes', InterviewLabel),
    ]) {
      await _show(tester, rig.wrap(screen));
      expect(find.descendant(of: find.byType(MasterHeader), matching: find.text(title)), findsOneWidget);
      expectNotCut(find.byType(MasterHeader), 'the title of $title');
      await _checkThrough(tester, listIn(screen.runtimeType), find.byType(labels), 'the group labels of $title');
    }

    // The muscle chips of the list, and the editor's, which say main and
    // helping.
    await _show(tester, rig.wrap(const ExercisesScreen()));
    expectNotCut(find.byType(ChoicePill), 'the muscle chips of the list');
    await tester.enterText(find.widgetWithText(TextField, 'Search exercises'), 'sled');
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(ExerciseRow), matching: find.text(_exercise60)));
    await settle(tester);
    expect(find.byType(ExerciseEditor), findsOneWidget);
    for (final chip in ['Front shoulders: main', 'Side shoulders: helping', 'Triceps: helping']) {
      final c = find.widgetWithText(ChoicePill, chip);
      await tester.scrollUntilVisible(c, 300, scrollable: listIn(ExerciseEditor));
      await settle(tester);
      expectNotCut(c, chip);
    }
    await _checkThrough(tester, listIn(ExerciseEditor), find.byType(ChoicePill), 'the chips of the exercise editor');
    await closeRig(tester, rig);
  });

  testWidgets('the Moves like picker and the rename dialog fit twice the text size', (tester) async {
    _usePhone(tester);
    _textAt(tester, 2);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await rig.masters.saveExercise(
        null,
        ExerciseForm(name: _exercise40, muscle: Muscle.legs, kind: ExerciseKind.timed, movesLike: 'Lunges'),
      );
      await until(rig.masters, () => rig.masters.exerciseBook.yoursCount == 1);
      // A workout uses it, so a new name asks first.
      await rig.training.savePlan(
        PlanDraft(name: 'Legs', exercises: [ExerciseDraft.forName(_exercise40, book: rig.masters.exerciseBook)]),
        activities: rig.today.activities,
      );
      await until(rig.training, () => rig.training.plans.length == 1);
    });
    await _show(tester, rig.wrap(const ExercisesScreen()));
    await tester.enterText(find.widgetWithText(TextField, 'Search exercises'), 'sled');
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(ExerciseRow), matching: find.text(_exercise40)));
    await settle(tester);
    expect(find.byType(ExerciseEditor), findsOneWidget);
    final editor = listIn(ExerciseEditor);

    // Moves like: every built-in exercise to pick from.
    final moves = find.text('Lunges');
    await tester.scrollUntilVisible(moves, 300, scrollable: editor);
    await settle(tester);
    await tester.tap(moves);
    await settle(tester);
    final plain = find.text('A plain figure');
    expect(plain, findsOneWidget);
    await _checkThrough(
      tester,
      find.ancestor(of: plain, matching: find.byType(Scrollable)).first,
      find.ancestor(of: find.text('Moves like'), matching: find.byType(Column)).first,
      'the Moves like picker',
    );
    await _close(tester, plain);

    // A new name for it in your workouts asks first.
    await backToTop(tester, editor);
    await tester.enterText(find.descendant(of: find.byType(ExerciseEditor), matching: find.byType(TextField)).first,
        _exercise60);
    await settle(tester);
    final save = find.widgetWithText(TallPill, 'Save');
    await tester.ensureVisible(save);
    await settle(tester);
    await tester.tap(save);
    await waitFor(tester, () => find.byType(AlertDialog).evaluate().isNotEmpty);
    await settle(tester);
    expect(find.text('Rename "$_exercise40" everywhere?'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the rename dialog');
    expectNotCut(find.byType(AlertDialog), 'the rename dialog');
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(rig.masters.exerciseBook.exact(_exercise40), isNotNull, reason: 'Cancel keeps the name');
    await closeRig(tester, rig);
  });

  testWidgets("the hydration view's and Quick add's amounts and the type pills fit twice the text size",
      (tester) async {
    _usePhone(tester);
    _textAt(tester, 2);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      await rig.masters.saveActivityType(
        null,
        ActivityTypeForm(name: _type40, category: KCategory.routine, icon: 'walk', minutes: 10),
      );
      await until(rig.masters, () => rig.masters.activityTypeBook.yoursCount == 1);
    });

    // The hydration view, as the Fuel tab lists it, first with only the
    // amounts you log most and then with a size of yours.
    Future<void> hydration(String hint) async {
      await _show(
        tester,
        rig.wrap(Scaffold(
          body: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 120), children: const [HydrationView()]),
        )),
      );
      expect(find.text('Quick add'), findsOneWidget);
      final h = find.text(hint);
      expect(h, findsOneWidget, reason: hint);
      expectNotCut(find.text('Quick add'), 'the title of Quick add');
      expectNotCut(h, 'the hint of Quick add');
      expect(tester.takeException(), isNull, reason: 'the hydration view');
      await scrollThrough(tester, find.byType(Scrollable).first, 'the hydration view');
    }

    await hydration('Learns your usual amounts');
    await tester.runAsync(() async {
      await rig.masters.saveWaterSize(null, WaterSizeForm(name: _size40, ml: 750));
      await until(rig.masters, () => rig.masters.waterSizes.yoursCount == 1);
    });
    await hydration('Your sizes, then what you log most');
    expect(find.text(_size40), findsOneWidget, reason: 'your size is named on its tile');

    // Quick add: your size first, then the usual amounts, in one row. Each
    // shrinks to fit its share and shows whole, here no smaller than at the
    // usual text size. Your usual meals come below them.
    await tester.runAsync(() async {
      await rig.addMeal('Paneer roti plate with a bowl of dal and a salad on the side', protein: 32);
      await rig.addMeal('Protein oats', protein: 30);
    });
    await _show(tester, rig.wrap(const Scaffold(body: Center(child: QuickAddButton()))));
    await tester.tap(find.byType(QuickAddButton));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'Quick add');
    final amounts = find.descendant(of: find.byType(BottomSheet), matching: find.byType(PillButton));
    expect([for (final p in tester.widgetList<PillButton>(amounts)) p.label],
        ['+750', for (final ml in rig.water.quickAmounts.where((m) => m != 750).take(3)) '+$ml']);
    expectNotCut(amounts, 'the water amounts of Quick add', minScale: 0.5);
    expect(find.text('+32 g'), findsOneWidget, reason: 'your usual meals');
    expect(find.text('+30 g'), findsOneWidget, reason: 'your usual meals');
    await _close(tester, find.text('+750'));

    // The activity editor's and Remind me's pills of your types.
    for (final (name, open) in [
      ('the activity editor', (BuildContext c) => showActivityEditor(c)),
      ('Remind me', (BuildContext c) => showReminderSheet(c)),
    ]) {
      await _show(tester, opener(rig, 'open', open));
      await tester.tap(find.text('open'));
      await settle(tester);
      expect(tester.takeException(), isNull, reason: name);
      expectNotCut(find.text(_type40), 'your type in $name');
      await _close(tester, find.text(_type40));
    }
    await closeRig(tester, rig);
  });
}
