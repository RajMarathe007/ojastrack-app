import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/activity_types.dart' show ActivityTypeBook;
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/domain/food_estimate.dart';
import 'package:ojastrack/domain/nutrition.dart';
import 'package:ojastrack/domain/prep_library.dart';
import 'package:ojastrack/domain/prep_types.dart';
import 'package:ojastrack/domain/schedule.dart' show PlannedItem;
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/voice_intents.dart';
import 'package:ojastrack/features/body/body_controller.dart';
import 'package:ojastrack/features/voice/voice_actions.dart';

import 'alert_service_test.dart' show Rig, eventually;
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

  test('plans left without a time are named in the line after Add all', () {
    expect(voiceAddedMessage(const [], untimed: ['Call the plumber']), 'Call the plumber wasn’t added: no time set');
    expect(voiceAddedMessage(const [], untimed: ['Call the plumber', 'Pay the rent']),
        '2 plans weren’t added: no time set');
    expect(voiceAddedMessage(const [], failed: 1, untimed: ['Call the plumber']),
        '1 thing couldn’t be saved · Call the plumber wasn’t added: no time set');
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

  test('“gym done” ticks off the plan’s workout by what it is, whatever it is called', () async {
    final id = await rig.today.addActivity(ActivitiesCompanion.insert(
      title: 'Strength training',
      category: KCategory.workout,
      iconKey: const Value('gym'),
      startMin: 18 * 60,
      durationMin: 60,
      repeat: RepeatKind.days,
    ));
    await until(rig.today, () => rig.today.planOn(rig.today.day).any((p) => p.activity.id == id));
    final plan = actions.context().plan.single;
    expect((plan.title, plan.iconKey, plan.category), ('Strength training', 'gym', KCategory.workout));

    final logs = await say('gym done');
    expect((logs.single.intent as DoneIntent).activity, 'Strength training');
    await until(rig.today, () => doneToday(id));
    await logs.single.undo();
    await until(rig.today, () => !doneToday(id));
  });

  test('something done that isn’t in today’s plan says how long it will be', () {
    expect(actions.understand(['gym done']).intents.single.summary, 'Gym done · 60 min · added to today');
    expect(actions.understand(['finished reading']).intents.single.summary, 'Reading done · 30 min · added to today');
    expect(
      actions.understand(['I meditated for 20 minutes']).intents.single.summary,
      'Meditation done · 20 min · added to today',
    );
  });

  test('yoga, a walk or a run with nothing like it planned goes to the training log', () {
    expect(actions.understand(['did yoga']).intents.single.summary, 'Yoga 10 min');
    expect(actions.understand(['went for a walk']).intents.single, isA<WorkoutIntent>());
    expect(actions.understand(['went for a run']).intents.single, isA<WorkoutIntent>());
  });

  test('one thing done said two ways is added once', () {
    final gym = actions.understand(['went to the gym and worked out']).intents;
    expect([for (final i in gym) i.summary], ['Gym done · 60 min · added to today']);
    final calm = actions.understand(['meditated for 10 minutes and meditation done']).intents;
    expect([for (final i in calm) i.summary], ['Meditation done · 10 min · added to today']);
  });

  test('just after midnight, something done keeps the minutes said', () async {
    rig.clock.previewAt(10);
    final logs = await say('I meditated for 30 minutes');
    expect(logs.single.intent.summary, 'Meditation done · 30 min · added to today');
    PlannedItem? added() => rig.today.planOn(rig.today.day).where((p) => p.activity.title == 'Meditation').firstOrNull;
    await until(rig.today, () => added()?.isDone ?? false);
    final a = added()!.activity;
    expect((a.startMin, a.durationMin), (0, 30));
    await VoiceActions.undoAll(logs);
  });

  test('something done that isn’t in today’s plan is added to today, done; undo takes it away', () async {
    rig.clock.previewAt(12 * 60);
    final said = actions.understand(['I meditated for 15 minutes']).intents;
    final logs = await actions.applyAll(said);
    expect(logs.single.intent.summary, 'Meditation done · 15 min · added to today');
    PlannedItem? added() => rig.today.planOn(rig.today.day).where((p) => p.activity.title == 'Meditation').firstOrNull;
    await until(rig.today, () => added()?.isDone ?? false);
    final a = added()!.activity;
    expect((a.category, a.iconKey, a.repeat, a.onceDay, a.alertBefore),
        (KCategory.routine, 'meditate', RepeatKind.once, rig.today.todayKey, -1));
    expect(a.durationMin, 15);
    expect(a.startMin, inInclusiveRange(12 * 60 - 15, 12 * 60 - 14), reason: 'it ended now');

    await VoiceActions.undoAll(logs);
    await until(rig.today, () => added() == null);
    final rows = await (db.select(db.activities)..where((x) => x.id.equals(a.id))).get();
    expect(rows.single.deletedAt, isNotNull);
  });

  test('a name and minutes changed before adding are the ones added', () async {
    rig.clock.previewAt(12 * 60);
    final logs = await actions.applyAll([const DoneIntent('Pottery', planned: false, minutes: 45)]);
    expect(logs, hasLength(1));
    await until(rig.today, () => rig.today.planOn(rig.today.day).any((p) => p.activity.title == 'Pottery' && p.isDone));
    final a = rig.today.planOn(rig.today.day).singleWhere((p) => p.activity.title == 'Pottery').activity;
    expect((a.category, a.iconKey, a.durationMin), (KCategory.routine, null, 45));
  });

  group('plans', () {
    /// The activity called [title] on [day] (today unless given), or null.
    ActivityRow? planned(String title, [DateTime? day]) =>
        rig.today.planOn(day ?? rig.today.day).where((p) => p.activity.title == title).firstOrNull?.activity;

    /// Every activity called [title], deleted ones too.
    Future<List<ActivityRow>> rows(String title) async =>
        [for (final a in await db.select(db.activities).get()) if (a.title == title) a];

    test('a plan said aloud goes in the plan once, with an alert on time; undo takes it away', () async {
      rig.clock.previewAt(12 * 60);
      await rig.alerts.start();
      final now = rig.clock.now;
      final said = actions.understand(['remind me to call mom at 7 pm']).intents;
      final plan = said.single as ScheduleIntent;
      expect((plan.summary, plan.minutes), ('Call mom · today 7:00 PM', 15), reason: 'a call takes 15 minutes');

      final logs = await actions.applyAll(said);
      expect(logs.single.intent, plan);
      await until(rig.today, () => planned('Call mom') != null);
      final a = planned('Call mom')!;
      expect((a.category, a.iconKey, a.startMin, a.durationMin), (KCategory.routine, 'call', 19 * 60, 15));
      expect((a.repeat, a.onceDay, a.alertBefore), (RepeatKind.once, rig.today.todayKey, 0));
      final seven = DateTime(now.year, now.month, now.day, 19);
      await eventually('an alert at 7', () => rig.alerts.upcoming.any((x) => x.activityId == a.id && x.at == seven));

      await VoiceActions.undoAll(logs);
      await until(rig.today, () => planned('Call mom') == null);
      expect((await rows('Call mom')).single.deletedAt, isNotNull);
      await eventually('no alert', () => !rig.alerts.upcoming.any((x) => x.activityId == a.id));
    });

    test('a plan of no kind the app knows is a five-minute reminder on its day', () async {
      rig.clock.previewAt(12 * 60);
      final now = rig.clock.now;
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      final logs = await say('remind me to pay the electricity bill tomorrow at 9 am');
      expect(logs.single.intent.summary, 'Pay the electricity bill · tomorrow 9:00 AM');
      final a = (await rows('Pay the electricity bill')).single;
      expect((a.category, a.iconKey, a.startMin, a.durationMin), (KCategory.routine, 'alarm', 9 * 60, 5));
      expect((a.repeat, a.onceDay, a.alertBefore), (RepeatKind.once, dateKey(tomorrow), 0));
      await until(rig.today, () => planned('Pay the electricity bill', tomorrow) != null);
      expect(planned('Pay the electricity bill'), isNull, reason: 'not today');

      await logs.single.undo();
      expect((await rows('Pay the electricity bill')).single.deletedAt, isNotNull);
    });

    test('a repeat goes on its days; with its time gone today, it starts the next time', () async {
      rig.clock.previewAt(20 * 60);
      final now = rig.clock.now;
      final today = DateTime(now.year, now.month, now.day);
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      final gym = ScheduleIntent(
        title: 'Gym',
        start: DateTime(now.year, now.month, now.day + 1, 18),
        saidAt: now,
        minutes: 45,
        repeat: const PlanRepeat.everyDay(),
        alertBefore: 10,
      );
      final logs = await actions.applyAll([gym]);
      final a = (await rows('Gym')).single;
      expect((a.category, a.iconKey, a.startMin, a.durationMin), (KCategory.workout, 'gym', 18 * 60, 45));
      expect((a.repeat, a.daysMask, a.onceDay, a.alertBefore), (RepeatKind.days, DayMask.everyDay, null, 10));
      // Today it shows as moved, not missed.
      final occurrences = await db.select(db.occurrences).get();
      final skipped = [for (final o in occurrences) if (o.activityId == a.id) (o.day, o.status)];
      expect(skipped, [(rig.today.todayKey, OccurrenceStatus.moved)]);
      await until(rig.today, () => planned('Gym', tomorrow) != null && planned('Gym', today) == null);

      await logs.single.undo();
      expect((await rows('Gym')).single.deletedAt, isNotNull);
    });

    test('a repeat whose time today is still to come is left as it is; Off means no alert', () async {
      rig.clock.previewAt(9 * 60);
      final now = rig.clock.now;
      // Every day, so the repeat falls on today whatever day the test runs.
      final daily = ScheduleIntent(
        title: 'Team meeting',
        start: DateTime(now.year, now.month, now.day, 23, 30),
        saidAt: now,
        repeat: const PlanRepeat.everyDay(),
        alertBefore: -1,
      );
      final logs = await actions.applyAll([daily]);
      final a = (await rows('Team meeting')).single;
      expect((a.startMin, a.durationMin, a.repeat, a.daysMask, a.alertBefore),
          (23 * 60 + 30, 30, RepeatKind.days, DayMask.everyDay, -1));
      expect([for (final o in await db.select(db.occurrences).get()) if (o.activityId == a.id) o], isEmpty,
          reason: 'its time today is still to come');
      await logs.single.undo();
    });

    test('water and a plan said together are both added, and both come back out', () async {
      rig.clock.previewAt(12 * 60);
      final logs = await say('drank 2 glasses of water and remind me to call Asha at 6');
      expect([for (final l in logs) l.intent.summary], ['+500 ml water', 'Call Asha · today 6:00 PM']);
      expect(voiceAddedMessage(logs), '2 things logged');
      await until(rig.water, () => rig.water.todayMl == 500);
      await until(rig.today, () => planned('Call Asha')?.startMin == 18 * 60);

      await VoiceActions.undoAll(logs);
      await until(rig.water, () => rig.water.todayMl == 0);
      await until(rig.today, () => planned('Call Asha') == null);
    });

    test('a plan said without how long gets the usual length for its kind', () {
      expect(actions.planMinutes('Call Asha'), 15);
      expect(actions.planMinutes('Team meeting'), 30);
      expect(actions.planMinutes('Dentist appointment'), 30);
      expect(actions.planMinutes('Gym'), 60);
      expect(actions.planMinutes('Take medicine'), 5);
      expect(actions.planMinutes('Pay the electricity bill'), 5);
      rig.clock.previewAt(12 * 60);
      expect(actions.context().now?.hour, 12, reason: 'plans are read at the clock’s time');
      final meeting = actions.understand(['meeting tomorrow at 10 for 45 minutes']).intents.single as ScheduleIntent;
      expect(meeting.minutes, 45, reason: 'what was said wins');
    });

    test('a plan is never longer than a plan item can be', () {
      rig.clock.previewAt(12 * 60);
      final long = actions.understand(['study session tomorrow at 8 am for 12 hours']).intents.single as ScheduleIntent;
      expect(long.minutes, 600);
    });

    test('a plan’s kind goes by whole words, and water, a meal or a workout must come first', () {
      String? kind(String title) {
        final g = guessSpokenPlan(title, ActivityTypeBook.builtIn);
        return g == null ? null : '${g.category.name} ${g.iconKey}';
      }

      expect(kind('Drink water'), 'water water');
      expect(kind('Lunch with Asha'), 'meal meal');
      expect(kind('Gym'), 'workout gym');
      expect(kind('Go for a walk'), 'workout walk');
      expect(kind('Call mom back'), 'routine call');
      expect(kind('Team meeting'), 'focus work');
      for (final title in [
        'Water the plants',
        'Pay the water bill',
        'Create the presentation',
        'Buy bread',
        'Fix the chair',
      ]) {
        expect(kind(title), isNull, reason: title);
      }
    });

    test('watering the plants is a reminder, which drinking water doesn’t tick off', () async {
      rig.clock.previewAt(12 * 60);
      final logs = await say('remind me to water the plants at 6 pm');
      final a = (await rows('Water the plants')).single;
      expect((a.category, a.iconKey, a.durationMin), (KCategory.routine, 'alarm', 5));
      await VoiceActions.undoAll(logs);
    });
  });
}

