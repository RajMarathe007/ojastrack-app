/// Routines: applying one adds activities on the chosen days (repeating) or
/// on one date (one-time), leaves out what the plan already has, shows what
/// would clash and never changes an activity; a day of the plan saved as a
/// routine; the Routines entry in the Plan tab.
library;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/widgets/bits.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/routines.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/interviews/interview_widgets.dart' show TallPill;
import 'package:ojastrack/features/masters/routine_editor.dart';
import 'package:ojastrack/features/masters/routine_sheets.dart';
import 'package:ojastrack/features/masters/routine_writes.dart';
import 'package:ojastrack/features/masters/routines_screen.dart';
import 'package:ojastrack/features/plan/plan_screen.dart';

import 'support/interviews_rig.dart' show settle, until, waitFor;
import 'support/masters_rig.dart';

final _made = DateTime(2026, 12, 1);
var _n = 0;

/// Tuesday 1 December 2026.
const today = '2026-12-01';

/// Saturday 5 December 2026.
const saturday = '2026-12-05';

/// An activity in the plan.
ActivityRow act(
  String title,
  int start,
  int minutes, {
  RepeatKind repeat = RepeatKind.days,
  int mask = DayMask.everyDay,
  String? onceDay,
  bool active = true,
  DateTime? deleted,
}) =>
    ActivityRow(
      id: 'a${_n++}',
      createdAt: _made,
      updatedAt: _made,
      deletedAt: deleted,
      title: title,
      category: KCategory.routine,
      startMin: start,
      durationMin: minutes,
      repeat: repeat,
      daysMask: mask,
      onceDay: onceDay,
      active: active,
    );

RoutineItemDraft item(
  String title,
  int start,
  int minutes, {
  KCategory category = KCategory.routine,
  String? icon,
  String? note,
  int? alert,
  int days = DayMask.everyDay,
}) =>
    RoutineItemDraft(
      title: title,
      category: category,
      icon: icon,
      startMin: start,
      minutes: minutes,
      note: note,
      alertBefore: alert,
      days: days,
    );

