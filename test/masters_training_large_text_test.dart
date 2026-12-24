/// Exercises, Workout plans and their editors, and Train's exercise sheets,
/// at the largest text size the phone offers, on its 412 dp wide screen. It
/// uses the app's own fonts, as the phone does, and lives in its own file
/// because loaded fonts stay for the rest of a file.
library;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/bits.dart' show PillButton;
import 'package:ojastrack/domain/exercise_book.dart';
import 'package:ojastrack/domain/exercise_muscles.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/training.dart';
import 'package:ojastrack/domain/training_types.dart';
import 'package:ojastrack/features/masters/exercise_editor.dart';
import 'package:ojastrack/features/masters/exercise_writes.dart';
import 'package:ojastrack/features/masters/exercises_screen.dart';
import 'package:ojastrack/features/masters/masters_screen.dart';
import 'package:ojastrack/features/train/train_sheets.dart';
import 'package:ojastrack/features/train/workout_editor.dart';

import 'support/interviews_rig.dart' show settle, until, waitFor;
import 'support/masters_rig.dart';

const _long = 'Single-arm landmine press with a pause at the top';
const _plan = 'Upper body strength and conditioning';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('Exercises, Workout plans and their editors fit twice the text size', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await rig.masters.saveExercise(
        null,
        ExerciseForm(
          name: _long,
          aliases: 'landmine, mine press',
          muscle: Muscle.shoulders,
          main: {MuscleRegion.frontDelts},
          helping: {MuscleRegion.triceps, MuscleRegion.abs},
          equipment: Equipment.barbell,
          movesLike: 'Overhead press',
          notes: 'Stand tall and brace before each rep.',
        ),
      );
      await until(rig.masters, () => rig.masters.exerciseBook.yoursCount == 1);
      final book = rig.masters.exerciseBook;
      await rig.training.savePlan(
        PlanDraft(
          name: _plan,
          daysMask: DayMask.everyDay,
          exercises: [
            for (final n in ['Bench press', _long, 'Plank']) ExerciseDraft.forName(n, book: book),
          ],
        ),
        activities: rig.today.activities,
      );
      await until(rig.training, () => rig.training.plans.length == 1);
      await until(rig.today, () => rig.today.activities.length == 1);
    });
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(rig.wrap(const MastersScreen()));
    await tester.runAsync(GoogleFonts.pendingFonts);
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the hub');
    final hub = listIn(MastersScreen);
    await scrollThrough(tester, hub, 'the hub');
    await backToTop(tester, hub);
    await tester.scrollUntilVisible(find.text('Workout plans'), 200, scrollable: hub);
    await tester.ensureVisible(find.text('Exercises'));
    await settle(tester);
    expect(find.text('65 built in · 1 yours'), findsOneWidget);
    expect(find.text('1 workout'), findsOneWidget);

    // Exercises, with a long name of yours and its editor.
    await tester.tap(find.text('Exercises'));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the list of exercises');
    final exercises = listIn(ExercisesScreen);
    await scrollThrough(tester, exercises, 'the list of exercises');
    await backToTop(tester, exercises);
    await tester.enterText(find.widgetWithText(TextField, 'Search exercises'), 'landmine');
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'your exercise in the list');
    await tester.tap(find.descendant(of: find.byType(ExerciseRow), matching: find.text(_long)));
    await settle(tester);
    expect(find.text('Edit exercise'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the editor of your exercise');
    await scrollThrough(tester, listIn(ExerciseEditor), 'the editor of your exercise');

    // A new name for it asks first, and all of the question can be read.
    await backToTop(tester, listIn(ExerciseEditor));
    await tester.enterText(
      find.descendant(of: find.byType(ExerciseEditor), matching: find.byType(TextField)).first,
      'Half-kneeling landmine press with a pause at the top',
    );
    await tester.pump();
    await tester.tap(find.text('Save'));
    await waitFor(tester, () => find.byType(AlertDialog).evaluate().isNotEmpty);
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the question before a rename');
    final question = find.byType(AlertDialog);
    final words = find.descendant(of: question, matching: find.byType(Scrollable));
    final at = tester.state<ScrollableState>(words).position;
    expect(at.maxScrollExtent, greaterThan(0), reason: 'at this size it is longer than the screen');
    at.jumpTo(at.maxScrollExtent);
    await settle(tester);
    expect(
      tester.getRect(find.textContaining('Past workouts will show the new name')).bottom,
      lessThanOrEqualTo(tester.getRect(words).bottom + 0.5),
      reason: 'the last words scroll into view',
    );
    expectNotCut(question, 'the question before a rename');
    expect(find.text('Rename').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);

    // A built-in exercise's editor, its quick changes and a copy of it.
    await tester.enterText(find.widgetWithText(TextField, 'Search exercises'), 'bench press');
    await settle(tester);
    final bench = find.descendant(of: find.byType(ExerciseRow), matching: find.text('Bench press'));
    await tester.tap(bench);
    await settle(tester);
    expect(find.byType(ExerciseEditor), findsOneWidget);
    expect(find.text('How to do it'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the editor of a built-in exercise');
    await scrollThrough(tester, listIn(ExerciseEditor), 'the editor of a built-in exercise');
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    await tester.longPress(bench);
    await settle(tester);
    expect(find.text('Duplicate'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the quick changes of an exercise');
    await tester.tap(find.text('Duplicate'));
    await settle(tester);
    expect(find.text('New exercise'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'a new exercise copied from a built-in one');
    await scrollThrough(tester, listIn(ExerciseEditor), 'a new exercise copied from a built-in one');
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);

    // Workout plans, the quick changes and the workout editor with its icons.
    await tester.ensureVisible(find.text('Workout plans'));
    await settle(tester);
    await tester.tap(find.text('Workout plans'));
    await settle(tester);
    expect(find.text(_plan), findsOneWidget);
    expect(find.textContaining('Every day'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the list of workout plans');
    await tester.longPress(find.text(_plan));
    await settle(tester);
    expect(find.text('Duplicate'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the quick changes of a workout');
    await tester.tap(find.text('Edit'));
    await settle(tester);
    expect(find.byType(WorkoutEditorScreen), findsOneWidget);
    expect(find.text('ICON'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the workout editor');
    await scrollThrough(tester, listIn(WorkoutEditorScreen), 'the workout editor');

    await closeRig(tester, rig);
  });

  testWidgets('Train\'s exercise picker and a workout\'s exercise fit twice the text size', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // Weight steps with two decimals: 12.33 kg can be typed in Masters, and
    // 33.33 kg can come from another phone or a backup.
    const steps = {'Belt squat': 12.33, 'Sled push': 33.33};
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      for (final e in steps.entries) {
        await rig.masters.saveExercise(null, ExerciseForm(name: e.key, muscle: Muscle.legs, stepKg: e.value));
      }
      await until(rig.masters, () => rig.masters.exerciseBook.yoursCount == steps.length);
    });
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(rig.wrap(Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(onPressed: () => showExercisePicker(context), child: const Text('Pick')),
              for (final name in steps.keys)
                TextButton(
                  onPressed: () =>
                      showExerciseEditor(context, ExerciseDraft.forName(name, book: rig.masters.exerciseBook)),
                  child: Text(name),
                ),
            ],
          ),
        ),
      ),
    )));
    await tester.runAsync(GoogleFonts.pendingFonts);
    await settle(tester);

    /// Closes the sheet on top with a tap above it.
    Future<void> tapAbove() async {
      await tester.tapAt(const Offset(206, 30));
      await settle(tester);
    }

    // The muscle filter is as tall as its pills need, so no label is cut.
    await tester.tap(find.text('Pick'));
    await settle(tester);
    expect(find.text('Add an exercise'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the exercise picker');
    for (final label in ['All', 'Chest']) {
      final p = tester.renderObject<RenderParagraph>(find.descendant(
        of: find.byType(PillButton),
        matching: find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == label),
      ));
      expect(p.size.height, greaterThanOrEqualTo(p.getMaxIntrinsicHeight(double.infinity) - 0.5),
          reason: '"$label" shows whole');
    }
    expectNotCut(find.byType(PillButton), 'the muscle filter');
    await tapAbove();
    expect(find.text('Add an exercise'), findsNothing);

    // The quick steps under a starting weight wrap instead of running past
    // the edge: "−24.66 +24.66 +49.32" and "−66.66 +66.66 +133.32".
    for (final name in steps.keys) {
      await tester.tap(find.widgetWithText(TextButton, name));
      await settle(tester);
      expect(find.text('Starting weight (optional)'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'the quick steps for $name');
      expectNotCut(find.byType(ActionChip), 'the quick steps for $name');
      await tapAbove();
    }
    expect(find.text('Starting weight (optional)'), findsNothing);
    await closeRig(tester, rig);
  });
}
