/// Routines: day templates whose timed items go into your plan in one go,
/// as repeating activities on the days you choose or as one-time ones on a
/// date. Applying a routine only ever adds activities: it leaves out what
/// your plan already has, shows what would clash, and never changes or
/// deletes an activity you have.
library;

import 'package:drift/drift.dart' show Value;

import '../data/db/database.dart';
import 'masters.dart';
import 'profile_enums.dart';
import 'schedule.dart';
import 'schedule_types.dart';

/// The longest a routine's name, an item's title and an item's note can be.
const routineNameMaxLength = 60;
const routineItemTitleMaxLength = 60;
const routineItemNoteMaxLength = 120;

/// One timed item of a routine.
class RoutineItemDraft {
  const RoutineItemDraft({
    this.id,
    required this.title,
    required this.category,
    this.icon,
    required this.startMin,
    required this.minutes,
    this.note,
    this.alertBefore,
    this.days = DayMask.everyDay,
  });

  /// The routine item's row id; null for an item not saved yet.
  final String? id;
  final String title;
  final KCategory category;

  /// A key into the activity icon set; null for the category's icon.
  final String? icon;

  /// Minutes since midnight, and how long it takes.
  final int startMin;
  final int minutes;
  final String? note;

  /// As an activity's: null uses your usual lead time, 0 alerts at the
  /// start and -1 turns the alert off.
  final int? alertBefore;

  /// The weekdays it is on within the routine. Your routines' items are on
  /// every day the routine is applied to; the Starter routine has some that
  /// are not (deep work on weekdays, reading at weekends).
  final int days;

  /// An item of one of your routines as it is saved.
  factory RoutineItemDraft.ofRow(RoutineItemRow r) {
    final icon = r.icon.trim();
    final note = r.note?.trim() ?? '';
    return RoutineItemDraft(
      id: r.id,
      title: r.title.trim(),
      category: r.category,
      icon: icon.isEmpty ? null : icon,
      startMin: r.startMin % 1440,
      minutes: r.minutes.clamp(5, 600),
      note: note.isEmpty ? null : note,
      alertBefore: r.alertBefore,
    );
  }

  /// An activity to be, such as one of the Starter routine's.
  factory RoutineItemDraft.ofActivity(ActivitiesCompanion a) => RoutineItemDraft(
        title: a.title.value,
        category: a.category.value,
        icon: a.iconKey.present ? a.iconKey.value : null,
        startMin: a.startMin.value,
        minutes: a.durationMin.value,
        note: a.note.present ? a.note.value : null,
        alertBefore: a.alertBefore.present ? a.alertBefore.value : null,
        days: a.repeat.present && a.repeat.value == RepeatKind.once
            ? DayMask.everyDay
            : a.daysMask.present
                ? a.daysMask.value
                : DayMask.everyDay,
      );

  /// One item of a day's plan, at the time it happens that day.
  factory RoutineItemDraft.ofPlanned(PlannedItem p) {
    final a = p.activity;
    final note = a.note?.trim() ?? '';
    return RoutineItemDraft(
      title: a.title.trim(),
      category: a.category,
      icon: a.iconKey,
      startMin: p.startMin % 1440,
      minutes: a.durationMin,
      note: note.isEmpty ? null : note,
      alertBefore: a.alertBefore,
    );
  }

  RoutineItemDraft copyWith({
    String? title,
    KCategory? category,
    String? Function()? icon,
    int? startMin,
    int? minutes,
    String? Function()? note,
    int? Function()? alertBefore,
    int? days,
  }) =>
      RoutineItemDraft(
        id: id,
        title: title ?? this.title,
        category: category ?? this.category,
        icon: icon == null ? this.icon : icon(),
        startMin: startMin ?? this.startMin,
        minutes: minutes ?? this.minutes,
        note: note == null ? this.note : note(),
        alertBefore: alertBefore == null ? this.alertBefore : alertBefore(),
        days: days ?? this.days,
      );

  /// The same item as a new one, on every day.
  RoutineItemDraft get copy => RoutineItemDraft(
        title: title,
        category: category,
        icon: icon,
        startMin: startMin,
        minutes: minutes,
        note: note,
        alertBefore: alertBefore,
      );

  int get endMin => startMin + minutes;

