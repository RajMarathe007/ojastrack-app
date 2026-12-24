import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/exercise_library.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/training.dart';
import 'package:ojastrack/domain/training_types.dart';
import 'package:ojastrack/features/masters/exercise_writes.dart';
import 'package:ojastrack/features/train/train_screen.dart';
import 'package:ojastrack/features/train/workout_editor.dart';

import 'support/interviews_rig.dart' show settle, until;
import 'support/masters_rig.dart';

final _t0 = DateTime(2026, 12, 1);

SetLogRow set(String exercise, {double? kg, int? reps, int? seconds, bool done = true, int index = 0,
        ExerciseKind kind = ExerciseKind.weighted}) =>
    SetLogRow(
      id: '$exercise-$index-$kg-$reps-$seconds',
      createdAt: _t0,
      updatedAt: _t0,
      sessionId: 's',
      exercise: exercise,
      kind: kind,
      position: 0,
      setIndex: index,
      reps: reps,
      weightKg: kg,
      seconds: seconds,
      restSec: 90,
      done: done,
    );

ActivityRow workout(String id, int mask) => ActivityRow(
      id: id,
      createdAt: _t0,
      updatedAt: _t0,
      title: id,
      category: KCategory.workout,
      startMin: 18 * 60,
      durationMin: 60,
      repeat: RepeatKind.days,
      daysMask: mask,
      active: true,
    );

