import 'package:drift/drift.dart' show OrderingTerm, Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/domain/exercise_book.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/training.dart';
import 'package:ojastrack/domain/training_types.dart';
import 'package:ojastrack/features/backup/export.dart' show cellText;
import 'package:ojastrack/features/masters/exercise_editor.dart';
import 'package:ojastrack/features/masters/exercise_writes.dart';
import 'package:ojastrack/features/masters/exercises_screen.dart';
import 'package:ojastrack/features/masters/masters_controller.dart';
import 'package:ojastrack/features/masters/workout_plans_screen.dart';
import 'package:ojastrack/features/train/train_screen.dart';
import 'package:ojastrack/features/train/train_sheets.dart';
import 'package:ojastrack/features/train/training_controller.dart';

import 'support/interviews_rig.dart' show settle, until, waitFor;
import 'support/masters_rig.dart';

final _t = DateTime(2026, 12, 20, 9);

ExerciseDraft _ex(String name, {int sets = 3}) =>
    ExerciseDraft(name: name, kind: ExerciseKind.weighted, sets: sets, reps: 8, restSec: 90);

/// A finished session of [names], each done in two sets.
Future<void> _logSession(TrainingController training, List<String> names) => training.repo.startSession(
      WorkoutSessionsCompanion.insert(day: '2026-12-20', title: 'Legs', startedAt: _t, endedAt: Value(_t)),
      [
        for (final (p, n) in names.indexed)
          for (var i = 0; i < 2; i++)
            SetLogsCompanion.insert(
              sessionId: '',
              exercise: n,
              kind: ExerciseKind.weighted,
              position: p,
              setIndex: i,
              reps: const Value(8),
              weightKg: const Value(60),
              restSec: 90,
              done: const Value(true),
            ),
      ],
    );

