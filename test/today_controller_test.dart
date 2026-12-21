import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule_types.dart';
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
  late TodayController ctrl;
  late DateTime today;

  DateTime at(int minute) => today.add(Duration(minutes: minute));
  ItemView view(String title, int minute) =>
      ctrl.snapshot(at(minute)).items.firstWhere((v) => v.item.title == title);

  setUp(() async {
    db = OjasDatabase(NativeDatabase.memory());
    clock = OjasClock();
    water = WaterController(db, clock);
    ctrl = TodayController(db, clock, water);
    today = dayOf(clock.now);
    await until(ctrl, () => ctrl.loaded && water.loaded);
  });

  tearDown(() async {
    ctrl.dispose();
    water.dispose();
    clock.dispose();
    await db.close();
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

  test('a version 1 database upgrades with the new tables', () async {
    await db.close(); // one database at a time
    final old = OjasDatabase(NativeDatabase.memory(setup: (raw) {
      raw.execute('PRAGMA user_version = 1');
    }));
    // Opening runs the migration from 1 to 2.
    await old.into(old.activities).insert(daily('Walk', 420));
    expect(await old.select(old.activities).get(), hasLength(1));
    expect(await old.select(old.waterLogs).get(), isEmpty);
    db = old; // closed in tearDown
  });
}