/// A profile, which the Plan tab and the Starter routine need.
Future<void> addProfile(MastersRig rig) async {
  await rig.app.createProfile(ProfilesCompanion.insert(
    name: 'Test',
    weightKg: 70,
    heightCm: const Value(170),
    goal: Goal.maintain,
    activityLevel: ActivityLevel.light,
  ));
  await until(rig.app, () => rig.app.profile != null);
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  group('applying a routine', () {
    test('on days: each item becomes a repeating activity on them, a copy of its values', () {
      final items = [
        item('Wake up & hydrate', 390, 15, icon: 'wake', note: '500 ml water', alert: 0),
        item('Gym', 18 * 60, 60, category: KCategory.workout, icon: 'gym'),
      ];
      final plan = planRoutineApply(items, const [], const RoutineTarget.days(DayMask.weekdays), today: today);
      expect(plan.adds, hasLength(2));
      expect(plan.existing, isEmpty);
      expect(plan.offDays, isEmpty);
      expect(plan.clashing, isEmpty);
      final wake = plan.adds.first.activity;
      expect((wake.title.value, wake.category.value, wake.iconKey.value), ('Wake up & hydrate', KCategory.routine, 'wake'));
      expect((wake.note.value, wake.alertBefore.value), ('500 ml water', 0));
      expect((wake.startMin.value, wake.durationMin.value), (390, 15));
      expect((wake.repeat.value, wake.daysMask.value, wake.onceDay.value), (RepeatKind.days, DayMask.weekdays, null));
      expect(plan.activities(), hasLength(2));
    });

    test('an item on some days only goes on the chosen days it is on', () {
      final items = [
        item('Deep work', 570, 120, category: KCategory.focus, days: DayMask.weekdays),
        item('Read 20 pages', 21 * 60, 30, category: KCategory.focus, days: DayMask.weekends),
      ];
      final weekends = planRoutineApply(items, const [], const RoutineTarget.days(DayMask.weekends), today: today);
      expect(weekends.adds.single.item.title, 'Read 20 pages');
      expect(weekends.offDays.single.title, 'Deep work');
      final every = planRoutineApply(items, const [], const RoutineTarget.days(DayMask.everyDay), today: today);
      expect([for (final a in every.adds) a.activity.daysMask.value], [DayMask.weekdays, DayMask.weekends]);
    });

    test('what the plan already has is left out, so a second apply adds nothing', () {
      const every = RoutineTarget.days(DayMask.everyDay);
      final items = [item('Wake up', 390, 15)];
      // Already there on weekdays (in any case): only the weekend is added.
      final some = planRoutineApply(items, [act('wake up', 390, 15, mask: DayMask.weekdays)], every, today: today);
      expect(some.adds.single.activity.daysMask.value, DayMask.weekends);
      expect(some.clashing, isEmpty);
      final all = planRoutineApply(
        items,
        [act('Wake up', 390, 15, mask: DayMask.weekdays), act('WAKE UP', 390, 15, mask: DayMask.weekends)],
        every,
        today: today,
      );
      expect(all.adds, isEmpty);
      expect(all.existing.single.title, 'Wake up');
      // A paused one is still in your plan; a deleted one isn't.
      expect(planRoutineApply(items, [act('Wake up', 390, 15, active: false)], every, today: today).adds, isEmpty);
      final deleted = planRoutineApply(items, [act('Wake up', 390, 15, deleted: _made)], every, today: today);
      expect(deleted.adds.single.activity.daysMask.value, DayMask.everyDay);
      // The same title at another time is another item.
      expect(planRoutineApply(items, [act('Wake up', 420, 15)], every, today: today).adds, hasLength(1));
      // An item listed twice goes in once.
      final twice = planRoutineApply([...items, ...items], const [], every, today: today);
      expect((twice.adds.length, twice.existing.length), (1, 1));
    });

    test('on one date: one-time activities, leaving out what that date has', () {
      expect(parseDateKey(saturday).weekday, DateTime.saturday);
      final items = [
        item('Wake up', 390, 15),
        item('Deep work', 570, 120, days: DayMask.weekdays),
        item('Read 20 pages', 21 * 60, 30, days: DayMask.weekends),
      ];
      final plan = planRoutineApply(items, const [], const RoutineTarget.once(saturday), today: today);
      expect([for (final a in plan.adds) a.item.title], ['Wake up', 'Read 20 pages']);
      expect(plan.offDays.single.title, 'Deep work');
      for (final a in plan.adds) {
        expect((a.activity.repeat.value, a.activity.onceDay.value), (RepeatKind.once, saturday));
      }
      final has = planRoutineApply(
        items,
        [
          act('Wake up', 390, 15, mask: DayMask.weekends),
          act('Read 20 pages', 21 * 60, 30, repeat: RepeatKind.once, onceDay: '2026-12-12'),
        ],
        const RoutineTarget.once(saturday),
        today: today,
      );
      expect([for (final a in has.adds) a.item.title], ['Read 20 pages']);
      expect(has.existing.single.title, 'Wake up');
      final once = planRoutineApply(
        items,
        [act('Read 20 pages', 21 * 60, 30, repeat: RepeatKind.once, onceDay: saturday)],
        const RoutineTarget.once(saturday),
        today: today,
      );
      expect(once.existing.single.title, 'Read 20 pages');
    });

    test('clashes are shown with their days, and can be left out', () {
      final call = act('Team call', 18 * 60 + 30, 60, mask: DayMask.weekdays);
      final items = [
        item('Gym', 18 * 60, 60, category: KCategory.workout),
        item('Dinner', 20 * 60, 30, category: KCategory.meal),
      ];
      final plan = planRoutineApply(items, [call], const RoutineTarget.days(DayMask.everyDay), today: today);
      expect(plan.adds, hasLength(2));
      final clash = plan.clashing.single;
      expect(clash.item.title, 'Gym');
      expect(clash.clashes.single.$1.id, call.id);
      expect(clash.clashes.single.$2, [1, 2, 3, 4, 5]);
      expect(plan.activities(), hasLength(2));
      expect([for (final a in plan.activities(leaveOutClashes: true)) a.title.value], ['Dinner']);
      // The call isn't on Saturdays, and a one-time activity before today is past.
      expect(planRoutineApply(items, [call], const RoutineTarget.once(saturday), today: today).clashing, isEmpty);
      final past = act('Old call', 18 * 60, 30, repeat: RepeatKind.once, onceDay: '2026-11-30');
      expect(planRoutineApply(items, [past], const RoutineTarget.days(DayMask.everyDay), today: today).clashing, isEmpty);
    });
  });

  group('with the app', () {
    late MastersRig rig;

    setUp(() async => rig = await MastersRig.open());
    tearDown(() => rig.close());

    test('applying only adds: what the plan has stays as it was, and a second apply adds nothing', () async {
      await rig.today.addActivity(ActivitiesCompanion.insert(
        title: 'Team call',
        category: KCategory.focus,
        startMin: 18 * 60 + 30,
        durationMin: 60,
        repeat: RepeatKind.days,
        daysMask: const Value(DayMask.weekdays),
      ));
      await rig.today.addActivity(ActivitiesCompanion.insert(
        title: 'Wake up',
        category: KCategory.routine,
        startMin: 390,
        durationMin: 15,
        repeat: RepeatKind.days,
        daysMask: const Value(DayMask.weekdays),
      ));
      await until(rig.today, () => rig.today.activities.length == 2);
      final before = await rig.db.select(rig.db.activities).get();
      final items = [
        item('Wake up', 390, 15, icon: 'wake'),
        item('Gym', 18 * 60, 60, category: KCategory.workout, icon: 'gym'),
      ];
      final day = dateKey(rig.clock.now);
      const every = RoutineTarget.days(DayMask.everyDay);

      final plan = planRoutineApply(items, rig.today.activities, every, today: day);
      expect(plan.clashing.single.item.title, 'Gym');
      expect(await applyRoutinePlan(rig.today, plan), 2);
      await until(rig.today, () => rig.today.activities.length == 4);
      final after = await rig.db.select(rig.db.activities).get();
      for (final b in before) {
        expect(after.firstWhere((a) => a.id == b.id), b, reason: b.title);
      }
      final added = {for (final a in after) if (!before.any((b) => b.id == a.id)) a.title: a};
      expect(added['Wake up']!.daysMask, DayMask.weekends);
      expect((added['Gym']!.daysMask, added['Gym']!.iconKey), (DayMask.everyDay, 'gym'));

      final again = planRoutineApply(items, rig.today.activities, every, today: day);
      expect((again.adds.length, again.existing.length), (0, 2));
      expect(await applyRoutinePlan(rig.today, again), 0);
      expect(await rig.db.select(rig.db.activities).get(), hasLength(4));
    });

    test('a day of your plan saved as a routine keeps its items at their times', () async {
      final monday = nextWeekday(rig.clock.now, DateTime.monday);
      await rig.today.addActivity(ActivitiesCompanion.insert(
        title: 'Morning run',
        category: KCategory.workout,
        iconKey: const Value('run'),
        note: const Value('Easy pace'),
        startMin: 6 * 60,
        durationMin: 40,
        repeat: RepeatKind.days,
        daysMask: const Value(DayMask.weekdays),
        alertBefore: const Value(15),
      ));
      await rig.today.addActivity(ActivitiesCompanion.insert(
        title: 'Dentist',
        category: KCategory.routine,
        startMin: 11 * 60,
        durationMin: 30,
        repeat: RepeatKind.once,
        onceDay: Value(dateKey(monday)),
      ));
      await rig.today.addActivity(ActivitiesCompanion.insert(
        title: 'Long ride',
        category: KCategory.workout,
        startMin: 7 * 60,
        durationMin: 120,
        repeat: RepeatKind.days,
        daysMask: const Value(DayMask.weekends),
      ));
      await until(rig.today, () => rig.today.activities.length == 3);
      final before = await rig.db.select(rig.db.activities).get();

      final items = itemsOfDay(rig.today.planOn(monday));
      expect([for (final i in items) i.title], ['Morning run', 'Dentist']);
      final id = await rig.masters.saveRoutineForm(
        null,
        RoutineForm(name: 'Monday routine', days: routineDaysFor(monday.weekday), items: items),
      );
      await until(rig.masters, () => rig.masters.itemsOf(id).length == 2);
      final routine = rig.masters.routineById(id)!;
      expect((routine.name, routine.days), ('Monday routine', DayMask.weekdays));
      expect(
        [
          for (final i in rig.masters.routineForm(routine).items)
            (i.title, i.category, i.icon, i.startMin, i.minutes, i.note, i.alertBefore),
        ],
        [
          ('Morning run', KCategory.workout, 'run', 6 * 60, 40, 'Easy pace', 15),
          ('Dentist', KCategory.routine, null, 11 * 60, 30, null, null),
        ],
      );
      // Saving it changed nothing in the plan.
      expect(await rig.db.select(rig.db.activities).get(), before);
    });
  });

  testWidgets('the Plan tab opens Routines and saves a day as a routine', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      await rig.today.addActivity(ActivitiesCompanion.insert(
        title: 'Morning run',
        category: KCategory.workout,
        iconKey: const Value('run'),
        startMin: 6 * 60,
        durationMin: 40,
        repeat: RepeatKind.days,
      ));
      await until(rig.today, () => rig.today.activities.length == 1);
    });
    await tester.pumpWidget(rig.wrap(const Scaffold(body: PlanScreen())));
    await settle(tester);

    await tester.tap(find.byIcon(Icons.view_day_rounded));
    await settle(tester);
    expect(find.byType(RoutinesScreen), findsOneWidget);
    expect(find.text('Starter routine'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);

    final save = find.widgetWithText(PillButton, 'Save as routine');
    await tester.ensureVisible(save);
    await settle(tester);
    await tester.tap(save);
    await settle(tester);
    expect(find.byType(RoutineEditorScreen), findsOneWidget);
    final name = '${DayMask.longNames[rig.clock.now.weekday - 1]} routine';
    expect(find.widgetWithText(TextField, name), findsOneWidget);
    expect(find.text('Morning run'), findsOneWidget);
    final done = find.widgetWithText(TallPill, 'Save');
    await tester.ensureVisible(done);
    await settle(tester);
    await tester.tap(done);
    await waitFor(tester, () => rig.masters.routines.length == 1);
    await settle(tester);
    final r = rig.masters.routines.single;
    expect(r.name, name);
    expect(rig.masters.itemsOf(r.id).single.title, 'Morning run');
    expect(find.byType(RoutineEditorScreen), findsNothing);
    expect(rig.today.activities, hasLength(1));

    await closeRig(tester, rig);
  });

  testWidgets('Apply in Routines shows what overlaps, can leave it out, and adds the rest', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      await rig.today.addActivity(ActivitiesCompanion.insert(
        title: 'Team call',
        category: KCategory.focus,
        startMin: 18 * 60 + 30,
        durationMin: 60,
        repeat: RepeatKind.days,
      ));
      final id = await rig.masters.saveRoutineForm(
        null,
        RoutineForm(name: 'Office day', items: [
          item('Gym', 18 * 60, 60, category: KCategory.workout, icon: 'gym'),
          item('Dinner', 20 * 60, 30, category: KCategory.meal),
        ]),
      );
      await until(rig.today, () => rig.today.activities.length == 1);
      await until(rig.masters, () => rig.masters.itemsOf(id).length == 2);
    });
    await tester.pumpWidget(rig.wrap(const RoutinesScreen()));
    await settle(tester);
    expect(find.text('Office day'), findsOneWidget);
    expect(find.text('Starter routine'), findsOneWidget);

    // The routine's own Apply, after the Starter routine's.
    final apply = find.widgetWithText(TallPill, 'Apply').last;
    await tester.ensureVisible(apply);
    await settle(tester);
    await tester.tap(apply);
    await settle(tester);
    expect(find.text('Add Office day to your plan'), findsOneWidget);
    expect(find.text('2 new activities'), findsOneWidget);
    expect(find.text('1 overlaps your plan'), findsOneWidget);
    expect(find.text('Gym overlaps Team call · 6:30 PM–7:30 PM'), findsOneWidget);
    expect(find.text('Add 2 activities'), findsOneWidget);

    await tester.tap(find.text('Leave out the one that overlaps'));
    await settle(tester);
    await tester.tap(find.text('Add 1 activity'));
    await waitFor(tester, () => rig.today.activities.length == 2);
    await settle(tester);
    expect(rig.today.activities.map((a) => a.title), containsAll(['Team call', 'Dinner']));
    expect(find.text('Added 1 activity, every day'), findsOneWidget);
    expect(find.byType(RoutineApplySheet), findsNothing);

    await closeRig(tester, rig);
  });
}
