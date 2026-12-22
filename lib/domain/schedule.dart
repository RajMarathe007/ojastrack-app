import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;

import '../data/db/database.dart';
import 'profile_enums.dart';
import 'schedule_types.dart';

/// One activity resolved for one day, with what happened to it.
class PlannedItem {
  const PlannedItem(this.activity, this.occurrence);

  final ActivityRow activity;
  final OccurrenceRow? occurrence;

  int get startMin => occurrence?.startMin ?? activity.startMin;
  int get endMin => startMin + activity.durationMin;
  bool get isDone => occurrence?.status == OccurrenceStatus.done;
}

extension ActivityRules on ActivityRow {
  bool occursOn(DateTime day) => switch (repeat) {
        RepeatKind.once => onceDay == dateKey(day),
        RepeatKind.days => DayMask.has(daysMask, day.weekday),
      };

  String get ruleLabel => switch (repeat) {
        RepeatKind.once => 'Once',
        RepeatKind.days => DayMask.describe(daysMask),
      };
}

/// The activities on [day], in time order. Items moved to another day are
/// left out. With [onlyExisting], activities created after that day are
/// ignored (used for history, so new habits do not rewrite the past).
List<PlannedItem> planFor(
  DateTime day,
  List<ActivityRow> activities,
  List<OccurrenceRow> occurrences, {
  bool onlyExisting = false,
}) {
  final key = dateKey(day);
  final byActivity = {
    for (final o in occurrences)
      if (o.day == key) o.activityId: o,
  };
  final items = <PlannedItem>[
    for (final a in activities)
      if (a.active &&
          a.deletedAt == null &&
          a.occursOn(day) &&
          !(onlyExisting && dayOf(a.createdAt).isAfter(dayOf(day))) &&
          byActivity[a.id]?.status != OccurrenceStatus.moved)
        PlannedItem(a, byActivity[a.id]),
  ];
  items.sort((a, b) => a.startMin.compareTo(b.startMin));
  return items;
}

/// The hydration item a drink logged at [nowMin] ticks off: one not done
/// yet, from 30 minutes before it starts to 3 hours after it ends, the
/// closest in time first.
PlannedItem? dueWaterItem(List<PlannedItem> plan, int nowMin) {
  final due = plan
      .where((p) =>
          p.activity.category == KCategory.water &&
          !p.isDone &&
          nowMin >= p.startMin - 30 &&
          nowMin <= p.endMin + 180)
      .toList()
    ..sort((a, b) => (a.startMin - nowMin).abs().compareTo((b.startMin - nowMin).abs()));
  return due.firstOrNull;
}

/// Consecutive days with at least [threshold] of planned activities done.
/// Days with nothing planned don't break the streak; today only counts once
/// it reaches the threshold.
int computeStreak({
  required DateTime today,
  required List<ActivityRow> activities,
  required List<OccurrenceRow> occurrences,
  double threshold = 0.8,
  int maxDays = 120,
}) {
  if (activities.isEmpty) return 0;
  final firstDay = dayOf(activities.map((a) => a.createdAt).reduce((a, b) => a.isBefore(b) ? a : b));
  var streak = 0;
  for (var i = 0; i < maxDays; i++) {
    final day = DateTime(today.year, today.month, today.day - i);
    if (day.isBefore(firstDay)) break;
    final plan = planFor(day, activities, occurrences, onlyExisting: true);
    if (plan.isEmpty) continue;
    final ratio = plan.where((p) => p.isDone).length / plan.length;
    if (ratio >= threshold) {
      streak++;
    } else if (i > 0) {
      break;
    }
  }
  return streak;
}

/// First 15-minute-aligned gap of [durationMin] after [fromMin] and before
/// [dayEndMin], avoiding the [busy] (start, end) ranges.
int? findFreeSlot(
  List<(int, int)> busy,
  int fromMin,
  int durationMin, {
  int dayEndMin = 22 * 60,
}) {
  var t = ((fromMin + 14) ~/ 15) * 15;
  while (t + durationMin <= dayEndMin) {
    final start = t;
    if (!busy.any((b) => start < b.$2 && b.$1 < start + durationMin)) return t;
    t += 15;
  }
  return null;
}

