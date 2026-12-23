import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/widget/home_widget_service.dart';
import 'package:ojastrack/features/widget/widget_snapshot.dart';

import 'alert_service_test.dart' show Rig;

void main() {
  test('widget links are read strictly', () {
    expect(WidgetOpen.parse(Uri.parse('ojastrack://widget/open'))?.tab, isNull);
    expect(WidgetOpen.parse(Uri.parse('ojastrack://widget/open?tab=2'))?.tab, 2);
    expect(WidgetOpen.parse(Uri.parse('ojastrack://widget/water?ml=250')), isNull);
    expect(WidgetOpen.parse(Uri.parse('https://widget/open')), isNull);

    final water = WidgetAction.parse(Uri.parse('ojastrack://widget/water?ml=250'));
    expect(water, isA<WaterAction>().having((a) => a.ml, 'ml', 250));
    final done = WidgetAction.parse(Uri.parse('ojastrack://widget/done?id=a%20b&day=2026-12-23'));
    expect(done, isA<DoneAction>().having((a) => a.activityId, 'id', 'a b').having((a) => a.day, 'day', '2026-12-23'));
    for (final bad in [
      null,
      'ojastrack://widget/water',
      'ojastrack://widget/water?ml=-5',
      'ojastrack://widget/water?ml=99999',
      'ojastrack://widget/done?id=x',
      'ojastrack://other/water?ml=250',
      'ojastrack://widget/open',
    ]) {
      expect(WidgetAction.parse(bad == null ? null : Uri.parse(bad)), isNull, reason: '$bad');
    }
  });

  test('redraw times cover item starts and ends, midnight and the next day', () {
    final now = DateTime(2026, 12, 23, 9, 30);
    const s = WidgetSnapshot(
      day: '2026-12-23',
      score: 40,
      streakDays: 3,
      waterMl: 1000,
      waterGoalMl: 3000,
      proteinG: 0,
      proteinGoalG: 120,
      proteinOn: false,
      items: [
        WidgetItem(id: 'a', title: 'Run', startMin: 6 * 60, endMin: 7 * 60, done: true),
        WidgetItem(id: 'b', title: 'Study', startMin: 9 * 60, endMin: 10 * 60),
        WidgetItem(id: 'c', title: 'Gym', startMin: 18 * 60, endMin: 19 * 60),
      ],
      nextDay: '2026-12-24',
      nextItems: [WidgetItem(id: 'a', title: 'Run', startMin: 6 * 60, endMin: 7 * 60)],
    );
    expect(s.redrawTimes(now), [
      DateTime(2026, 12, 23, 10),
      DateTime(2026, 12, 23, 18),
      DateTime(2026, 12, 23, 19),
      DateTime(2026, 12, 24, 0, 0, 30),
      DateTime(2026, 12, 24, 6),
      DateTime(2026, 12, 24, 7),
    ]);
    final json = jsonDecode(s.toJson()) as Map<String, Object?>;
    expect(json['day'], '2026-12-23');
    expect((json['items'] as List).length, 3);
    expect(((json['items'] as List).first as Map)['d'], isTrue);
  });

  test('the widget shows what the Today screen shows', () async {
    final r = await Rig.open();
    addTearDown(r.close);
    final walk = await r.addSoon('Evening walk', minutesAhead: 60);
    await r.today.addWater(500);
    await r.today.addActivity(ActivitiesCompanion.insert(
      title: 'Morning run',
      category: KCategory.workout,
      startMin: 6 * 60,
      durationMin: 30,
      repeat: RepeatKind.days,
    ));
    for (var i = 0; i < 50 && (r.today.waterTodayMl < 500 || r.today.activities.length < 2); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final now = r.clock.now;
    final s = widgetStateOf(r.app, r.today, now)!;
    expect(s.day, dateKey(now));
    expect(s.waterMl, 500);
    expect(s.waterGoalMl, greaterThan(1000));
    expect(s.items.map((i) => i.id), contains(walk));
    expect(s.nextDay, dateKey(DateTime(now.year, now.month, now.day + 1)));
    expect(s.nextItems.map((i) => i.title), containsAll(['Evening walk', 'Morning run']));
  });

  test('widget buttons log water and tick off the activity, once there is a profile', () async {
    final db = OjasDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final id = await ScheduleRepository(db).add(ActivitiesCompanion.insert(
      title: 'Stretch',
      category: KCategory.routine,
      startMin: 9 * 60,
      durationMin: 20,
      repeat: RepeatKind.days,
    ));
    final now = DateTime(2026, 12, 23, 9, 5);

    // Not set up yet, or everything erased: the buttons do nothing.
    await runWidgetAction(db, const WaterAction(250), now);
    await runWidgetAction(db, DoneAction(id, '2026-12-23'), now);
    expect(await db.select(db.waterLogs).get(), isEmpty);
    expect(await db.select(db.occurrences).get(), isEmpty);

    await ProfileRepository(db).create(ProfilesCompanion.insert(
      name: 'Test',
      weightKg: 70,
      heightCm: const Value(170),
      goal: Goal.maintain,
      activityLevel: ActivityLevel.light,
    ));
    await runWidgetAction(db, const WaterAction(250), now);
    final logs = await db.select(db.waterLogs).get();
    expect(logs.single.ml, 250);
    expect(logs.single.day, '2026-12-23');

    await runWidgetAction(db, DoneAction(id, '2026-12-23'), now);
    final o = await db.select(db.occurrences).getSingle();
    expect(o.activityId, id);
    expect(o.status, OccurrenceStatus.done);
  });

  test('with no profile, as after Erase all data, the widget is cleared', () async {
    WidgetSnapshot? saved;
    var cleared = 0;
    await refreshWidgetFrom(
      OjasDatabase(NativeDatabase.memory()),
      DateTime.now(),
      save: (s, _) async => saved = s,
      clear: () async => cleared++,
    );
    expect((saved, cleared), (null, 1));
  });

  test('in the background the widget is rebuilt from the database', () async {
    final dir = await Directory.systemTemp.createTemp('ojas_widget');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/ojas.sqlite');
    final now = DateTime.now();
    final setup = OjasDatabase(NativeDatabase(file));
    await ProfileRepository(setup).create(ProfilesCompanion.insert(
      name: 'Test',
      weightKg: 70,
      heightCm: const Value(170),
      goal: Goal.maintain,
      activityLevel: ActivityLevel.light,
    ));
    await ScheduleRepository(setup).add(ActivitiesCompanion.insert(
      title: 'Read',
      category: KCategory.focus,
      startMin: 21 * 60,
      durationMin: 30,
      repeat: RepeatKind.days,
    ));
    await WaterRepository(setup).add(dateKey(now), 750, now);
    await setup.close();

    WidgetSnapshot? saved;
    await refreshWidgetFrom(OjasDatabase(NativeDatabase(file)), now, save: (s, _) async => saved = s);
    expect(saved, isNotNull);
    expect(saved!.day, dateKey(now));
    expect(saved!.waterMl, 750);
    expect(saved!.items.single.title, 'Read');
    expect(saved!.nextItems.single.title, 'Read');
  });
}
