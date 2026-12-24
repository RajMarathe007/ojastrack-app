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
import 'package:ojastrack/domain/routines.dart';
import 'package:ojastrack/domain/schedule.dart' show computeStreak;
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/interviews/interview_widgets.dart' show ChoicePill, TallPill;
import 'package:ojastrack/features/masters/activity_type_writes.dart';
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

    test('what would land on today at a time already past is marked, on days and on the date', () {
      final items = [item('Wake up', 7 * 60, 15), item('Lunch', 13 * 60, 30), item('Read', 21 * 60, 30)];
      // On Tuesday at 8 PM.
      List<String> passed(RoutineTarget target, {int? nowMin = 20 * 60, List<ActivityRow> plan = const []}) => [
            for (final a in planRoutineApply(items, plan, target, today: today, nowMin: nowMin).passed) a.item.title,
          ];
      expect(passed(const RoutineTarget.days(DayMask.everyDay)), ['Wake up', 'Lunch']);
      expect(passed(const RoutineTarget.days(DayMask.weekdays)), ['Wake up', 'Lunch']);
      expect(passed(const RoutineTarget.once(today)), ['Wake up', 'Lunch']);
      // Not today, or no time given: nothing has passed.
      expect(passed(const RoutineTarget.days(DayMask.weekends)), isEmpty);
      expect(passed(const RoutineTarget.once(saturday)), isEmpty);
      expect(passed(const RoutineTarget.days(DayMask.everyDay), nowMin: null), isEmpty);
      // What starts this minute hasn't passed.
      expect(passed(const RoutineTarget.days(DayMask.everyDay), nowMin: 13 * 60), ['Wake up']);
      // Already in your plan on Tuesdays: the days added leave today out.
      final tuesdays = act('Wake up', 7 * 60, 15, mask: DayMask.bit(DateTime.tuesday));
      expect(passed(const RoutineTarget.days(DayMask.everyDay), plan: [tuesdays]), ['Lunch']);

      final every = planRoutineApply(
        items,
        const [],
        const RoutineTarget.days(DayMask.everyDay),
        today: today,
        nowMin: 20 * 60,
      );
      expect(every.today, today);
      expect(every.activities(), hasLength(3), reason: 'on days, they are added and start next time');
      final once = planRoutineApply(items, const [], const RoutineTarget.once(today), today: today, nowMin: 20 * 60);
      expect([for (final a in once.activities(leaveOutPassed: true)) a.title.value], ['Read']);
      expect(once.activities(), hasLength(3));
    });
  });

  test('days in a sentence keep their capitals', () {
    expect(DayMask.phrase(DayMask.everyDay), 'every day');
    expect(DayMask.phrase(DayMask.weekdays), 'on weekdays');
    expect(DayMask.phrase(DayMask.weekends), 'on weekends');
    expect(DayMask.phrase(DayMask.bit(DateTime.monday)), 'on Monday');
    expect(DayMask.phrase(DayMask.bit(DateTime.monday) | DayMask.bit(DateTime.wednesday)), 'on Mon, Wed');
  });

  test('an item title is measured as the database does', () {
    // 31 runners look like 31 letters, but take 62 places in the database.
    final form = RoutineForm(name: 'Runs', items: [item('🏃' * 31, 7 * 60, 30)]);
    expect(form.problem, 'Item titles can have at most $routineItemTitleMaxLength letters');
    form.items = [item('🏃' * 30, 7 * 60, 30)];
    expect(form.problem, isNull);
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
      final ids = await applyRoutinePlan(rig.today, plan);
      expect(ids, hasLength(2));
      await until(rig.today, () => rig.today.activities.length == 4);
      final after = await rig.db.select(rig.db.activities).get();
      for (final b in before) {
        expect(after.firstWhere((a) => a.id == b.id), b, reason: b.title);
      }
      final added = {for (final a in after) if (!before.any((b) => b.id == a.id)) a.title: a};
      expect({for (final a in added.values) a.id}, ids.toSet());
      expect(added['Wake up']!.daysMask, DayMask.weekends);
      expect((added['Gym']!.daysMask, added['Gym']!.iconKey), (DayMask.everyDay, 'gym'));

      final again = planRoutineApply(items, rig.today.activities, every, today: day);
      expect((again.adds.length, again.existing.length), (0, 2));
      expect(await applyRoutinePlan(rig.today, again), isEmpty);
      expect(await rig.db.select(rig.db.activities).get(), hasLength(4));

      // Undo takes back just what was added, and the plan is as it was.
      await rig.today.deleteActivities(ids);
      await until(rig.today, () => rig.today.activities.length == 2);
      final undone = await rig.db.select(rig.db.activities).get();
      for (final b in before) {
        expect(undone.firstWhere((a) => a.id == b.id), b, reason: b.title);
      }
      expect([for (final a in undone) if (ids.contains(a.id)) a.deletedAt != null], [true, true]);
    });

    /// Four habits, ten days old, done on each of the last eight days and
    /// today; then a routine of [items] applied on [mask] at 8 PM. Returns
    /// the new activities' ids and the first day after today they are on.
    Future<(List<String>, DateTime)> applyInTheEvening(List<RoutineItemDraft> items, int mask) async {
      final now = rig.clock.now;
      DateTime dayAt(int offset) => DateTime(now.year, now.month, now.day + offset);
      for (var i = 0; i < 4; i++) {
        final id = await rig.today.addActivity(ActivitiesCompanion.insert(
          createdAt: Value(dayAt(-10)),
          updatedAt: Value(dayAt(-10)),
          title: 'Habit $i',
          category: KCategory.routine,
          startMin: 5 * 60 + i * 20,
          durationMin: 15,
          repeat: RepeatKind.days,
        ));
        for (var d = 0; d <= 8; d++) {
          await rig.today.schedule.setOutcome(id, dateKey(dayAt(-d)), status: OccurrenceStatus.done);
        }
      }
      await until(rig.today, () => rig.today.activities.length == 4 && rig.today.streakDays == 9);
      final plan = planRoutineApply(
        items,
        rig.today.activities,
        RoutineTarget.days(mask),
        today: dateKey(now),
        nowMin: 20 * 60,
      );
      expect([for (final a in plan.passed) a.item.title], ['Wake up', 'Lunch']);
      final ids = await applyRoutinePlan(rig.today, plan);
      expect(ids, hasLength(3));
      await until(
        rig.today,
        () =>
            rig.today.activities.length == 7 &&
            rig.today.occurrences.where((o) => o.status == OccurrenceStatus.moved).length == 2,
      );
      var next = dayAt(1);
      while (!DayMask.has(mask, next.weekday)) {
        next = DateTime(next.year, next.month, next.day + 1);
      }
      return (ids, next);
    }

    for (final (label, mask) in [
      ('every day', (int weekday) => DayMask.everyDay),
      ("on today's kind of day, such as weekdays on a weekday", routineDaysFor),
    ]) {
      test('applied $label at 8 PM, what has passed today starts next time and the streak holds', () async {
        final items = [item('Wake up', 7 * 60, 15), item('Lunch', 13 * 60, 30), item('Read', 21 * 60, 30)];
        final days = mask(rig.clock.now.weekday);
        final (ids, next) = await applyInTheEvening(items, days);
        final thisDay = dayOf(rig.clock.now);
        List<String> titlesOn(DateTime day) => [for (final p in rig.today.planOn(day)) p.activity.title];
        expect(titlesOn(thisDay), ['Habit 0', 'Habit 1', 'Habit 2', 'Habit 3', 'Read']);
        expect(titlesOn(next), containsAll(['Wake up', 'Lunch', 'Read']));
        // Four of five done today still counts, and so does today tomorrow.
        expect(rig.today.streakDays, 9);
        final tomorrow = DateTime(thisDay.year, thisDay.month, thisDay.day + 1);
        final streakTomorrow = computeStreak(
          today: tomorrow,
          activities: rig.today.activities,
          occurrences: rig.today.occurrences,
        );
        expect(streakTomorrow, 9);

        // Undo takes them back with what was written for today.
        await rig.today.deleteActivities(ids);
        await until(rig.today, () => rig.today.activities.length == 4);
        final outcomes = await rig.db.select(rig.db.occurrences).get();
        expect([for (final o in outcomes) if (ids.contains(o.activityId)) o.deletedAt != null], [true, true]);
        expect(rig.today.streakDays, 9);
      });
    }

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
    // At noon, so nothing in the routine has passed today.
    rig.clock.previewAt(12 * 60);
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
    final sheet = find.byType(RoutineApplySheet);
    expect(find.descendant(of: sheet, matching: find.text('Add to your plan')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('Office day')), findsOneWidget);
    expect(find.text('2 new activities'), findsOneWidget);
    expect(find.text('1 overlaps your plan'), findsOneWidget);
    expect(find.text('Gym overlaps Team call · 6:30 PM–7:30 PM'), findsOneWidget);
    expect(find.text('Add 2 activities'), findsOneWidget);
    expect(find.textContaining('next time'), findsNothing);

    await tester.tap(find.text('Leave out the one that overlaps'));
    await settle(tester);
    await tester.tap(find.text('Add 1 activity'));
    await waitFor(tester, () => rig.today.activities.length == 2);
    await settle(tester);
    expect(rig.today.activities.map((a) => a.title), containsAll(['Team call', 'Dinner']));
    expect(find.text('Added 1 activity, every day'), findsOneWidget);
    expect(find.byType(RoutineApplySheet), findsNothing);

    // Undo takes back the one added, and only that.
    await tester.tap(find.text('Undo'));
    await waitFor(tester, () => rig.today.activities.length == 1);
    await settle(tester);
    expect(rig.today.activities.single.title, 'Team call');

    await closeRig(tester, rig);
  });

  testWidgets('applied on days of your choosing, the message names them as written', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    final monWed = DayMask.bit(DateTime.monday) | DayMask.bit(DateTime.wednesday);
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      final id = await rig.masters.saveRoutineForm(
        null,
        RoutineForm(name: 'Class days', days: monWed, items: [
          item('Evening class', 19 * 60, 90, category: KCategory.focus),
          item('Revise notes', 21 * 60, 30, category: KCategory.focus),
        ]),
      );
      await until(rig.masters, () => rig.masters.itemsOf(id).length == 2);
    });
    rig.clock.previewAt(12 * 60);
    await tester.pumpWidget(rig.wrap(const RoutinesScreen()));
    await settle(tester);
    final apply = find.widgetWithText(TallPill, 'Apply').last;
    await tester.ensureVisible(apply);
    await settle(tester);
    await tester.tap(apply);
    await settle(tester);
    // The routine's days, which are none of the usual ones.
    expect(tester.widget<ChoicePill>(find.widgetWithText(ChoicePill, 'Custom')).selected, isTrue);
    await tester.tap(find.text('Add 2 activities'));
    await waitFor(tester, () => rig.today.activities.length == 2);
    await settle(tester);
    expect(find.text('Added 2 activities, on Mon, Wed'), findsOneWidget);
    expect({for (final a in rig.today.activities) a.daysMask}, {monWed});

    await closeRig(tester, rig);
  });

  testWidgets('an Apply that fails says so, adds nothing, and Add can be tapped again', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      final id = await rig.masters.saveRoutineForm(
        null,
        RoutineForm(name: 'Office day', items: [
          item('Gym', 18 * 60, 60, category: KCategory.workout, icon: 'gym'),
          item('Dinner', 20 * 60, 30, category: KCategory.meal),
        ]),
      );
      await until(rig.masters, () => rig.masters.itemsOf(id).length == 2);
      // As if the phone's storage were full for a moment.
      await rig.db.customStatement(
        "CREATE TRIGGER no_room BEFORE INSERT ON activities BEGIN SELECT RAISE(ABORT, 'no room'); END",
      );
    });
    rig.clock.previewAt(12 * 60);
    await tester.pumpWidget(rig.wrap(const RoutinesScreen()));
    await settle(tester);
    final apply = find.widgetWithText(TallPill, 'Apply').last;
    await tester.ensureVisible(apply);
    await settle(tester);
    await tester.tap(apply);
    await settle(tester);
    await tester.tap(find.text('Add 2 activities'));
    await waitFor(tester, () => find.text("Couldn't add the routine").evaluate().isNotEmpty);
    expect(find.byType(RoutineApplySheet), findsOneWidget);
    expect(rig.today.activities, isEmpty);

    await tester.runAsync(() => rig.db.customStatement('DROP TRIGGER no_room'));
    // Once the message has gone, Add is there to tap again.
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    await tester.tap(find.text('Add 2 activities'));
    await waitFor(tester, () => rig.today.activities.length == 2);
    await settle(tester);
    expect(find.byType(RoutineApplySheet), findsNothing);
    expect(find.text('Added 2 activities, every day'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await closeRig(tester, rig);
  });

  testWidgets('at 8 PM, what has passed today starts next time, or is left out of today alone', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late MastersRig rig;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      final id = await rig.masters.saveRoutineForm(
        null,
        RoutineForm(name: 'Full day', items: [
          item('Wake up', 7 * 60, 15),
          item('Lunch', 13 * 60, 30, category: KCategory.meal),
          item('Read', 21 * 60, 30, category: KCategory.focus),
        ]),
      );
      await until(rig.masters, () => rig.masters.itemsOf(id).length == 3);
    });
    rig.clock.previewAt(20 * 60);
    await tester.pumpWidget(rig.wrap(const RoutinesScreen()));
    await settle(tester);
    final apply = find.widgetWithText(TallPill, 'Apply').last;
    await tester.ensureVisible(apply);
    await settle(tester);
    await tester.tap(apply);
    await settle(tester);
    expect(find.text('2 start next time, as their time today has passed.'), findsOneWidget);
    expect(find.text('Add 3 activities'), findsOneWidget);

    // Today alone: the earlier ones, named, would only show as missed, so
    // they are left out unless you keep them.
    await tester.tap(find.text('One date'));
    await settle(tester);
    expect(find.text('2 are earlier today and would show as missed: Wake up, Lunch.'), findsOneWidget);
    final leave = find.widgetWithText(ChoicePill, 'Leave out the 2 earlier ones');
    await tester.scrollUntilVisible(leave, 100, scrollable: listIn(RoutineApplySheet));
    await settle(tester);
    expect(tester.widget<ChoicePill>(leave).selected, isTrue);
    expect(find.text('Add 1 activity'), findsOneWidget);
    await tester.tap(leave);
    await settle(tester);
    expect(find.text('Add 3 activities'), findsOneWidget);
    await tester.tap(leave);
    await settle(tester);
    await tester.tap(find.text('Add 1 activity'));
    await waitFor(tester, () => rig.today.activities.length == 1);
    await settle(tester);
    final read = rig.today.activities.single;
    expect((read.title, read.repeat, read.onceDay), ('Read', RepeatKind.once, rig.today.todayKey));
    expect(rig.today.occurrences, isEmpty, reason: 'nothing is marked on a date of its own');

    await closeRig(tester, rig);
  });

  group('the routine editor', () {
    Future<MastersRig> openRig(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1236, 2676);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      return (await tester.runAsync(MastersRig.open))!;
    }

    /// The app around a button that opens the editor, of [routineId] or of
    /// a new routine.
    Widget editorOpener(MastersRig rig, String label, {String? routineId}) =>
        opener(rig, label, (context) => Navigator.of(context).push(RoutineEditorScreen.route(routineId: routineId)));

    Finder inSheet(Finder f) => find.descendant(of: find.byType(RoutineItemSheet), matching: f);

    Future<void> addItem(WidgetTester tester, String title) async {
      final add = find.widgetWithText(TallPill, 'Add item');
      await tester.ensureVisible(add);
      await settle(tester);
      await tester.tap(add);
      await settle(tester);
      await tester.enterText(inSheet(find.byType(TextField)).first, title);
      await settle(tester);
      await tester.tap(inSheet(find.text('Add item')));
      await settle(tester);
    }

    testWidgets('Back asks before it throws away what is not saved', (tester) async {
      final rig = await openRig(tester);
      await tester.pumpWidget(editorOpener(rig, 'new'));
      await tester.tap(find.text('new'));
      await settle(tester);
      // Nothing typed yet: Back just goes back.
      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
      expect(find.byType(RoutineEditorScreen), findsNothing);

      await tester.tap(find.text('new'));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Name, like Office day'), 'Evenings');
      await addItem(tester, 'Read');
      expect(find.text('Read'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
      expect(find.text('Discard this routine?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await settle(tester);
      expect(find.byType(RoutineEditorScreen), findsOneWidget);
      expect(find.text('Read'), findsOneWidget);

      // The phone's Back asks too.
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('Discard this routine?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await settle(tester);
      expect(find.byType(RoutineEditorScreen), findsNothing);
      expect(rig.masters.routines, isEmpty);

      await closeRig(tester, rig);
    });

    testWidgets("Remove in an item's sheet can be undone, as a swipe can", (tester) async {
      final rig = await openRig(tester);
      late String id;
      await tester.runAsync(() async {
        id = await rig.masters.saveRoutineForm(
          null,
          RoutineForm(name: 'Mornings', items: [item('Wake up', 6 * 60, 15), item('Stretch', 6 * 60 + 30, 15)]),
        );
        await until(rig.masters, () => rig.masters.itemsOf(id).length == 2);
      });
      await tester.pumpWidget(editorOpener(rig, 'edit', routineId: id));
      await tester.tap(find.text('edit'));
      await settle(tester);
      await tester.tap(find.text('Stretch'));
      await settle(tester);
      await tester.tap(find.widgetWithText(TallPill, 'Remove'));
      await settle(tester);
      expect(find.text('Stretch'), findsNothing);
      expect(find.text('Removed Stretch'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(find.text('Stretch'), findsOneWidget);
      // As it was opened again, so Back doesn't ask.
      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
      expect(find.byType(RoutineEditorScreen), findsNothing);

      await closeRig(tester, rig);
    });

    testWidgets('a save that fails can be tapped again', (tester) async {
      final rig = await openRig(tester);
      // As if the phone's storage were full for a moment.
      await tester.runAsync(() => rig.db.customStatement(
            "CREATE TRIGGER no_room BEFORE INSERT ON routines BEGIN SELECT RAISE(ABORT, 'no room'); END",
          ));
      await tester.pumpWidget(editorOpener(rig, 'new'));
      await tester.tap(find.text('new'));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Name, like Office day'), 'Evenings');
      await addItem(tester, 'Read');
      final save = find.widgetWithText(TallPill, 'Save');
      await tester.ensureVisible(save);
      await settle(tester);
      await tester.tap(save);
      await waitFor(tester, () => find.text("Couldn't save the routine").evaluate().isNotEmpty);
      expect(find.byType(RoutineEditorScreen), findsOneWidget);
      expect(rig.masters.routines, isEmpty);

      await tester.runAsync(() => rig.db.customStatement('DROP TRIGGER no_room'));
      // Once the message has gone, Save is there to tap again.
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      await tester.tap(save);
      await waitFor(tester, () => rig.masters.routines.length == 1);
      await settle(tester);
      expect(find.byType(RoutineEditorScreen), findsNothing);
      expect(rig.masters.itemsOf(rig.masters.routines.single.id).single.title, 'Read');

      await closeRig(tester, rig);
    });
  });

  group("an item's sheet", () {
    testWidgets('keeps an alert picked by hand, follows the title otherwise, and offers an hour', (tester) async {
      tester.view.physicalSize = const Size(1236, 2676);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final rig = (await tester.runAsync(MastersRig.open))!;
      await tester.runAsync(() async {
        final id = await rig.masters.saveActivityType(
          null,
          ActivityTypeForm(
            name: 'Evening jog',
            category: KCategory.workout,
            icon: 'run',
            minutes: 40,
            alertBefore: 30,
          ),
        );
        await until(rig.masters, () => rig.masters.activityTypeBook.byId(id) != null);
      });
      RoutineItemResult? got;
      Future<void> open({RoutineItemDraft? item}) async {
        got = null;
        await tester.pumpWidget(
          opener(rig, 'item', (context) async => got = await showRoutineItemSheet(context, item: item)),
        );
        await tester.tap(find.text('item'));
        await settle(tester);
      }

      final title = find.descendant(of: find.byType(RoutineItemSheet), matching: find.byType(TextField)).first;
      /// Scrolls to the alert choice [label], and back to the title.
      Future<ChoicePill> alert(String label, {bool tap = false}) async {
        final pill = find.widgetWithText(ChoicePill, label);
        await tester.scrollUntilVisible(pill, 100, scrollable: listIn(RoutineItemSheet));
        await settle(tester);
        if (tap) {
          await tester.tap(pill);
          await settle(tester);
        }
        final chosen = tester.widget<ChoicePill>(pill);
        await backToTop(tester, listIn(RoutineItemSheet));
        return chosen;
      }

      Future<void> addIt() async {
        final add = find.descendant(of: find.byType(RoutineItemSheet), matching: find.text('Add item'));
        await tester.ensureVisible(add);
        await settle(tester);
        await tester.tap(add);
        await settle(tester);
      }

      // A type's alert comes with its title, and goes when the title moves on.
      await open();
      await tester.enterText(title, 'Evening jog');
      await settle(tester);
      expect((await alert('30 min')).selected, isTrue);
      await tester.enterText(title, 'Read a book');
      await settle(tester);
      expect((await alert('Usual')).selected, isTrue);

      // Picked by hand, it stays whatever the title becomes.
      expect((await alert('At start', tap: true)).selected, isTrue);
      await tester.enterText(title, 'Evening jog');
      await settle(tester);
      await addIt();
      final jog = got!.item!;
      expect((jog.title, jog.category, jog.alertBefore), ('Evening jog', KCategory.workout, 0));

      // An hour before is one of the choices.
      await open(item: item('Evening jog', 19 * 60, 40, alert: 60));
      expect((await alert('1 hour')).selected, isTrue);
      await tester.tap(find.byTooltip('Close'));
      await settle(tester);

      // A title the database can't hold is refused, not lost.
      await open();
      await tester.enterText(title, '🏃' * 31);
      await settle(tester);
      await addIt();
      expect(find.text('At most $routineItemTitleMaxLength letters'), findsOneWidget);
      expect(find.byType(RoutineItemSheet), findsOneWidget);
      expect(got, isNull);

      await closeRig(tester, rig);
    });
  });
}