/// A draft activity used by the editor to check for clashes.
class ActivityDraft {
  const ActivityDraft({
    required this.startMin,
    required this.durationMin,
    required this.repeat,
    required this.daysMask,
    this.onceDay,
    this.id,
  });

  final String? id;
  final int startMin;
  final int durationMin;
  final RepeatKind repeat;
  final int daysMask;
  final String? onceDay;
}

/// Activities that overlap [draft] in time on at least one shared day,
/// with the weekdays they clash on (empty for one-time clashes). One-time
/// activities before [fromDay] ("yyyy-mm-dd") are in the past and ignored.
List<(ActivityRow, List<int>)> findConflicts(
  ActivityDraft draft,
  List<ActivityRow> activities, {
  String? fromDay,
}) {
  final out = <(ActivityRow, List<int>)>[];
  for (final a in activities) {
    if (a.id == draft.id || !a.active || a.deletedAt != null) continue;
    if (fromDay != null && a.repeat == RepeatKind.once && a.onceDay!.compareTo(fromDay) < 0) continue;
    final overlaps = draft.startMin < a.startMin + a.durationMin && a.startMin < draft.startMin + draft.durationMin;
    if (!overlaps) continue;
    if (draft.repeat == RepeatKind.days && a.repeat == RepeatKind.days) {
      final shared = draft.daysMask & a.daysMask;
      if (shared != 0) out.add((a, DayMask.weekdaysIn(shared)));
    } else if (draft.repeat == RepeatKind.once && a.repeat == RepeatKind.once) {
      if (draft.onceDay == a.onceDay) out.add((a, const []));
    } else {
      final once = draft.repeat == RepeatKind.once ? draft.onceDay : a.onceDay;
      final mask = draft.repeat == RepeatKind.days ? draft.daysMask : a.daysMask;
      if (once != null && DayMask.has(mask, parseDateKey(once).weekday)) out.add((a, const []));
    }
  }
  return out;
}

/// What a typed title most likely means: category, icon and duration.
class ActivityGuess {
  const ActivityGuess(this.category, this.iconKey, this.durationMin);

  final KCategory category;
  final String iconKey;
  final int durationMin;
}

const _guessRules = <(String, ActivityGuess)>[
  (r'deep work|focus', ActivityGuess(KCategory.focus, 'focus', 90)),
  (r'protein shake|whey|shake', ActivityGuess(KCategory.meal, 'meal', 10)),
  (r'breakfast|lunch|dinner|snack|meal|eat', ActivityGuess(KCategory.meal, 'meal', 30)),
  (r'coffee|tea|chai', ActivityGuess(KCategory.routine, 'coffee', 10)),
  (r'cook', ActivityGuess(KCategory.meal, 'cook', 30)),
  (r'water|hydrat|drink', ActivityGuess(KCategory.water, 'water', 5)),
  (r'wake|morning routine', ActivityGuess(KCategory.routine, 'wake', 15)),
  (r'yoga', ActivityGuess(KCategory.workout, 'yoga', 30)),
  (r'stretch|mobility', ActivityGuess(KCategory.routine, 'stretch', 15)),
  (r'walk|steps', ActivityGuess(KCategory.workout, 'walk', 30)),
  (r'run|jog|cardio|cycl|swim', ActivityGuess(KCategory.workout, 'run', 30)),
  (r'gym|workout|push|pull|leg|chest|back|strength|lift|training|abs|core', ActivityGuess(KCategory.workout, 'gym', 60)),
  (r'read|book', ActivityGuess(KCategory.focus, 'read', 30)),
  (r'study|class|learn|course|exam', ActivityGuess(KCategory.focus, 'study', 60)),
  (r'work|office|meeting|code', ActivityGuess(KCategory.focus, 'work', 60)),
  (r'meditat|breath|pray|puja|mindful', ActivityGuess(KCategory.routine, 'meditate', 15)),
  (r'journal|write|diary|plan', ActivityGuess(KCategory.focus, 'journal', 15)),
  (r'wind down|relax|unwind', ActivityGuess(KCategory.routine, 'winddown', 30)),
  (r'sleep|bed|lights out|nap', ActivityGuess(KCategory.routine, 'sleep', 15)),
  (r'shower|bath', ActivityGuess(KCategory.routine, 'shower', 15)),
  (r'medicine|meds|vitamin|supplement|tablet', ActivityGuess(KCategory.routine, 'meds', 5)),
  (r'family|kids|parents', ActivityGuess(KCategory.routine, 'family', 30)),
  (r'call', ActivityGuess(KCategory.routine, 'call', 15)),
  (r'clean|laundry|chores', ActivityGuess(KCategory.routine, 'clean', 30)),
  (r'commute|drive|travel', ActivityGuess(KCategory.routine, 'commute', 30)),
  (r'music|guitar|piano|sing', ActivityGuess(KCategory.focus, 'music', 30)),
  (r'sun|outside|fresh air', ActivityGuess(KCategory.routine, 'sun', 15)),
];

