import '../../domain/prep.dart' show isStudyActivity;
import '../../domain/progress.dart';
import '../../domain/schedule.dart' show planFor;
import '../../domain/schedule_types.dart';
import '../../domain/week_review.dart';
import '../progress/progress_data.dart';
import '../today/data/today_controller.dart';

/// The days of the week starting on [weekStart], Monday first.
List<DateTime> weekDays(DateTime weekStart) => [
      for (var i = 0; i < 7; i++) DateTime(weekStart.year, weekStart.month, weekStart.day + i),
    ];

/// The week starting on [weekStart] in numbers, from the same day records
/// as the Progress tab: its seven days, the week before, streaks over all
/// your history up to its Sunday, and the focus activities you did.
WeekSummary summarizeWeek(ProgressData data, DateTime weekStart) {
  final monday = DateTime(weekStart.year, weekStart.month, weekStart.day);
  final before = DateTime(monday.year, monday.month, monday.day - 7);
  final end = weekEndOf(monday);
  final history = [for (final r in data.history()) if (!r.day.isAfter(end)) r];
  return WeekSummary.from(
    weekStart: monday,
    days: [for (final d in weekDays(monday)) data.recordOn(d)],
    previous: [for (final d in weekDays(before)) data.recordOn(d)],
    streaks: {for (final a in Area.values) a: streakOf(history, a)},
    focusMin: [for (final d in weekDays(monday)) focusMinutesOn(data.today, d)],
  );
}

/// Minutes of focus activities ticked off on [day]: deep work, reading and
/// the like. Study blocks are left out, as study time is counted on its own.
int focusMinutesOn(TodayController today, DateTime day) {
  if (dayOf(day).isAfter(today.day)) return 0;
  return planFor(day, today.activities, today.occurrences, onlyExisting: true)
      .where((p) => p.isDone && p.activity.category == KCategory.focus && !isStudyActivity(p.activity))
      .fold(0, (n, p) => n + p.activity.durationMin);
}

/// How [area] is going this week so far, for the focus card on Today. Past
/// days with nothing logged are left out, as in the review; today counts
/// as open until its target is met.
AreaWeek focusSoFar(ProgressData data, Area area) {
  final monday = weekStart(data.todayDay);
  return AreaWeek.of(area, [
    for (final d in weekDays(monday))
      if (data.recordOn(d) case final r? when r.isToday || loggedAnything(r)) r else null,
  ]);
}

/// The average Day Score of [week]'s finished days with something logged,
/// as the review counts it; null when there are none.
double? weekAverage(ProgressData data, DateTime week) => PeriodSummary([
      for (final d in weekDays(week))
        if (data.recordOn(d) case final r? when loggedAnything(r)) r,
    ]).averageScore;

/// Whether anything was logged in [week].
bool weekHasData(ProgressData data, DateTime week) => weekDays(week).any((d) {
      final r = data.recordOn(d);
      return r != null && loggedAnything(r);
    });