Future<void> _photo(OjasDatabase db, PhotoKind kind, String refId) => db.into(db.photos).insert(
      PhotosCompanion.insert(kind: kind, refId: Value(refId), day: '2026-12-20', takenAt: _t),
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('With the database', () {
    late OjasDatabase db;
    late OjasClock clock;
    late MastersController masters;
    late TrainingController training;

    setUp(() async {
      db = OjasDatabase(NativeDatabase.memory());
      clock = OjasClock();
      masters = MastersController(db);
      training = TrainingController(db, clock)..exerciseBook = (() => masters.exerciseBook);
      await until(masters, () => masters.loaded);
      await until(training, () => training.loaded);
    });

    tearDown(() async {
      training.dispose();
      masters.dispose();
      clock.dispose();
      await db.close();
    });

    Future<ExerciseEntry> addExercise(ExerciseForm form) async {
      final id = await masters.saveExercise(null, form);
      await until(masters, () => masters.exerciseBook.byId(id) != null);
      return masters.exerciseBook.byId(id)!;
    }

    Future<WorkoutPlanRow> addPlan(String name, {int days = 0, List<ExerciseDraft> exercises = const []}) async {
      final before = training.plans.length;
      await training.savePlan(PlanDraft(name: name, daysMask: days, exercises: exercises), activities: const []);
      await until(training, () => training.plans.length == before + 1);
      return training.plans.firstWhere((p) => p.name == name);
    }

    test('renaming your exercise moves its workouts, sets and photos in one go', () async {
      final hack = await addExercise(ExerciseForm(name: 'Hack squat', muscle: Muscle.legs));
      await addPlan('Legs', exercises: [_ex('hack  squat'), _ex('Back squat')]);
      await _logSession(training, ['HACK SQUAT', 'Back squat']);
      await _photo(db, PhotoKind.exercise, 'hack squat');
      await _photo(db, PhotoKind.exercise, 'back squat');
      await _photo(db, PhotoKind.meal, 'hack squat');
      await until(training, () => training.historyOf('hack squat').isNotEmpty);

      final uses = await masters.repo.exerciseNameUses('Hack Squat');
      expect((uses.plans, uses.sets), (1, 2));

      await masters.renameExercise(hack, ExerciseForm.of(hack)..name = 'Machine hack squat');
      await until(masters, () => masters.exerciseBook.byId(hack.id)?.name == 'Machine hack squat');
      expect(masters.exerciseBook.byId(hack.id)!.name, 'Machine hack squat');

      final plan = await db.select(db.planExercises).get();
      expect({for (final e in plan) e.name}, {'Machine hack squat', 'Back squat'});
      final sets = await db.select(db.setLogs).get();
      expect(sets.where((s) => s.exercise == 'Machine hack squat'), hasLength(2));
      expect(sets.where((s) => s.exercise == 'Back squat'), hasLength(2));
      final photos = await (db.select(db.photos)..orderBy([(p) => OrderingTerm.asc(p.refId)])).get();
      expect(
        {for (final p in photos) (p.kind, p.refId)},
        {(PhotoKind.exercise, 'machine hack squat'), (PhotoKind.exercise, 'back squat'), (PhotoKind.meal, 'hack squat')},
      );
      // Everything renamed was stamped, so sync passes it on.
      expect(sets.where((s) => s.exercise == 'Machine hack squat').every((s) => s.updatedAt.isAfter(_t)), isTrue);
      await until(training, () => training.historyOf('Machine hack squat').isNotEmpty);
      expect(training.historyOf('hack squat'), isEmpty);
    });

    test('deleting your exercise keeps the names in workouts and history', () async {
      final hack = await addExercise(ExerciseForm(name: 'Hack squat', muscle: Muscle.fullBody));
      await addPlan('Legs', exercises: [_ex('Hack squat')]);
      expect(masters.exerciseBook.muscleOf('Hack squat'), Muscle.fullBody);
      await masters.deleteExercise(hack.id);
      await until(masters, () => masters.exerciseBook.byId(hack.id) == null);
      expect((await db.select(db.planExercises).getSingle()).name, 'Hack squat');
      // Back to the library's guess.
      expect(masters.exerciseBook.muscleOf('Hack squat'), Muscle.legs);
      await masters.restoreExercise(hack.id);
      await until(masters, () => masters.exerciseBook.byId(hack.id) != null);
    });

    test('the export names your exercise\'s muscles and equipment as the app shows them', () {
      final t = db.customExercises;
      expect(cellText(t, t.regions, 'quads,glutes'), 'Quads, Glutes');
      // A muscle this version doesn't know stays as it was kept.
      expect(cellText(t, t.regions2, 'adductors, wings'), 'Inner thighs, wings');
      expect(cellText(t, t.equipment, Equipment.pullUpBar), 'Pull-up bar');
      expect(cellText(t, t.equipment, 'jetpack'), 'jetpack');
    });

    test('targets for a new workout come from your exercise', () async {
      await addExercise(ExerciseForm(name: 'Sled push', muscle: Muscle.legs, sets: 5, reps: 6, stepKg: 10));
      final p = training.progressionFor('Sled push', ExerciseKind.weighted);
      expect((p.firstTime, p.target.reps), (true, 6));
      final d = ExerciseDraft.forName('sled PUSH', book: training.exerciseBook());
      expect((d.name, d.sets, d.reps), ('Sled push', 5, 6));
    });

    test('Move up and Move down write the order', () async {
      await addPlan('Push');
      await addPlan('Pull');
      await addPlan('Legs');
      expect([for (final p in training.plans) p.name], ['Push', 'Pull', 'Legs']);
      await training.movePlan(training.plans[2], -1);
      await until(training, () => training.plans[1].name == 'Legs');
      expect([for (final p in training.plans) p.name], ['Push', 'Legs', 'Pull']);
      final rows = await db.select(db.workoutPlans).get();
      expect({for (final r in rows) r.name: r.position}, {'Push': 0, 'Legs': 1, 'Pull': 2});
      // The first can't go further up, nor the last further down.
      await training.movePlan(training.plans.first, -1);
      await training.movePlan(training.plans.last, 1);
      expect([for (final p in training.plans) p.name], ['Push', 'Legs', 'Pull']);
      await training.movePlan(training.plans.first, 1);
      await until(training, () => training.plans.first.name == 'Legs');
      expect([for (final p in training.plans) p.name], ['Legs', 'Push', 'Pull']);
    });

    test('Duplicate copies the workout and its exercises, without days in your plan', () async {
      final push = await addPlan('Push', days: DayMask.everyDay, exercises: [_ex('Bench press', sets: 4), _ex('Dips')]);
      await addPlan('Pull');
      expect(push.activityId, isNotNull);
      final id = await training.duplicatePlan(push);
      await until(training, () => training.plans.length == 3 && training.exercisesOf(id).length == 2);
      expect([for (final p in training.plans) p.name], ['Push', 'Push copy', 'Pull']);
      final copy = training.planById(id)!;
      expect(copy.activityId, isNull);
      expect(copy.iconKey, push.iconKey);
      expect([for (final e in training.exercisesOf(id)) (e.name, e.sets)], [('Bench press', 4), ('Dips', 3)]);
      // The original keeps its exercises and its days.
      expect(training.exercisesOf(push.id), hasLength(2));
      expect((await db.select(db.activities).get()).where((a) => a.deletedAt == null), hasLength(1));
      // A second copy gets a name of its own.
      final again = await training.duplicatePlan(push);
      await until(training, () => training.planById(again) != null);
      expect(training.planById(again)!.name, 'Push copy 2');
      expect(TrainingController.copyName('x' * 40, const {}).length, 40);
    });

    test('Delete takes the plan, its exercises and its days together, and Undo brings them all back', () async {
      final push = await addPlan('Push', days: DayMask.everyDay, exercises: [_ex('Bench press'), _ex('Dips')]);
      // An exercise taken out of the plan before stays out.
      final old = await db.into(db.planExercises).insertReturning(PlanExercisesCompanion.insert(
            planId: push.id,
            position: 9,
            name: 'Chest fly',
            kind: ExerciseKind.weighted,
            sets: 3,
            restSec: 60,
            deletedAt: Value(DateTime(2026, 1, 1)),
          ));
      final at = await training.deletePlan(push);
      await until(training, () => training.plans.isEmpty);
      expect(at.millisecond, 0);
      final plan = await (db.select(db.workoutPlans)..where((p) => p.id.equals(push.id))).getSingle();
      expect(plan.deletedAt, at);
      final exercises = await (db.select(db.planExercises)..where((e) => e.planId.equals(push.id))).get();
      expect([for (final e in exercises) if (e.id != old.id) e.deletedAt], [at, at]);
      final activity = await (db.select(db.activities)..where((a) => a.id.equals(push.activityId!))).getSingle();
      expect(activity.deletedAt, at);

      await training.restorePlan(push, at);
      await until(training, () => training.plans.length == 1 && training.exercisesOf(push.id).length == 2);
      expect([for (final e in training.exercisesOf(push.id)) e.name], ['Bench press', 'Dips']);
      final back = await (db.select(db.activities)..where((a) => a.id.equals(push.activityId!))).getSingle();
      expect(back.deletedAt, isNull);
      final still = await (db.select(db.planExercises)..where((e) => e.id.equals(old.id))).getSingle();
      expect(still.deletedAt, DateTime(2026, 1, 1));
    });
  });

  group('On screen', () {
    setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

    void usePhone(WidgetTester tester) {
      tester.view.physicalSize = const Size(1236, 2676); // Galaxy S24 Ultra at 3x
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
    }

    testWidgets('renaming your exercise asks first, then renames it everywhere', (tester) async {
      usePhone(tester);
      late MastersRig rig;
      await tester.runAsync(() async {
        rig = await MastersRig.open();
        await rig.masters.saveExercise(null, ExerciseForm(name: 'Hack squat', muscle: Muscle.legs));
        await until(rig.masters, () => rig.masters.exerciseBook.yoursCount == 1);
        await _logSession(rig.training, ['Hack squat']);
      });
      await tester.pumpWidget(rig.wrap(const ExercisesScreen()));
      await settle(tester);
      expect(find.textContaining('65 built in · 1 yours'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Search exercises'), 'hack');
      await settle(tester);
      await tester.tap(find.descendant(of: find.byType(ExerciseRow), matching: find.text('Hack squat')));
      await settle(tester);
      expect(find.text('Edit exercise'), findsOneWidget);
      final name = find.descendant(of: find.byType(ExerciseEditor), matching: find.byType(TextField)).first;

      // A name another exercise has is refused at once.
      await tester.enterText(name, 'Front squat');
      await tester.pump();
      expect(find.text('There is already an exercise called Front squat'), findsOneWidget);

      // Cancel leaves everything as it was.
      await tester.enterText(name, 'Machine hack squat');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await waitFor(tester, () => find.text('Rename "Hack squat" everywhere?').evaluate().isNotEmpty);
      expect(find.textContaining('Past workouts will show the new name'), findsOneWidget);
      expect(find.textContaining('2 logged sets'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(find.text('Edit exercise'), findsOneWidget);
      expect(rig.masters.exerciseBook.find('Hack squat')!.isYours, isTrue);

      await tester.tap(find.text('Save'));
      await waitFor(tester, () => find.text('Rename').evaluate().isNotEmpty);
      await tester.tap(find.text('Rename'));
      await waitFor(tester, () => rig.masters.exerciseBook.exact('Machine hack squat') != null);
      await settle(tester);
      expect(find.text('Edit exercise'), findsNothing);
      late List<SetLogRow> sets;
      await tester.runAsync(() async => sets = await rig.db.select(rig.db.setLogs).get());
      expect({for (final s in sets) s.exercise}, {'Machine hack squat'});
      expect(tester.takeException(), isNull);
      await closeRig(tester, rig);
    });

    testWidgets('the picker offers yours under Mine, leaves hidden ones out and caps the name', (tester) async {
      usePhone(tester);
      late MastersRig rig;
      await tester.runAsync(() async {
        rig = await MastersRig.open();
        await rig.masters.saveExercise(null, ExerciseForm(name: 'Hack squat', muscle: Muscle.legs, sets: 4, reps: 8));
        final back = ExerciseBook.builtIn.builtInNamed('Back squat')!;
        await rig.masters.saveExercise(back, ExerciseForm.of(back)..hidden = true);
        await until(rig.masters, () => rig.masters.exerciseBook.yoursCount == 1 && rig.masters.exerciseBook.hiddenCount == 1);
      });
      ExerciseDraft? picked;
      await tester.pumpWidget(rig.wrap(Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(onPressed: () async => picked = await showExercisePicker(context), child: const Text('pick')),
          ),
        ),
      )));
      await tester.tap(find.text('pick'));
      await settle(tester);
      // The typed name can't run past what a name can hold.
      expect(tester.widget<TextField>(find.byType(TextField)).maxLength, 60);
      await tester.enterText(find.byType(TextField), 'squat');
      await settle(tester);
      expect(find.text('Mine'), findsOneWidget);
      expect(find.text('Hack squat'), findsOneWidget);
      expect(find.text('Front squat'), findsOneWidget);
      expect(find.text('Back squat'), findsNothing);
      await tester.tap(find.text('Hack squat'));
      await settle(tester);
      expect((picked!.name, picked!.sets, picked!.reps), ('Hack squat', 4, 8));

      // A hidden exercise typed in full is still known.
      await tester.tap(find.text('pick'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'back squat');
      await settle(tester);
      await tester.tap(find.text('Add "back squat"'));
      await settle(tester);
      expect(picked!.name, 'Back squat');
      expect(tester.takeException(), isNull);
      await closeRig(tester, rig);
    });

    testWidgets('Workout plans: swipe one away and Undo brings it back; hold one to move it', (tester) async {
      usePhone(tester);
      late MastersRig rig;
      await tester.runAsync(() async {
        rig = await MastersRig.open();
        for (final name in ['Push', 'Pull']) {
          await rig.training.savePlan(PlanDraft(name: name, daysMask: DayMask.everyDay, exercises: [_ex('Dips')]),
              activities: rig.today.activities);
          await until(rig.training, () => rig.training.plans.any((p) => p.name == name));
        }
        await until(rig.today, () => rig.today.activities.length == 2);
      });
      await tester.pumpWidget(rig.wrap(const WorkoutPlansScreen()));
      await settle(tester);
      expect(find.text('Workout plans'), findsOneWidget);
      expect(find.textContaining('2 workouts · 2 in your plan'), findsOneWidget);

      await tester.drag(find.text('Push'), const Offset(-600, 0));
      await settle(tester);
      await waitFor(tester, () => rig.training.plans.length == 1);
      expect(find.text('Push'), findsNothing);
      await tester.tap(find.text('Undo'));
      await waitFor(tester, () => rig.training.plans.length == 2 && rig.today.activities.length == 2);
      await settle(tester);
      expect(find.text('Push'), findsOneWidget);

      await tester.longPress(find.text('Pull'));
      await settle(tester);
      expect(find.text('Move down'), findsNothing);
      await tester.tap(find.text('Move up'));
      await waitFor(tester, () => rig.training.plans.first.name == 'Pull');
      await settle(tester);
      expect(tester.getTopLeft(find.text('Pull')).dy, lessThan(tester.getTopLeft(find.text('Push')).dy));
      expect(tester.takeException(), isNull);
      await closeRig(tester, rig);
    });

    testWidgets('Manage on Train\'s My workouts opens Workout plans', (tester) async {
      usePhone(tester);
      late MastersRig rig;
      await tester.runAsync(() async {
        rig = await MastersRig.open();
        await rig.app.createProfile(ProfilesCompanion.insert(
          name: 'Test',
          weightKg: 64,
          heightCm: const Value(165),
          goal: Goal.buildMuscle,
          activityLevel: ActivityLevel.moderate,
        ));
        await until(rig.app, () => rig.app.profile != null);
        await rig.training.savePlan(PlanDraft(name: 'Push', exercises: [_ex('Dips')]), activities: rig.today.activities);
        await until(rig.training, () => rig.training.plans.length == 1);
      });
      await tester.pumpWidget(rig.wrap(const TrainScreen()));
      await settle(tester);
      final train = find.descendant(of: find.byType(TrainScreen), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('Manage'), 300, scrollable: train);
      await settle(tester);
      await tester.tap(find.text('Manage'));
      await settle(tester);
      expect(find.byType(WorkoutPlansScreen), findsOneWidget);
      expect(find.textContaining('1 workout · 0 in your plan'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await closeRig(tester, rig);
    });
  });
}