/// Smart entry: "Morning walk" → workout, walk icon, 30 min.
ActivityGuess? guessActivity(String title) {
  final t = title.toLowerCase();
  for (final (pattern, guess) in _guessRules) {
    if (RegExp(pattern).hasMatch(t)) return guess;
  }
  return null;
}

/// A sensible first week built from your wake/sleep times and activity level.
List<ActivitiesCompanion> starterRoutine({
  required int wakeMin,
  required int sleepMin,
  required ActivityLevel activity,
}) {
  int at(int m) => m % 1440; // a bedtime after midnight wraps to early morning
  final bed = sleepMin < wakeMin ? sleepMin + 1440 : sleepMin; // after midnight
  final (workoutDays, workoutLen, workoutTitle, workoutIcon) = switch (activity) {
    ActivityLevel.sedentary => (1 | 4 | 16, 30, 'Evening walk', 'walk'),
    ActivityLevel.light => (1 | 8, 45, 'Workout', 'gym'),
    ActivityLevel.moderate => (1 | 4 | 16, 60, 'Strength training', 'gym'),
    ActivityLevel.active => (63, 60, 'Training', 'gym'),
    ActivityLevel.athlete => (DayMask.everyDay, 75, 'Training', 'gym'),
  };
  ActivitiesCompanion make(String title, KCategory c, String icon, int start, int len,
          {int mask = DayMask.everyDay, String? note}) =>
      ActivitiesCompanion.insert(
        title: title,
        category: c,
        iconKey: Value(icon),
        note: Value(note),
        startMin: at(start),
        durationMin: len,
        repeat: RepeatKind.days,
        daysMask: Value(mask),
      );

  final dinner = math.max(wakeMin + 12 * 60, bed - 150);
  return [
    make('Wake up & hydrate', KCategory.routine, 'wake', wakeMin, 15, note: '500 ml water'),
    make('Mobility & stretch', KCategory.routine, 'stretch', wakeMin + 20, 15),
    make('Breakfast', KCategory.meal, 'meal', wakeMin + 60, 20),
    make('Deep work', KCategory.focus, 'focus', math.max(wakeMin + 150, 9 * 60 + 30), 120,
        mask: DayMask.weekdays, note: 'Phone on Do Not Disturb'),
    make('Lunch', KCategory.meal, 'meal', 13 * 60, 30),
    make('Snack', KCategory.meal, 'meal', 16 * 60 + 30, 15),
    make(workoutTitle, KCategory.workout, workoutIcon, 18 * 60, workoutLen, mask: workoutDays),
    make('Dinner', KCategory.meal, 'meal', dinner, 30),
    make('Read 20 pages', KCategory.focus, 'read', bed - 75, 30, mask: DayMask.weekends),
    make('Wind down', KCategory.routine, 'winddown', bed - 30, 30, note: 'No screens'),
    make('Lights out', KCategory.routine, 'sleep', bed, 15),
  ];
}
