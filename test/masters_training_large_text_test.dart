/// Exercises, Workout plans and their editors at the largest text size the
/// phone offers, on its 412 dp wide screen. It uses the app's own fonts, as
/// the phone does, and lives in its own file because loaded fonts stay for
/// the rest of a file.
library;

import 'dart:math' as math;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/domain/exercise_book.dart';
import 'package:ojastrack/domain/exercise_muscles.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/training.dart';
import 'package:ojastrack/domain/training_types.dart';
import 'package:ojastrack/features/masters/exercise_editor.dart';
import 'package:ojastrack/features/masters/exercise_writes.dart';
import 'package:ojastrack/features/masters/exercises_screen.dart';
import 'package:ojastrack/features/masters/masters_screen.dart';
import 'package:ojastrack/features/train/workout_editor.dart';

import 'support/interviews_rig.dart' show settle, until;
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

    /// The scrolling list of [screen].
    Finder listIn(Type screen) => find.descendant(of: find.byType(screen), matching: find.byType(Scrollable)).first;

    /// Scrolls [list] to its end a screen at a time, checking each stretch.
    Future<void> scrollThrough(Finder list, String reason) async {
      for (var i = 0; i < 40; i++) {
        final at = tester.state<ScrollableState>(list).position;
        if (at.pixels >= at.maxScrollExtent) break;
        at.jumpTo(math.min(at.pixels + 600, at.maxScrollExtent));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '$reason, further down');
      }
    }

    Future<void> backToTop(Finder list) async {
      tester.state<ScrollableState>(list).position.jumpTo(0);
      await settle(tester);
    }

    await tester.pumpWidget(rig.wrap(const MastersScreen()));
    await tester.runAsync(GoogleFonts.pendingFonts);
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'the hub');
    final hub = listIn(MastersScreen);
    await scrollThrough(hub, 'the hub');
    await backToTop(hub);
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
    await scrollThrough(exercises, 'the list of exercises');
    await backToTop(exercises);
    await tester.enterText(find.widgetWithText(TextField, 'Search exercises'), 'landmine');
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'your exercise in the list');
    await tester.tap(find.descendant(of: find.byType(ExerciseRow), matching: find.text(_long)));
    await settle(tester);
    expect(find.text('Edit exercise'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the editor of your exercise');
    await scrollThrough(listIn(ExerciseEditor), 'the editor of your exercise');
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
    await scrollThrough(listIn(ExerciseEditor), 'the editor of a built-in exercise');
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
    await scrollThrough(listIn(ExerciseEditor), 'a new exercise copied from a built-in one');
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
    await scrollThrough(listIn(WorkoutEditorScreen), 'the workout editor');

    await closeRig(tester, rig);
  });
}
