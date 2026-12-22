import 'dart:math' as math;

import '../../core/time/ojas_clock.dart';
import '../../domain/progress.dart';
import '../../domain/schedule_types.dart';
import '../../state/app_state.dart';
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart';

/// Your history, day by day, for the Progress tab: each day's record as the
/// Day Score saw it, summaries for a stretch of days, and streaks.
///
/// Records are kept until the data under them changes, so the minute tick
/// doesn't rebuild a year of days.
class ProgressData {
  ProgressData(this.app, this.today, this.clock);

  final AppState app;
  final TodayController today;
  final OjasClock clock;

  final _cache = <String, DayRecord>{};
  List<Object?> _stamp = const [];

  void _refresh() {
    final stamp = <Object?>[
      today.activities,
      today.occurrences,
      today.water.totals,
      today.meals.byDay,
      today.training.sessions,
      today.prep.focus,
      app.profile,
      today.day,
    ];
    var same = stamp.length == _stamp.length;
    for (var i = 0; same && i < stamp.length; i++) {
      same = identical(stamp[i], _stamp[i]);
    }
    if (!same) {
      _cache.clear();
      _start = null;
      _firstMeal = null;
      _stamp = stamp;
    }
  }

  DateTime get todayDay => today.day;

  DateTime? _start;
  DateTime? _firstMeal;

  /// The first day with anything tracked; nothing before it counts.
  DateTime get startDay {
    _refresh();
    return _start ??= _findStart();
  }

  DateTime _findStart() {
    final t = today.day;
    var first = t;
    void consider(DateTime d) {
      if (d.isBefore(first)) first = d;
    }

    final p = app.profile;
    if (p != null) consider(dayOf(p.createdAt));
    for (final a in today.activities) {
      consider(dayOf(a.createdAt));
    }
    for (final k in today.water.totals.keys) {
      consider(parseDateKey(k));
    }
    for (final k in today.meals.byDay.keys) {
      consider(parseDateKey(k));
    }
    for (final s in today.training.sessions) {
      consider(dayOf(s.startedAt));
    }
    for (final f in today.prep.focus) {
      consider(parseDateKey(f.day));
    }
    // Activity outcomes are only loaded this far back.
    final limit = DateTime(t.year, t.month, t.day - TodayController.historyDays + 1);
    return first.isBefore(limit) ? limit : first;
  }

  /// Protein counts from the first day a meal was logged.
  DateTime get _firstMealDay => _firstMeal ??= today.meals.byDay.entries
      .where((e) => e.value.entries > 0)
      .map((e) => parseDateKey(e.key))
      .fold<DateTime>(DateTime(9999), (a, b) => b.isBefore(a) ? b : a);

  int get studyTargetMin => app.profile?.studyTargetMin ?? 90;

  /// [day]'s record, or null before you started.
  DayRecord? recordOn(DateTime day) {
    _refresh();
    final d = dayOf(day);
    final t = today.day;
    if (d.isAfter(t) || d.isBefore(startDay)) return null;
    if (d == t) return _todayRecord();
    return _cache.putIfAbsent(dateKey(d), () {
      final targets = app.targets(workoutMinutes: today.workoutMinutesOn(d));
      final snap = today.dayOn(
        d,
        waterTargetMl: targets?.waterMl ?? 3000,
        proteinTargetG: targets?.proteinG ?? 140,
        studyTargetMin: studyTargetMin,
        proteinTracked: !d.isBefore(_firstMealDay),
      );
      return _record(d, snap);
    });
  }

  /// Today so far: items still to come aren't missed yet.
  DayRecord _todayRecord() {
    final targets = app.targets(workoutMinutes: today.plannedWorkoutMinutes);
    final snap = today.snapshot(
      clock.now,
      waterTargetMl: targets?.waterMl ?? 3000,
      proteinTargetG: targets?.proteinG ?? 140,
      trainingBonusMl: targets?.trainingBonusMl ?? 0,
      studyTargetMin: studyTargetMin,
    );
    return _record(today.day, snap, isToday: true);
  }

  DayRecord _record(DateTime day, TodaySnapshot s, {bool isToday = false}) => DayRecord(
        day: day,
        score: s.score,
        planned: s.total,
        done: s.doneCount,
        missedTitles: [for (final v in s.items) if (v.status == ItemStatus.missed) v.item.title],
        waterMl: s.waterMl,
        waterTargetMl: s.waterTargetMl,
        proteinG: s.proteinG,
        proteinTargetG: s.proteinTargetG,
        mealsLogged: today.meals.on(day).entries > 0,
        proteinTracked: s.proteinTracked,
        workoutPlanned: s.workout != null,
        trained: s.trainedToday || s.workout?.status == ItemStatus.done,
        studyMin: s.studyMin,
        studyTargetMin: s.studyTargetMin,
        studyPlanned: s.studyPlanned,
        studyBlocksDone: s.studyPlanned && s.studyItems.every((v) => v.status == ItemStatus.done),
        isToday: isToday,
      );

  /// The [n] finished days ending yesterday, oldest first; null before you started.
  List<DayRecord?> finished(int n, {int skip = 0}) {
    final t = today.day;
    final last = DateTime(t.year, t.month, t.day - 1 - skip);
    return [for (final d in daysEnding(last, n)) recordOn(d)];
  }

  /// The range's finished days, and the same number of days before them.
  (PeriodSummary, PeriodSummary) summaries(ProgressRange r) => (
        PeriodSummary(finished(r.days).nonNulls),
        PeriodSummary(finished(r.days, skip: r.days).nonNulls),
      );

  /// Every tracked day from your first to today, oldest first.
  List<DayRecord> history() {
    final t = today.day;
    final n = t.difference(startDay).inDays + 1;
    return [for (final d in daysEnding(t, math.max(1, n))) ?recordOn(d)];
  }

  /// Streaks for every area, over all your history.
  Map<Area, Streak> streaks() {
    final h = history();
    return {for (final a in Area.values) a: streakOf(h, a)};
  }

  /// Days tracked so far.
  int get daysTracked => today.day.difference(startDay).inDays + 1;
}