void main() {
  group('exercise library', () {
    test('typed names find the right exercise, most specific first', () {
      String? name(String t) => guessExercise(t)?.name;
      expect(name('db bench'), 'Dumbbell bench press');
      expect(name('Incline bench'), 'Incline dumbbell press');
      expect(name('bench'), 'Bench press');
      expect(name('bench dips'), 'Dips');
      expect(name('rear delt fly'), 'Rear delt fly');
      expect(name('cable crossover'), 'Chest fly');
      expect(name('leg curl'), 'Leg curl');
      expect(name('bicep curls'), 'Bicep curl');
      expect(name('tricep rope pushdown'), 'Triceps pushdown');
      expect(name('jump rope'), 'Jump rope');
      expect(name('romanian deadlift'), 'Romanian deadlift');
      expect(name('deadlifts'), 'Deadlift');
      expect(name('barbell rows'), 'Barbell row');
      expect(name('rowing machine'), 'Rowing machine');
      expect(name('crunches'), 'Crunches');
      expect(name('walking lunges'), 'Lunges');
      expect(name('air squats'), 'Bodyweight squats');
      expect(name('squat'), 'Back squat');
      expect(name('chin-ups'), 'Pull-ups');
      expect(name('treadmill'), 'Running');
      expect(name('something new'), isNull);
      expect(muscleOf('OHP'), Muscle.shoulders);
    });

    test('search matches meaning and names, or lists a muscle', () {
      expect(searchExercises('squat').first.name, 'Back squat');
      expect(searchExercises('squat').map((e) => e.name), containsAll(['Front squat', 'Goblet squat']));
      expect(searchExercises('', muscle: Muscle.back).every((e) => e.muscle == Muscle.back), isTrue);
      expect(searchExercises('', muscle: Muscle.back), isNotEmpty);
    });

    test('drafts get library defaults and readable summaries', () {
      final bench = ExerciseDraft.forName('bench press');
      expect(bench.name, 'Bench press');
      expect((bench.kind, bench.sets, bench.reps, bench.restSec), (ExerciseKind.weighted, 3, 8, 120));
      expect(bench.summary, '3 × 8 · rest 2:00');
      expect(bench.copyWith(weightKg: 60).summary, '3 × 8 · 60 kg · rest 2:00');
      expect(ExerciseDraft.forName('plank').summary, '3 × 45 s · rest 45 s');
      expect(ExerciseDraft.forName('treadmill').summary, '20 min');
      expect(ExerciseDraft.forName('my move').kind, ExerciseKind.weighted);
      final timed = bench.withKind(ExerciseKind.timed);
      expect((timed.reps, timed.seconds, timed.weightKg), (null, 45, null));
      expect(estimateMinutes([bench, ExerciseDraft.forName('plank')]), 10);
    });
  });

  group('progressive overload', () {
    test('first time uses the plan, or asks you to pick a weight', () {
      final p = suggestProgression(kind: ExerciseKind.weighted, last: const [], targetSets: 3, targetReps: 8);
      expect(p.firstTime, isTrue);
      expect(p.target.weightKg, isNull);
      expect(p.reason, startsWith('First time: pick a weight'));
      final q = suggestProgression(
          kind: ExerciseKind.weighted, last: const [], targetSets: 3, targetReps: 8, planWeightKg: 40);
      expect(q.target.describe(ExerciseKind.weighted), '40 kg × 8');
    });

    test('hit every set and the weight goes up; fall short and you repeat it', () {
      final hit = [for (var i = 0; i < 3; i++) set('Bench press', kg: 60, reps: 8, index: i)];
      final up = suggestProgression(kind: ExerciseKind.weighted, last: hit, targetSets: 3, targetReps: 8);
      expect(up.up, isTrue);
      expect(up.target.weightKg, 62.5);
      expect(up.reason, '+2.5 kg: you hit 3 × 8 at 60 kg last time');

      final short = [...hit.take(2), set('Bench press', kg: 60, reps: 6, index: 2)];
      final same = suggestProgression(kind: ExerciseKind.weighted, last: short, targetSets: 3, targetReps: 8);
      expect(same.up, isFalse);
      expect(same.target.weightKg, 60);
      expect(same.reason, 'Same weight: last time 60 kg × 8, 8, 6');

      // Sets left undone do not count.
      final partly = [...hit.take(2), set('Bench press', kg: 60, reps: 8, index: 2, done: false)];
      expect(suggestProgression(kind: ExerciseKind.weighted, last: partly, targetSets: 3, targetReps: 8).up, isFalse);
    });

    test('bodyweight adds a rep, timed adds time', () {
      final reps = [for (var i = 0; i < 3; i++) set('Pull-ups', reps: 8, index: i, kind: ExerciseKind.bodyweight)];
      final p = suggestProgression(kind: ExerciseKind.bodyweight, last: reps, targetSets: 3, targetReps: 8);
      expect((p.up, p.target.reps), (true, 9));
      final hold = [for (var i = 0; i < 3; i++) set('Plank', seconds: 45, index: i, kind: ExerciseKind.timed)];
      final t = suggestProgression(kind: ExerciseKind.timed, last: hold, targetSets: 3, targetSeconds: 45);
      expect((t.up, t.target.seconds), (true, 50));
      final run = [set('Running', seconds: 1200, kind: ExerciseKind.timed)];
      expect(suggestProgression(kind: ExerciseKind.timed, last: run, targetSets: 1, targetSeconds: 1200).target.seconds,
          1260);
    });
  });

  group('records and totals', () {
    test('a record beats your best estimated max; first attempts are a baseline', () {
      expect(estimatedMax(100, 1), 100);
      expect(estimatedMax(60, 8), closeTo(76, 0.01));
      final session = [
        set('Bench press', kg: 62.5, reps: 8, index: 0),
        set('Bench press', kg: 62.5, reps: 6, index: 1),
        set('Lateral raise', kg: 8, reps: 12),
        set('Plank', seconds: 50, kind: ExerciseKind.timed),
      ];
      final records = personalRecords(session, (key) => switch (key) {
            'bench press' => estimatedMax(60, 8),
            'lateral raise' => estimatedMax(10, 12),
            _ => null, // never done before
          });
      expect(records.map((r) => (r.exercise, r.setIndex)), [('Bench press', 0)]);
    });

    test('volume, muscle balance and the balance tip', () {
      final sets = [
        for (var i = 0; i < 12; i++) set('Bench press', kg: 50, reps: 10, index: i),
        for (var i = 0; i < 3; i++) set('Barbell row', kg: 40, reps: 10, index: i),
        set('Running', seconds: 1500, kind: ExerciseKind.timed),
        set('Bench press', kg: 50, reps: 10, index: 99, done: false),
      ];
      expect(volumeOf(sets), 12 * 500 + 3 * 400);
      final b = muscleBalance(sets);
      expect(b.sets[Muscle.chest], 12);
      expect(b.sets[Muscle.back], 3);
      expect(b.cardioMinutes, 25);
      expect(balanceTip(b.sets), startsWith('Shoulders: 0 sets'));
      expect(balanceTip({Muscle.chest: 3}), isNull); // too little training to judge
      // A workout coming up that trains it: the next muscle behind instead.
      expect(balanceTip(b.sets, coming: {Muscle.shoulders: 'Push day today'}), startsWith('Arms: 0 sets'));
      final all = {for (final m in Muscle.strength) m: 'Full body tomorrow'};
      expect(balanceTip(b.sets, coming: all), 'Shoulders: 0 sets in the last 7 days. Full body tomorrow takes care of it.');
    });
  });

  test('splits suit your activity level and cover the right days', () {
    expect(recommendedSplit(ActivityLevel.sedentary).id, 'home');
    expect(recommendedSplit(ActivityLevel.moderate).name, 'Push · Pull · Legs');
    expect(recommendedSplit(ActivityLevel.athlete).daysPerWeek, 6);
    expect(splitTemplates.firstWhere((t) => t.id == 'upper').daysPerWeek, 4);
    for (final t in splitTemplates) {
      for (final p in t.plans) {
        for (final e in p.exercises) {
          expect(guessExercise(e)?.name, e, reason: '${t.name}: $e should be a library exercise');
        }
      }
    }
  });

  test('a workout takes over the days of a schedule workout without exercises', () {
    final generic = workout('Strength training', 1 | 4 | 16); // Mon, Wed, Fri
    final linked = workout('Pull day', 4);
    final taken = takeOverDays(
      mask: 1 | 8, // Mon, Thu
      ownActivityId: null,
      activities: [generic, linked],
      linkedActivityIds: {'Pull day'},
    );
    expect(taken.single.$1.title, 'Strength training');
    expect(taken.single.$2, 4 | 16); // keeps Wed and Fri
    expect(takeOverDays(mask: 0, ownActivityId: null, activities: [generic], linkedActivityIds: const {}), isEmpty);
    expect(
        takeOverDays(mask: 1 | 4 | 16, ownActivityId: null, activities: [generic], linkedActivityIds: const {})
            .single
            .$2,
        0);
  });

  test('formatting', () {
    expect((fmtWeight(62.5), fmtWeight(60), fmtWeight(61.25)), ('62.5', '60', '61.25'));
    expect((fmtSeconds(45), fmtSeconds(90), fmtSeconds(1200)), ('45 s', '1:30', '20 min'));
    expect((fmtVolume(12450), fmtVolume(41500, short: true)), ('12,450 kg', '41.5 t'));
    expect(const SetTarget(reps: 12).describe(ExerciseKind.bodyweight), '12 reps');
    expect((fmtVolume(12030, short: true), daysLabel(1), daysLabel(1 | 4 | 16), daysLabel(0)),
        ('12 t', 'Mondays', 'Mon, Wed, Fri', 'Any day'));
  });

  group('on a phone', () {
    setUpAll(() {
      GoogleFonts.config.allowRuntimeFetching = false;
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    });

    testWidgets('the Train tab fits twice the text size: to start, ready, under way and done', (tester) async {
      tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const long = 'Single-arm landmine press with a pause at the top';
      late MastersRig rig;
      await tester.runAsync(() async {
        rig = await MastersRig.open();
        await addProfile(rig);
        await rig.masters.saveExercise(null, ExerciseForm(name: long, muscle: Muscle.shoulders));
        await until(rig.masters, () => rig.masters.exerciseBook.yoursCount == 1);
      });

      // The app's own fonts, as the phone has them.
      Future<void> check(String state) async {
        await tester.pumpWidget(rig.wrap(const Scaffold(body: TrainScreen())));
        await tester.runAsync(GoogleFonts.pendingFonts);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: state);
        final list = listIn(TrainScreen);
        await scrollThrough(tester, list, state);
        await backToTop(tester, list);
      }

      await check('nothing planned yet');
      await tester.runAsync(() async {
        await rig.training.savePlan(
          PlanDraft(
            name: 'Upper body strength and conditioning',
            daysMask: DayMask.everyDay,
            exercises: [
              for (final n in ['Bench press', 'Pull-ups', long, 'Plank'])
                ExerciseDraft.forName(n, book: rig.masters.exerciseBook),
            ],
          ),
          activities: rig.today.activities,
        );
        await until(rig.training, () => rig.training.plans.length == 1);
        await until(rig.today, () => rig.today.activities.length == 1);
      });
      await check('a workout ready');
      expect(find.text('Start workout'), findsOneWidget);

      late String id;
      await tester.runAsync(() async {
        id = await rig.training.start(plan: rig.training.plans.single);
        await until(rig.training, () => rig.training.active?.id == id && rig.training.setsOf(id).isNotEmpty);
      });
      await check('a workout under way');
      expect(find.text('Resume'), findsOneWidget);

      await tester.runAsync(() async {
        for (final s in rig.training.setsOf(id)) {
          await rig.training.toggleSet(s);
        }
        await rig.training.finish(id);
        await until(rig.training, () => rig.training.active == null && rig.training.finished.length == 1);
      });
      await check('a workout done, its muscles in the balance');
      expect(find.text('See workout'), findsOneWidget);
      await closeRig(tester, rig);
    });

    testWidgets("the workout editor's back button says what it is to screen readers", (tester) async {
      final semantics = tester.ensureSemantics();
      late MastersRig rig;
      await tester.runAsync(() async => rig = await MastersRig.open());
      await tester.pumpWidget(rig.wrap(const WorkoutEditorScreen(draft: PlanDraft(name: 'Push day'))));
      await settle(tester);
      final back = find.bySemanticsLabel('Back');
      expect(back, findsOneWidget);
      expect(tester.getSemantics(back), isSemantics(isButton: true, hasTapAction: true));
      semantics.dispose();
      await closeRig(tester, rig);
    });
  });
}