  /// The row's values, for MastersController.saveRoutine (which sets the
  /// routine and the place in it).
  RoutineItemsCompanion toCompanion() => RoutineItemsCompanion(
        id: id == null ? const Value.absent() : Value(id!),
        title: Value(title.trim()),
        category: Value(category),
        icon: Value(icon ?? ''),
        startMin: Value(startMin),
        minutes: Value(minutes),
        note: Value(note),
        alertBefore: Value(alertBefore),
      );

  @override
  String toString() => 'RoutineItemDraft($title at $startMin)';
}

/// The built-in Starter routine for your rhythm, as the Plan tab offers it
/// on an empty plan: [starterRoutine]'s items, each on its own days.
List<RoutineItemDraft> starterItems({
  required int wakeMin,
  required int sleepMin,
  required ActivityLevel activity,
}) =>
    [
      for (final a in starterRoutine(wakeMin: wakeMin, sleepMin: sleepMin, activity: activity))
        RoutineItemDraft.ofActivity(a),
    ];

/// A day's plan as a routine's items, in time order.
List<RoutineItemDraft> itemsOfDay(List<PlannedItem> plan) => sortedItems([
      for (final p in plan)
        if (p.activity.title.trim().isNotEmpty) RoutineItemDraft.ofPlanned(p),
    ]);

/// The items of [items] on [weekday] (1 = Monday), as items of a routine of
/// your own, which are on every day it is applied to.
List<RoutineItemDraft> itemsOnWeekday(List<RoutineItemDraft> items, int weekday) =>
    [for (final i in items) if (DayMask.has(i.days, weekday)) i.copy];

/// The days a routine made from the plan of a [weekday] (1 = Monday) is
/// usually for: weekdays from a weekday, weekends from a weekend day.
int routineDaysFor(int weekday) => weekday <= 5 ? DayMask.weekdays : DayMask.weekends;

/// [items] by start time, as a routine keeps them.
List<RoutineItemDraft> sortedItems(Iterable<RoutineItemDraft> items) => items.toList()
  ..sort((a, b) {
    final byStart = a.startMin.compareTo(b.startMin);
    return byStart != 0 ? byStart : a.title.compareTo(b.title);
  });

/// Where applying a routine puts its items: on [days] from now on, as
/// repeating activities, or on the one date [onceDay] ("yyyy-mm-dd") as
/// one-time activities.
class RoutineTarget {
  const RoutineTarget.days(int this.days) : onceDay = null;
  const RoutineTarget.once(String this.onceDay) : days = null;

  /// Weekday bits (see DayMask); null for one date.
  final int? days;
  final String? onceDay;

  bool get isOnce => onceDay != null;
}

/// One item of a routine on its way into your plan.
class RoutineAdd {
  const RoutineAdd(this.item, this.activity, this.clashes, {this.passedToday = false});

  final RoutineItemDraft item;

  /// The activity it becomes.
  final ActivitiesCompanion activity;

  /// The activities in your plan it overlaps, with the weekdays they clash
  /// on (empty for a one-time clash).
  final List<(ActivityRow, List<int>)> clashes;

  /// It lands on today at a time that has already passed, so today would
  /// show it as missed at once.
  final bool passedToday;
}

/// What applying a routine would do.
class RoutineApplyPlan {
  const RoutineApplyPlan({required this.adds, required this.existing, required this.offDays, required this.today});

  /// The activities to add, each with what it would clash with.
  final List<RoutineAdd> adds;

  /// Items your plan already has: the same title at the same start, on
  /// every chosen day.
  final List<RoutineItemDraft> existing;

  /// Items that are not on the chosen days.
  final List<RoutineItemDraft> offDays;

  /// The day it was worked out on ("yyyy-mm-dd"), which
  /// [RoutineAdd.passedToday] is about.
  final String today;

  /// The adds that would overlap something in your plan.
  List<RoutineAdd> get clashing => [for (final a in adds) if (a.clashes.isNotEmpty) a];

  /// The adds whose time today has passed.
  List<RoutineAdd> get passed => [for (final a in adds) if (a.passedToday) a];

  /// The adds to make; with [leaveOutClashes], the ones that would overlap
  /// something are left out, and with [leaveOutPassed] the ones whose time
  /// today has passed.
  List<RoutineAdd> chosen({bool leaveOutClashes = false, bool leaveOutPassed = false}) => [
        for (final a in adds)
          if ((!leaveOutClashes || a.clashes.isEmpty) && (!leaveOutPassed || !a.passedToday)) a,
      ];

