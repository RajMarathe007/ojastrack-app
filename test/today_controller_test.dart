import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/nutrition.dart';
import 'package:ojastrack/domain/prep_library.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/today/data/today_models.dart';
import 'package:ojastrack/features/water/water_controller.dart';

/// Waits until the controller's streams have delivered what [test] expects.
Future<void> until(TodayController c, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  c.addListener(check);
  await done.future.timeout(const Duration(seconds: 5));
  c.removeListener(check);
}

ActivitiesCompanion daily(String title, int start, {int duration = 30, KCategory c = KCategory.routine}) =>
    ActivitiesCompanion.insert(
      title: title,
      category: c,
      startMin: start,
      durationMin: duration,
      repeat: RepeatKind.days,
    );

void main() {
  late OjasDatabase db;
  late OjasClock clock;
  late WaterController water;
  late MealController meals;
  late TrainingController training;
  late PrepController prep;
  late TodayController ctrl;
  late DateTime today;

  DateTime at(int minute) => today.add(Duration(minutes: minute));
  ItemView view(String title, int minute) =>
      ctrl.snapshot(at(minute)).items.firstWhere((v) => v.item.title == title);

  setUp(() async {
    db = OjasDatabase(NativeDatabase.memory());
    clock = OjasClock();
    water = WaterController(db, clock);
    meals = MealController(db, clock);
    training = TrainingController(db, clock);
    prep = PrepController(db, clock);
    ctrl = TodayController(db, clock, water, meals, training, prep);
    today = dayOf(clock.now);
    await until(ctrl, () => ctrl.loaded && water.loaded && meals.loaded && training.loaded && prep.loaded);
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

  test('study blocks show what is next, fill with study time and count in the score', () async {
    final track = await prep.addTemplate(goBackendTrack, startAt: 13);
    await ctrl.addActivity(daily('Go study', 1200, duration: 60, c: KCategory.focus));
    await ctrl.addActivity(daily('Evening block', 1290, c: KCategory.focus).copyWith(iconKey: const Value('study')));
    await ctrl.addActivity(daily('Deep work', 600, c: KCategory.focus)); // not study
    await until(ctrl, () => ctrl.studyPlan.length == 2 && prep.currentLesson(track) != null);

    var s = ctrl.snapshot(at(1100), studyTargetMin: 90);
    expect(s.studyItems.map((v) => v.item.title), ['Go study', 'Evening block']);
    expect(view('Go study', 1100).item.subtitle, 'Next: Arrays');
    expect(view('Deep work', 1100).item.subtitle, isNull);
    expect(s.studyShown, isTrue);
    expect(s.studyFrac, 0);
    expect(s.nudges.any((n) => n.title == 'Go study at 8:00 PM' && n.body.contains('Next: Arrays')), isTrue);

    // Focus running shows the block as live, and its nudge comes first.
    await prep.startFocus(lesson: prep.currentLesson(track));
    await until(ctrl, () => prep.live != null);
    expect(view('Go study', 1100).status, ItemStatus.now);
    expect(ctrl.snapshot(at(1100)).nudges.first.icon, Icons.timer_rounded);
    await prep.discardFocus();
    await until(ctrl, () => prep.live == null);

    // Time fills the blocks in order; most of a block is enough.
    await ctrl.logStudy(day: today, minutes: 55);
    await until(ctrl, () => view('Go study', 1100).status == ItemStatus.done);
    expect(view('Evening block', 1100).status, ItemStatus.upcoming);
    await ctrl.logStudy(day: today, minutes: 25);
    await until(ctrl, () => view('Evening block', 1100).status == ItemStatus.done);

    s = ctrl.snapshot(at(1100), studyTargetMin: 90);
    expect(s.studyMin, 80);
    expect(s.studyFrac, 1); // every block done
    expect(ctrl.snapshot(at(1100), studyTargetMin: 60).nudges.any((n) => n.title == 'Study target reached'), isTrue);
  });

  test('study counts on a day without a study block once the target is reached', () async {
    await ctrl.addActivity(daily('Walk', 420));
    await until(ctrl, () => ctrl.hasActivities);
    final before = ctrl.snapshot(at(600), studyTargetMin: 60);
    expect(before.studyShown, isFalse);
    await ctrl.logStudy(day: today, minutes: 30);
    await until(ctrl, () => prep.minutesToday() == 30);
    final half = ctrl.snapshot(at(600), studyTargetMin: 60);
    expect(half.studyShown, isTrue);
    expect(half.score, before.score); // not yet part of the score
    await ctrl.logStudy(day: today, minutes: 30);
    await until(ctrl, () => prep.minutesToday() == 60);
    expect(ctrl.snapshot(at(600), studyTargetMin: 60).score, greaterThan(before.score));
  });

  test('statuses follow the clock; done and missed are remembered', () async {
    await ctrl.addActivity(daily('Breakfast', 450, c: KCategory.meal));
    await ctrl.addActivity(daily('Lunch', 780, c: KCategory.meal));
    await until(ctrl, () => ctrl.activities.length == 2);

    expect(view('Breakfast', 400).status, ItemStatus.upcoming);
    expect(view('Breakfast', 460).status, ItemStatus.now);
    expect(view('Breakfast', 600).status, ItemStatus.missed); // time passed, not done

    await ctrl.toggleDone(view('Breakfast', 600).item);
    await until(ctrl, () => view('Breakfast', 600).status == ItemStatus.done);
    expect(ctrl.snapshot(at(600)).doneCount, 1);

    await ctrl.toggleDone(view('Breakfast', 600).item);
    await until(ctrl, () => view('Breakfast', 600).status == ItemStatus.missed);

    await ctrl.markMissed(view('Lunch', 600).item);
    await until(ctrl, () => view('Lunch', 600).status == ItemStatus.missed);
  });

  test('reschedule keeps the move when marking done, and undo restores it', () async {
    await ctrl.addActivity(daily('Read', 600));
    await until(ctrl, () => ctrl.hasActivities);
    final item = view('Read', 700).item;

    final before = ctrl.outcomeToday(item.id);
    await ctrl.reschedule(item, 900);
    await until(ctrl, () => view('Read', 700).item.startMin == 900);
    expect(view('Read', 700).item.movedFrom, 600);
    expect(view('Read', 700).status, ItemStatus.upcoming);

    await ctrl.markDone(view('Read', 700).item);
    await until(ctrl, () => view('Read', 700).status == ItemStatus.done);
    expect(view('Read', 700).item.startMin, 900);

    await ctrl.restoreOutcome(item.id, before);
    await until(ctrl, () => view('Read', 700).item.startMin == 600);
  });

  test('moving to tomorrow leaves today and creates a one-time copy', () async {
    await ctrl.addActivity(daily('Gym', 1080, duration: 60, c: KCategory.workout));
    await until(ctrl, () => ctrl.hasActivities);
    expect(ctrl.plannedWorkoutMinutes, 60);

    final tomorrow = today.add(const Duration(days: 1));
    await ctrl.moveToDay(view('Gym', 600).item, tomorrow, 420);
    await until(ctrl, () => ctrl.activities.length == 2);
    await until(ctrl, () => ctrl.snapshot(at(600)).items.isEmpty);

    final next = ctrl.planOn(tomorrow);
    expect(next.map((p) => (p.activity.title, p.startMin)), [('Gym', 420), ('Gym', 1080)]);
    expect(next.first.activity.repeat, RepeatKind.once);
    expect(ctrl.plannedWorkoutMinutes, 0);
  });

  test('free slots avoid today\'s plan and stop at bedtime', () async {
    await ctrl.addActivity(daily('A', 600, duration: 60));
    await ctrl.addActivity(daily('B', 675, duration: 45));
    await until(ctrl, () => ctrl.activities.length == 2);
    expect(ctrl.findFreeSlot(590, 30), 720);
    ctrl.dayEndMin = 740;
    expect(ctrl.findFreeSlot(590, 30), isNull);
  });

  test('water logs add up, undo removes one, and the target nudge reacts', () async {
    final first = await ctrl.addWater(500);
    await ctrl.addWater(250);
    await until(ctrl, () => ctrl.waterTodayMl == 750);
    await ctrl.removeWater(first);
    await until(ctrl, () => ctrl.waterTodayMl == 250);

    final s = ctrl.snapshot(at(20 * 60), waterTargetMl: 3000);
    expect(s.waterMl, 250);
    expect(s.nudges.any((n) => n.title.contains('behind on water')), isTrue);
  });

  test('starter routine fills an empty plan; delete hides an activity', () async {
    await ctrl.addStarterRoutine(wakeMin: 390, sleepMin: 1350, activity: ActivityLevel.moderate);
    await until(ctrl, () => ctrl.activities.length == 11);
    final wake = ctrl.activities.firstWhere((a) => a.title.startsWith('Wake'));
    await ctrl.deleteActivity(wake.id);
    await until(ctrl, () => ctrl.activities.length == 10);
    await ctrl.updateActivity(wake.id, const ActivitiesCompanion(deletedAt: Value(null)));
    await until(ctrl, () => ctrl.activities.length == 11);
  });

  test('logging water ticks off a hydration item due around now', () async {
    final nowMin = clock.now.hour * 60 + clock.now.minute;
    final start = (nowMin - 5).clamp(0, 1430);
    await ctrl.addActivity(daily('Hydration check', start, duration: 5, c: KCategory.water));
    await ctrl.addActivity(daily('Stretch', start));
    await until(ctrl, () => ctrl.activities.length == 2);
    await ctrl.addWater(300);
    await until(ctrl, () => view('Hydration check', nowMin).status == ItemStatus.done);
    expect(view('Stretch', nowMin).status, isNot(ItemStatus.done));
  });

  test('water can be back-filled, edited, removed and restored', () async {
    final yesterday = today.subtract(const Duration(days: 1));
    final id = await water.add(400, day: yesterday, minute: 8 * 60);
    await water.add(250);
    await until(ctrl, () => water.totalOn(yesterday) == 400 && water.todayMl == 250);
    final entry = water.logsOn(yesterday).single;
    expect(entry.loggedAt, yesterday.add(const Duration(hours: 8)));

    await water.update(entry, ml: 600, minute: 9 * 60 + 30);
    await until(ctrl, () => water.totalOn(yesterday) == 600);
    expect(water.logsOn(yesterday).single.loggedAt.hour, 9);

    await water.remove(id);
    await until(ctrl, () => water.totalOn(yesterday) == 0);
    await water.restore(id);
    await until(ctrl, () => water.totalOn(yesterday) == 600);
  });

  test('quick amounts learn what you log most', () async {
    for (final ml in [330, 330, 330, 600, 600, 250]) {
      await water.add(ml);
    }
    await until(ctrl, () => water.logs.length == 6);
    expect(water.usual, 330);
    expect(water.topAmounts(2), [330, 600]);
    expect(water.quickAmounts, [150, 250, 330, 600]);
  });

  test('meals add up, tick off the planned meal and join the Day Score', () async {
    final nowMin = clock.now.hour * 60 + clock.now.minute;
    final start = (nowMin - 10).clamp(0, 1400);
    await ctrl.addActivity(daily('Lunch', start, c: KCategory.meal));
    await until(ctrl, () => ctrl.activities.length == 1);
    expect(ctrl.snapshot(at(nowMin)).proteinTracked, isFalse);

    final id = await ctrl.addMeal(const MealValues(slot: 'Lunch', description: 'Dal and rice', proteinG: 20));
    await ctrl.addMeal(const MealValues(slot: 'Snack', description: 'Greek yogurt', proteinG: 14, kcal: 110));
    await until(ctrl, () => meals.todayProteinG == 34 && view('Lunch', nowMin).status == ItemStatus.done);
    final s = ctrl.snapshot(at(nowMin), proteinTargetG: 100);
    expect(s.proteinG, 34);
    expect(s.proteinTracked, isTrue);
    expect(view('Lunch', nowMin).item.proteinG, 20); // only what was logged under "Lunch"
    expect(meals.todayTotals.kcal, 110);

    await ctrl.removeMeal(id);
    await until(ctrl, () => meals.todayProteinG == 14);
  });

  test('meals can be back-filled, edited, saved and suggested', () async {
    final yesterday = today.subtract(const Duration(days: 1));
    const oats = MealValues(slot: 'Breakfast', description: 'Oats with whey', proteinG: 35);
    await meals.add(oats, day: yesterday, minute: 8 * 60);
    await until(ctrl, () => meals.on(yesterday).proteinG == 35);
    final entry = meals.logsOn(yesterday).single;
    expect(entry.loggedAt, yesterday.add(const Duration(hours: 8)));

    await meals.update(entry, const MealValues(slot: 'Breakfast', description: 'Oats with whey', proteinG: 38),
        minute: 8 * 60 + 30);
    await until(ctrl, () => meals.on(yesterday).proteinG == 38);
    expect(meals.known('oats with WHEY')!.proteinG, 38);

    final savedId = await meals.save(const MealValues(slot: 'Post-workout', description: 'Whey shake', proteinG: 24));
    await until(ctrl, () => meals.saved.length == 1);
    expect(await meals.save(const MealValues(slot: 'Snack', description: 'whey shake', proteinG: 24)), savedId);
    expect(meals.suggestions(slot: 'Breakfast').first.values.description, 'Oats with whey');
    expect(meals.suggestions(query: 'shake').single.isSaved, isTrue);
    await meals.unsave(savedId);
    await until(ctrl, () => meals.saved.isEmpty);
  });

  test('a saved meal made of foods goes with its parts, and comes back without one taken out before', () async {
    final id = await meals.save(const MealValues(slot: 'Lunch', description: 'Paneer roti plate', proteinG: 30));
    await until(ctrl, () => meals.saved.length == 1);
    final longAgo = DateTime(2026, 1, 1);
    for (final (i, food) in ['paneer', 'roti', 'dal'].indexed) {
      await db.into(db.savedMealParts).insert(SavedMealPartsCompanion.insert(
            savedMealId: id,
            position: i,
            foodId: Value('builtin:$food'),
            foodName: food,
            amount: 1,
            unit: 'serving',
            grams: 100,
            protein: 10,
            // The dal was taken out of the meal long ago.
            deletedAt: Value(food == 'dal' ? longAgo : null),
          ));
    }
    Future<Map<String, int?>> parts() async => {
          for (final p in await (db.select(db.savedMealParts)..where((p) => p.savedMealId.equals(id))).get())
            p.foodName: p.deletedAt?.millisecondsSinceEpoch,
        };

    await meals.unsave(id);
    await until(ctrl, () => meals.saved.isEmpty);
    final gone = await parts();
    expect(gone['paneer'], isNotNull);
    expect(gone['roti'], gone['paneer'], reason: 'deleted with the meal, at the same time');
    expect(gone['dal'], longAgo.millisecondsSinceEpoch);

    await meals.resave(id);
    await until(ctrl, () => meals.saved.length == 1);
    final back = await parts();
    expect(back['paneer'], isNull);
    expect(back['roti'], isNull);
    expect(back['dal'], longAgo.millisecondsSinceEpoch, reason: 'taken out before, it stays out');
  });

  test('in the evening a protein gap offers your go-to meal in one tap', () async {
    await meals.save(const MealValues(slot: 'Snack', description: 'Whey shake', proteinG: 24));
    await ctrl.addMeal(const MealValues(slot: 'Lunch', description: 'Rice and dal', proteinG: 30));
    await until(ctrl, () => meals.saved.length == 1 && meals.todayProteinG == 30);
    final s = ctrl.snapshot(at(20 * 60), proteinTargetG: 100);
    final gap = s.nudges.firstWhere((n) => n.title == '70 g protein to go today');
    expect(gap.actionLabel, 'Log it');
    gap.onAction!();
    await until(ctrl, () => meals.todayProteinG == 60 || meals.todayProteinG == 54);
    expect(ctrl.snapshot(at(20 * 60), proteinTargetG: 50).nudges.any((n) => n.title == 'Protein target hit'), isTrue);
  });

  /// The tables a version 1 database had (Phase 1): profiles and settings.
  void createV1Tables(dynamic raw) {
    raw.execute('CREATE TABLE profiles (id TEXT NOT NULL PRIMARY KEY, created_at INTEGER NOT NULL, '
        'updated_at INTEGER NOT NULL, deleted_at INTEGER NULL, name TEXT NOT NULL, sex TEXT NULL, '
        'birth_year INTEGER NULL, height_cm REAL NULL, weight_kg REAL NOT NULL, goal TEXT NOT NULL, '
        'activity_level TEXT NOT NULL, wake_min INTEGER NOT NULL DEFAULT 390, '
        'sleep_min INTEGER NOT NULL DEFAULT 1350, protein_override_g INTEGER NULL, '
        'water_override_ml INTEGER NULL, calories_override INTEGER NULL)');
    raw.execute('CREATE TABLE app_settings (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL, '
        'updated_at INTEGER NOT NULL)');
    raw.execute("INSERT INTO profiles (id, created_at, updated_at, name, weight_kg, goal, activity_level) "
        "VALUES ('p1', 0, 0, 'Old', 70, 'maintain', 'light')");
  }

  Future<void> expectPhase4Tables(OjasDatabase d) async {
    final p = await d.select(d.profiles).getSingle();
    expect(p.name, 'Old'); // kept through the upgrade
    expect(p.carbsOverrideG, isNull);
    await (d.update(d.profiles)..where((x) => x.id.equals('p1')))
        .write(const ProfilesCompanion(carbsOverrideG: Value(250), fatOverrideG: Value(60)));
    expect((await d.select(d.profiles).getSingle()).fatOverrideG, 60);
    expect(await d.select(d.mealLogs).get(), isEmpty);
    expect(await d.select(d.savedMeals).get(), isEmpty);
  }

  test('a version 1 database upgrades with all the new tables', () async {
    await db.close(); // one database at a time
    final old = OjasDatabase(NativeDatabase.memory(setup: (raw) {
      createV1Tables(raw);
      raw.execute('PRAGMA user_version = 1');
    }));
    // Opening runs the migrations from 1 to 2 to 3.
    await old.into(old.activities).insert(daily('Walk', 420));
    expect(await old.select(old.activities).get(), hasLength(1));
    expect(await old.select(old.waterLogs).get(), isEmpty);
    await expectPhase4Tables(old);
    db = old; // closed in tearDown
  });

  test('a version 2 database (Phase 3) gains meals and carb/fat targets', () async {
    await db.close();
    final old = OjasDatabase(NativeDatabase.memory(setup: (raw) {
      createV1Tables(raw);
      raw.execute('PRAGMA user_version = 2');
    }));
    await expectPhase4Tables(old);
    db = old;
  });
}
