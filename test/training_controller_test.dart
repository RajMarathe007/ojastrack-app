import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/training.dart';
import 'package:ojastrack/domain/training_types.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/today/data/today_models.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/water/water_controller.dart';

/// Waits until the controllers' streams have delivered what [test] expects.
Future<void> until(Listenable c, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  c.addListener(check);
  await done.future.timeout(const Duration(seconds: 5));
  c.removeListener(check);
}

void main() {
  late OjasDatabase db;
  late OjasClock clock;
  late WaterController water;
  late MealController meals;
  late TrainingController training;
  late PrepController prep;
  late TodayController ctrl;

  setUp(() async {
    db = OjasDatabase(NativeDatabase.memory());
    clock = OjasClock();
    water = WaterController(db, clock);
    meals = MealController(db, clock);
    training = TrainingController(db, clock);
    prep = PrepController(db, clock);
    ctrl = TodayController(db, clock, water, meals, training, prep);
    await until(ctrl, () => ctrl.loaded && water.loaded && meals.loaded && training.loaded);
  });

  tearDown(() async {
    ctrl.dispose();
    training.dispose();
    prep.dispose();
    meals.dispose();
    water.dispose();
    clock.dispose();
    await db.close();
  });

  final everyDay = DayMask.everyDay;

  ActivitiesCompanion strength(int mask) => ActivitiesCompanion.insert(
        title: 'Strength training',
        category: KCategory.workout,
        startMin: 18 * 60,
        durationMin: 60,
        repeat: RepeatKind.days,
        daysMask: Value(mask),
      );

  test('a workout plan lives in your schedule and takes over a workout without exercises', () async {
    await ctrl.addActivity(strength(1 | 4 | 16)); // Mon, Wed, Fri
    await until(ctrl, () => ctrl.activities.length == 1);

    final taken = await training.savePlan(
      PlanDraft(
        name: 'Push day',
        daysMask: 1 | 8, // Mon, Thu
        startMin: 7 * 60,
        durationMin: 45,
        exercises: [ExerciseDraft.forName('Bench press'), ExerciseDraft.forName('Lateral raise')],
      ),
      activities: ctrl.activities,
    );
    expect(taken, ['Strength training']);
    await until(ctrl, () => training.plans.length == 1 && ctrl.activities.length == 2);
    final plan = training.plans.single;
    await until(training, () => training.exercisesOf(plan.id).length == 2);
    final scheduled = ctrl.activityById(plan.activityId!)!;
    expect((scheduled.title, scheduled.category, scheduled.daysMask, scheduled.startMin), ('Push day', KCategory.workout, 9, 420));
    expect(ctrl.activities.firstWhere((a) => a.title == 'Strength training').daysMask, 4 | 16); // keeps Wed, Fri
    expect(training.exercisesOf(plan.id).map((e) => e.name), ['Bench press', 'Lateral raise']);
    expect(training.planForActivity(scheduled.id)!.id, plan.id);

    // Editing keeps exercise ids, reorders and moves the schedule.
    final draft = training.draftOf(plan, scheduled);
    expect(draft.daysMask, 9);
    await training.savePlan(
      draft.copyWith(
        name: 'Push',
        daysMask: 2,
        exercises: [draft.exercises[1], draft.exercises[0].copyWith(sets: 4)],
      ),
      activities: ctrl.activities,
    );
    await until(ctrl, () =>
        ctrl.activityById(plan.activityId!)?.daysMask == 2 && training.exercisesOf(plan.id).firstOrNull?.name == 'Lateral raise');
    expect(ctrl.activityById(plan.activityId!)!.title, 'Push');
    expect(training.exercisesOf(plan.id).map((e) => (e.name, e.sets)), [('Lateral raise', 3), ('Bench press', 4)]);
    expect(training.exercisesOf(plan.id).last.id, draft.exercises[0].id);

    // No days: out of your schedule, still a plan.
    await training.savePlan(training.draftOf(training.plans.single, ctrl.activityById(plan.activityId!)).copyWith(daysMask: 0),
        activities: ctrl.activities);
    await until(ctrl, () => ctrl.activities.length == 1 && training.plans.single.activityId == null);
  });

  test('a session lays out sets, rests between them, finishes and ticks off the plan', () async {
    await training.savePlan(
      PlanDraft(
        name: 'Push day',
        daysMask: everyDay,
        exercises: [
          ExerciseDraft.forName('Bench press').copyWith(weightKg: 60),
          ExerciseDraft.forName('Plank'),
        ],
      ),
      activities: ctrl.activities,
    );
    await until(ctrl, () => training.plans.length == 1 && ctrl.activities.length == 1);
    await until(training, () => training.exercisesOf(training.plans.single.id).length == 2);
    final item = ctrl.snapshot(clock.now).workout!.item;

    clock.previewAt(10 * 60);
    final id = await ctrl.startWorkout(activityId: item.id);
    await until(training, () => training.setsOf(id).length == 6);
    expect(await ctrl.startWorkout(), id); // one live workout at a time
    final session = training.active!;
    expect((session.title, session.activityId), ('Push day', item.id));
    final bench = training.exercisesIn(id).first;
    expect(bench.sets.map((s) => SetTarget.of(s).describe(s.kind)), ['60 kg × 8', '60 kg × 8', '60 kg × 8']);
    expect(training.exercisesIn(id).last.sets.first.seconds, 45);

    // Live: the planned workout shows as happening now, with a Resume nudge.
    expect(ctrl.snapshot(clock.now).workout!.status, ItemStatus.now);
    expect(ctrl.snapshot(clock.now).nudges.first.actionLabel, 'Resume');

    // Changing a weight carries to the later sets that matched; ticking starts the rest.
    await training.updateSet(bench.sets.first, const SetTarget(weightKg: 62.5, reps: 8));
    await until(training, () => training.exercisesIn(id).first.sets.every((s) => s.weightKg == 62.5));
    await training.updateSet(training.exercisesIn(id).first.sets.last, const SetTarget(weightKg: 60, reps: 8),
        onlyThis: true);
    await until(training, () => training.exercisesIn(id).first.sets.last.weightKg == 60);
    expect(training.exercisesIn(id).first.sets[1].weightKg, 62.5);

    await training.toggleSet(training.exercisesIn(id).first.sets.first);
    expect(training.resting, isTrue);
    expect(training.restTotalSec, 120);
    expect(training.restNext!.setIndex, 1);
    training.adjustRest(15);
    expect(training.restTotalSec, 135);
    await until(training, () => training.exercisesIn(id).first.doneCount == 1);
    await training.toggleSet(training.exercisesIn(id).first.sets[1]);
    await training.addSet(training.exercisesIn(id).first, id);
    await until(training, () => training.exercisesIn(id).first.sets.length == 4);
    expect(training.exercisesIn(id).first.sets.last.weightKg, 60); // copies the last set

    clock.previewAt(11 * 60);
    await ctrl.finishWorkout(id);
    await until(ctrl, () => training.active == null && ctrl.snapshot(clock.now).workout!.status == ItemStatus.done);
    expect(training.setsOf(id).length, 2); // undone sets are dropped
    expect(training.resting, isFalse);
    final sum = training.summaryOf(training.sessionById(id)!);
    expect(sum.setCount, 2);
    expect(sum.volume, 2 * 62.5 * 8);
    expect(sum.duration.inSeconds, inInclusiveRange(3598, 3602)); // stored to the second
    expect(sum.records, isEmpty); // first time is a baseline
    expect(ctrl.snapshot(clock.now).trainedToday, isTrue);
    expect(ctrl.guessSlotNow(), 'Post-workout');
  });

  test('next time builds on last time, and better sets are records', () async {
    await training.savePlan(
      PlanDraft(name: 'Push day', exercises: [ExerciseDraft.forName('Bench press').copyWith(weightKg: 60)]),
      activities: ctrl.activities,
    );
    await until(training, () => training.plans.length == 1 && training.exercisesOf(training.plans.single.id).length == 1);
    final plan = training.plans.single;

    clock.previewAt(8 * 60);
    final first = await training.start(plan: plan);
    await until(training, () => training.setsOf(first).length == 3);
    for (final s in training.setsOf(first)) {
      await training.toggleSet(s);
    }
    await training.finish(first);
    await until(training, () => training.active == null && training.finished.length == 1);
    expect(training.lastDone(plan.id), isNotNull);

    clock.previewAt(9 * 60);
    final p = training.progressionFor('bench press', ExerciseKind.weighted, target: training.exercisesOf(plan.id).single);
    expect((p.up, p.target.weightKg), (true, 62.5));
    final second = await training.start(plan: plan);
    await until(training, () => training.setsOf(second).length == 3);
    expect(training.setsOf(second).every((s) => s.weightKg == 62.5), isTrue);
    expect(training.lastSetsFor('Bench press').length, 3);
    await training.toggleSet(training.setsOf(second).first);
    await until(training, () => training.setsOf(second).first.done);
    expect(training.recordsIn(training.active!).single.weightKg, 62.5);
    expect(training.setsInLast(7).length, 4); // three finished, one live

    // Deleting a session takes its sets out of your history; undo brings them back.
    await training.removeSession(second);
    await until(training, () => training.active == null);
    expect(training.setsInLast(7).length, 3);
    await training.restoreSession(second);
    await until(training, () => training.active?.id == second);
  });

  test('an empty workout takes exercises as you go', () async {
    final id = await ctrl.startWorkout();
    await until(training, () => training.active?.id == id);
    expect(training.active!.title, 'Workout');
    await training.addExercise(id, ExerciseDraft.forName('Pull-ups'));
    await until(training, () => training.setsOf(id).length == 3);
    final e = training.exercisesIn(id).single;
    expect((e.name, e.kind, e.sets.first.reps), ('Pull-ups', ExerciseKind.bodyweight, 8));
    final removed = await training.removeExercise(e);
    await until(training, () => training.setsOf(id).isEmpty);
    await training.restoreSets(removed);
    await until(training, () => training.setsOf(id).length == 3);
  });

  test('a split replaces the starter workout and keeps its time', () async {
    await ctrl.addActivity(strength(1 | 4 | 16).copyWith(startMin: const Value(6 * 60 + 30)));
    await until(ctrl, () => ctrl.activities.length == 1);
    await training.applySplit(splitTemplates.firstWhere((t) => t.id == 'upper'), activities: ctrl.activities);
    await until(ctrl, () => training.plans.length == 2 && ctrl.activities.length == 2);
    expect(ctrl.activities.map((a) => (a.title, a.daysMask, a.startMin)),
        unorderedEquals([('Upper body', 1 | 8, 390), ('Lower body', 2 | 16, 390)]));
    await until(training, () => training.plans.every((p) => training.exercisesOf(p.id).length == 6));
    expect(training.exercisesOf(training.plans.first.id).first.name, 'Bench press');

    // Deleting a plan removes its days from your schedule too.
    await training.deletePlan(training.plans.first);
    await until(ctrl, () => training.plans.length == 1 && ctrl.activities.length == 1);
  });

  test('a version 3 database (Phase 4) gains the workout tables', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final dir = Directory.systemTemp.createTempSync('ojas');
    final file = File('${dir.path}/v3.db');
    var d = OjasDatabase(NativeDatabase(file));
    await d.into(d.mealLogs).insert(MealLogsCompanion.insert(
        day: '2026-12-01', loggedAt: DateTime(2026, 12, 1), slot: 'Lunch', description: 'Dal', proteinG: 12));
    for (final t in ['set_logs', 'workout_sessions', 'plan_exercises', 'workout_plans',
                     'prep_scores', 'practice_logs', 'focus_sessions', 'prep_cards', 'prep_lessons', 'prep_modules', 'prep_tracks']) {
      await d.customStatement('DROP TABLE $t');
    }
    await d.customStatement('ALTER TABLE profiles DROP COLUMN study_target_min');
    await d.customStatement('PRAGMA user_version = 3');
    await d.close();

    d = OjasDatabase(NativeDatabase(file)); // migrates 3 → 4
    expect((await d.select(d.mealLogs).getSingle()).description, 'Dal'); // kept
    expect(await d.select(d.workoutPlans).get(), isEmpty);
    final s = await d.into(d.workoutSessions).insertReturning(
        WorkoutSessionsCompanion.insert(day: '2026-12-01', title: 'Push day', startedAt: DateTime(2026, 12, 1, 18)));
    await d.into(d.setLogs).insert(SetLogsCompanion.insert(
        sessionId: s.id, exercise: 'Bench press', kind: ExerciseKind.weighted, position: 0, setIndex: 0, restSec: 90));
    expect(await d.select(d.setLogs).get(), hasLength(1));
    await d.close();
    dir.deleteSync(recursive: true);
  });
}
