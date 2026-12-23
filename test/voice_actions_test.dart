import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/domain/food_estimate.dart';
import 'package:ojastrack/domain/nutrition.dart';
import 'package:ojastrack/domain/prep_library.dart';
import 'package:ojastrack/domain/prep_types.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/voice_intents.dart';
import 'package:ojastrack/features/body/body_controller.dart';
import 'package:ojastrack/features/voice/voice_actions.dart';

import 'alert_service_test.dart' show Rig;
import 'revision_screen_test.dart' show until;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  late Rig rig;
  late VoiceActions actions;
  late OjasDatabase db;

  setUp(() async {
    rig = await Rig.open();
    db = rig.app.db;
    actions = VoiceActions(today: rig.today, db: db, clock: rig.clock);
  });

  tearDown(() => rig.close());

  /// Parses [said] with what the app knows and logs it.
  Future<List<VoiceLog>> say(String said) => actions.applyAll(actions.understand([said]).intents);

  Future<String> addActivity(String title, KCategory category, {int minutesAhead = 0}) async {
    final id = await rig.today.addActivity(ActivitiesCompanion.insert(
      title: title,
      category: category,
      startMin: (rig.nowMin + minutesAhead).clamp(0, 1439),
      durationMin: 10,
      repeat: RepeatKind.days,
    ));
    await until(rig.today, () => rig.today.planOn(rig.today.day).any((p) => p.activity.id == id));
    return id;
  }

  /// Sets in today's finished sessions, once both streams have caught up.
  int setsToday() => rig.training.finishedOn(rig.today.day).fold(0, (n, s) => n + rig.training.setsOf(s.id).length);

  bool doneToday(String activityId) =>
      rig.today.planOn(rig.today.day).firstWhere((p) => p.activity.id == activityId).isDone;

  test('water lands in the log, ticks off the drink due now, and undo takes both back', () async {
    final drink = await addActivity('Drink water', KCategory.water);
    final logs = await say('drank 500 ml water');
    expect(logs.single.intent, isA<WaterIntent>());
    await until(rig.water, () => rig.water.todayMl == 500);
    await until(rig.today, () => doneToday(drink));

    await VoiceActions.undoAll(logs);
    await until(rig.water, () => rig.water.todayMl == 0);
    await until(rig.today, () => !doneToday(drink));
    final rows = await db.select(db.waterLogs).get();
    expect(rows.single.deletedAt, isNotNull); // a soft delete
  });

  test('a meal lands with its foods, protein, calories and slot; undo removes it', () async {
    final logs = await say('had 2 eggs and a roti for breakfast');
    await until(rig.meals, () => rig.meals.logsOn(rig.today.day).isNotEmpty);
    final meal = rig.meals.logsOn(rig.today.day).single;
    expect((meal.description, meal.proteinG, meal.kcal, meal.slot), ('2 eggs, 1 roti', 16, 249, 'Breakfast'));

    await logs.single.undo();
    await until(rig.meals, () => rig.meals.logsOn(rig.today.day).isEmpty);
  });

  test('study goes to the lesson the topic names, or to the track you named', () async {
    final track = await rig.prep.addTemplate(goBackendTrack);
    await until(rig.prep, () => rig.prep.itemsOf(track).length == goBackendTrack.itemCount);
    final lesson = rig.prep.itemsOf(track).firstWhere((l) => l.title.toLowerCase().contains('channels'));

    final topic = await say('studied channels for 45 minutes');
    await until(rig.prep, () => rig.prep.focus.length == 1);
    var f = rig.prep.focus.single;
    expect((f.trackId, f.lessonId, f.plannedMin, f.mode), (track, lesson.id, 45, FocusMode.learn));
    expect(f.endedAt!.difference(f.startedAt), const Duration(minutes: 45));
    expect(rig.prep.minutesToday(), 45);

    await topic.single.undo();
    await until(rig.prep, () => rig.prep.focus.isEmpty);

    await say('revised go backend for an hour');
    await until(rig.prep, () => rig.prep.focus.length == 1);
    f = rig.prep.focus.single;
    expect((f.trackId, f.lessonId, f.plannedMin, f.mode), (track, null, 60, FocusMode.revise));
  });

  test('a topic no lesson has is kept as the note', () async {
    await say('studied kubernetes operators for 20 minutes');
    await until(rig.prep, () => rig.prep.focus.length == 1);
    expect((rig.prep.focus.single.note, rig.prep.focus.single.plannedMin), ('kubernetes operators', 20));
  });

  test('a weigh-in lands in the body log as manual; undo soft-deletes it', () async {
    final logs = await say('weight seventy two point four');
    var rows = await db.select(db.bodyLogs).get();
    expect((rows.single.weightKg, rows.single.source, rows.single.day), (72.4, BodySource.manual, rig.today.todayKey));
    expect(rows.single.deletedAt, isNull);

    await logs.single.undo();
    rows = await db.select(db.bodyLogs).get();
    expect(rows.single.deletedAt, isNotNull);
  });

  test('with the body controller, a weigh-in goes through it and the profile weight follows', () async {
    final body = BodyController(rig.app, rig.clock);
    addTearDown(body.dispose);
    await until(body, () => body.loaded);
    final viaBody = VoiceActions(today: rig.today, db: db, clock: rig.clock, body: body);
    final logs = await viaBody.applyAll(viaBody.understand(['weight 74.4']).intents);
    var rows = await db.select(db.bodyLogs).get();
    expect((rows.single.weightKg, rows.single.source), (74.4, BodySource.manual));
    await until(rig.app, () => rig.app.profile!.weightKg == 74.4);

    await logs.single.undo();
    rows = await db.select(db.bodyLogs).get();
    expect(rows.single.deletedAt, isNotNull);
  });

  test('"done with gym" ticks off Gym in today’s plan; undo puts it back', () async {
    final gym = await rig.addSoon('Gym');
    await until(rig.today, () => rig.today.planOn(rig.today.day).any((p) => p.activity.id == gym));
    expect(actions.context().activities, contains('Gym'));

    final logs = await say('done with gym');
    expect((logs.single.intent as DoneIntent).activity, 'Gym');
    await until(rig.today, () => doneToday(gym));

    await logs.single.undo();
    await until(rig.today, () => !doneToday(gym));
  });

  test('saying something already done changes nothing', () async {
    final gym = await rig.addSoon('Gym');
    await until(rig.today, () => rig.today.planOn(rig.today.day).any((p) => p.activity.id == gym));
    await say('gym done');
    await until(rig.today, () => doneToday(gym));
    final again = await say('finished gym');
    await again.single.undo();
    expect(doneToday(gym), isTrue);
  });

  test('a workout is saved as a finished session with every set done; undo removes it', () async {
    final logs = await say('did 3 sets of 12 push-ups');
    await until(rig.training, () => setsToday() == 3);
    final s = rig.training.finishedOn(rig.today.day).single;
    expect(s.title, 'Push-ups');
    final sets = rig.training.setsOf(s.id);
    expect(sets.map((x) => (x.exercise, x.reps, x.done)), List.filled(3, ('Push-ups', 12, true)));
    expect(s.endedAt!.isAfter(s.startedAt), isTrue);

    await logs.single.undo();
    await until(rig.training, () => rig.training.finishedOn(rig.today.day).isEmpty);
  });

  test('cardio keeps its time, and the distance in the title', () async {
    await say('ran 5 km in 30 minutes');
    await until(rig.training, () => setsToday() == 1);
    final s = rig.training.finishedOn(rig.today.day).single;
    expect(s.title, 'Running · 5 km');
    expect(rig.training.setsOf(s.id).single.seconds, 1800);
    expect(s.endedAt!.difference(s.startedAt), const Duration(minutes: 30));
  });

  test('exercises said together share one session, which goes when both are undone', () async {
    final logs = await say('did 3 sets of 10 bench press at 60 kg and 3 sets of 12 incline dumbbell press');
    expect(logs, hasLength(2));
    await until(rig.training, () => setsToday() == 6);
    final s = rig.training.finishedOn(rig.today.day).single;
    expect(rig.training.exercisesIn(s.id).map((e) => e.name), ['Bench press', 'Incline dumbbell press']);
    expect(rig.training.setsOf(s.id).first.weightKg, 60);

    await logs.first.undo();
    await until(rig.training, () => rig.training.setsOf(s.id).length == 3);
    expect(rig.training.finishedOn(rig.today.day), hasLength(1));
    await logs.last.undo();
    await until(rig.training, () => rig.training.finishedOn(rig.today.day).isEmpty);
  });

  test('with a workout in progress, the sets join it', () async {
    final live = await rig.training.start(title: 'Legs');
    await until(rig.training, () => rig.training.active?.id == live);
    final logs = await say('did 20 squats');
    await until(rig.training, () => rig.training.setsOf(live).isNotEmpty);
    final set = rig.training.setsOf(live).single;
    expect((set.exercise, set.reps, set.done), ('Back squat', 20, true));
    expect(rig.training.active?.id, live);

    await logs.single.undo();
    await until(rig.training, () => rig.training.setsOf(live).isEmpty);
    expect(rig.training.active?.id, live);
  });

  test('a lift said without a weight uses the weight from last time', () async {
    await say('bench press 3 sets of 8 at 60 kg');
    await until(rig.training, () => rig.training.lastSetsFor('Bench press').isNotEmpty);
    final w = actions.understand(['bench press 3 sets of 5']).intents.single as WorkoutIntent;
    expect((w.sets, w.reps, w.kg), (3, 5, 60));
  });

  test('everything said at once lands, and undoing all of it leaves nothing', () async {
    final gym = await rig.addSoon('Gym');
    await until(rig.today, () => rig.today.planOn(rig.today.day).any((p) => p.activity.id == gym));
    final logs = await say('drank a glass of water and ate 2 bananas, weight 72.4 and done with gym');
    expect(logs.map((l) => l.intent.runtimeType), [WaterIntent, MealIntent, WeightIntent, DoneIntent]);
    expect(voiceLoggedMessage(logs), '4 things logged');
    await until(rig.today, () => doneToday(gym) && rig.water.todayMl == 250 && rig.meals.logsOn(rig.today.day).isNotEmpty);

    await VoiceActions.undoAll(logs);
    await until(rig.today, () => !doneToday(gym) && rig.water.todayMl == 0 && rig.meals.logsOn(rig.today.day).isEmpty);
    expect((await db.select(db.bodyLogs).get()).single.deletedAt, isNotNull);
  });

  test('what the app knows is handed to the parser', () async {
    await rig.prep.addTemplate(goBackendTrack);
    await rig.meals.save(const MealValues(slot: 'Breakfast', description: 'Protein oats', proteinG: 32, kcal: 450));
    await addActivity('Meditate', KCategory.routine, minutesAhead: 60);
    await until(rig.prep, () => rig.prep.tracks.isNotEmpty);
    await until(rig.meals, () => rig.meals.saved.isNotEmpty);
    final ctx = actions.context();
    expect(ctx.activities, contains('Meditate'));
    expect(ctx.tracks, contains('Go backend'));
    expect(ctx.meals.single.name, 'Protein oats');
    expect(ctx.usualWaterMl, 250);
  });

  test('one thing that can’t be saved doesn’t stop the rest, and is handed back', () async {
    final egg = foods.firstWhere((f) => f.name == 'egg');
    // A meal without a slot name breaks the meal log's rules, so it can't be saved.
    final meal = MealIntent([MealItem.ofFood(egg, 'egg', amount: 2)], slot: '');
    final failed = <VoiceIntent>[];
    final logs = await actions.applyAll([meal, const WaterIntent(300)], failed: failed);
    expect(failed, [meal]);
    expect(logs.single.intent, isA<WaterIntent>());
    await until(rig.water, () => rig.water.todayMl == 300);
    expect(await db.select(db.mealLogs).get(), isEmpty);
    expect(voiceAddedMessage(logs, failed: failed.length), '+300 ml water · 1 thing couldn’t be saved');
    expect(voiceAddedMessage(const [], failed: 2), '2 things couldn’t be saved. Try again.');
  });

  test('undoing all keeps going past one that can’t be undone', () async {
    final logs = await say('drank 300 ml water');
    await until(rig.water, () => rig.water.todayMl == 300);
    await VoiceActions.undoAll([
      ...logs,
      VoiceLog(const WaterIntent(1), () async => throw StateError('already gone')),
    ]);
    await until(rig.water, () => rig.water.todayMl == 0);
  });

  test('of the recogniser’s guesses, the one that makes sense wins', () {
    final r = actions.understand(['the weather is nice', 'drank two glasses of water']);
    expect(r.text, 'drank two glasses of water');
    expect((r.intents.single as WaterIntent).ml, 500);
    expect(actions.understand(['hello there']).intents.single, isA<UnknownIntent>());
  });
}