  /// The activities to create, of the [chosen] adds.
  List<ActivitiesCompanion> activities({bool leaveOutClashes = false, bool leaveOutPassed = false}) => [
        for (final a in chosen(leaveOutClashes: leaveOutClashes, leaveOutPassed: leaveOutPassed)) a.activity,
      ];
}

/// What applying [items] to [target] would add to a plan of [activities].
///
/// On days, each item becomes a repeating activity on the chosen days it
/// is on; days on which an activity with the same title (in any case) and
/// start already repeats are left out, so applying twice adds nothing the
/// second time. On one date, each item becomes a one-time activity, unless
/// that date already has it. Clashes are checked with [findConflicts], with
/// one-time activities before [today] ("yyyy-mm-dd") ignored. Paused
/// activities count as being in your plan; deleted ones don't.
///
/// With [nowMin] (minutes since midnight today), an add that lands on
/// today and starts before then is marked [RoutineAdd.passedToday].
RoutineApplyPlan planRoutineApply(
  List<RoutineItemDraft> items,
  List<ActivityRow> activities,
  RoutineTarget target, {
  required String today,
  int? nowMin,
}) {
  final todayWeekday = parseDateKey(today).weekday;
  bool passed(RoutineItemDraft item) => nowMin != null && item.startMin % 1440 < nowMin;
  final live = [for (final a in activities) if (a.deletedAt == null) a];
  final adds = <RoutineAdd>[];
  final existing = <RoutineItemDraft>[];
  final offDays = <RoutineItemDraft>[];
  // What this routine adds counts too, so an item listed twice goes in once.
  final added = <String, int>{};
  String keyOf(String title, int start) => '${normalizeName(title)}@$start';

  for (final item in items) {
    final title = item.title.trim();
    if (title.isEmpty || title.length > routineItemTitleMaxLength) continue;
    final key = keyOf(title, item.startMin);
    if (target.days case final chosen?) {
      final mask = item.days & chosen & DayMask.everyDay;
      if (mask == 0) {
        offDays.add(item);
        continue;
      }
      var covered = added[key] ?? 0;
      for (final a in live) {
        if (a.repeat == RepeatKind.days && keyOf(a.title, a.startMin) == key) covered |= a.daysMask;
      }
      final left = mask & ~covered & DayMask.everyDay;
      if (left == 0) {
        existing.add(item);
        continue;
      }
      added[key] = covered | left;
      final draft = ActivityDraft(startMin: item.startMin, durationMin: item.minutes, repeat: RepeatKind.days, daysMask: left);
      adds.add(RoutineAdd(
        item,
        _activityOf(item, title, repeat: RepeatKind.days, daysMask: left),
        findConflicts(draft, live, fromDay: today),
        passedToday: DayMask.has(left, todayWeekday) && passed(item),
      ));
    } else {
      final day = target.onceDay!;
      final weekday = parseDateKey(day).weekday;
      if (!DayMask.has(item.days, weekday)) {
        offDays.add(item);
        continue;
      }
      final there = added.containsKey(key) ||
          live.any((a) =>
              keyOf(a.title, a.startMin) == key &&
              (a.repeat == RepeatKind.once ? a.onceDay == day : DayMask.has(a.daysMask, weekday)));
      if (there) {
        existing.add(item);
        continue;
      }
      added[key] = DayMask.bit(weekday);
      final draft = ActivityDraft(
        startMin: item.startMin,
        durationMin: item.minutes,
        repeat: RepeatKind.once,
        daysMask: DayMask.everyDay,
        onceDay: day,
      );
      adds.add(RoutineAdd(
        item,
        _activityOf(item, title, repeat: RepeatKind.once, onceDay: day),
        findConflicts(draft, live, fromDay: today),
        passedToday: day == today && passed(item),
      ));
    }
  }
  return RoutineApplyPlan(adds: adds, existing: existing, offDays: offDays, today: today);
}

/// The activity [item] becomes: a copy of its values, with no link back.
ActivitiesCompanion _activityOf(
  RoutineItemDraft item,
  String title, {
  required RepeatKind repeat,
  int daysMask = DayMask.everyDay,
  String? onceDay,
}) {
  final note = item.note?.trim() ?? '';
  return ActivitiesCompanion.insert(
    title: title,
    category: item.category,
    iconKey: Value(item.icon),
    note: Value(note.isEmpty ? null : note),
    startMin: item.startMin % 1440,
    durationMin: item.minutes,
    repeat: repeat,
    daysMask: Value(daysMask),
    onceDay: Value(onceDay),
    alertBefore: Value(item.alertBefore),
  );
}
