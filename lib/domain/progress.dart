import 'dart:math' as math;

/// The areas the Progress tab follows, in their chart order.
enum Area {
  activities('Activities', 'activity'),
  water('Water', 'water'),
  protein('Protein', 'protein'),
  study('Study', 'study'),
  workout('Workouts', 'workout');

  const Area(this.label, this.noun);
  final String label;

  /// For "your longest workout streak".
  final String noun;
}

/// How far back the Progress tab looks.
enum ProgressRange {
  week(7, 'Week', 'week'),
  month(30, 'Month', '30 days'),
  quarter(90, '3 months', '90 days'),
  year(365, 'Year', 'year');

  const ProgressRange(this.days, this.label, this.noun);
  final int days;
  final String label;

  /// "the previous 30 days".
  final String noun;

  /// Trend charts show a bar per day up to a month, then weekly averages.
  bool get weekly => days > 31;
}

/// One day, the way the Day Score saw it.
class DayRecord {
  const DayRecord({
    required this.day,
    required this.score,
    this.planned = 0,
    this.done = 0,
    this.missedTitles = const [],
    this.waterMl = 0,
    required this.waterTargetMl,
    this.proteinG = 0,
    required this.proteinTargetG,
    this.mealsLogged = false,
    this.proteinTracked = false,
    this.workoutPlanned = false,
    this.trained = false,
    this.studyMin = 0,
    required this.studyTargetMin,
    this.studyPlanned = false,
    this.studyBlocksDone = false,
    this.isToday = false,
  });

  final DateTime day;

  /// 0–100, as on Today.
  final int score;

  /// Activities planned and done, and the titles of those missed.
  final int planned;
  final int done;
  final List<String> missedTitles;

  final int waterMl;
  final int waterTargetMl;

  final int proteinG;
  final int proteinTargetG;

  /// Meals were logged on this day; protein is tracked from your first meal on.
  final bool mealsLogged;
  final bool proteinTracked;

  /// A workout was planned; one was finished (planned or not).
  final bool workoutPlanned;
  final bool trained;

  final int studyMin;
  final int studyTargetMin;
  final bool studyPlanned;
  final bool studyBlocksDone;

  /// Today, still going: it shows, but stays out of averages and rates.
  final bool isToday;

  /// Whether [a] applied on this day: rest days leave workouts out, days
  /// without a study block or study leave study out.
  bool counts(Area a) => switch (a) {
        Area.activities => planned > 0,
        Area.water => true,
        Area.protein => proteinTracked,
        Area.study => studyPlanned || studyMin > 0,
        Area.workout => workoutPlanned || trained,
      };

  /// Whether [a]'s target was met, by the same rules as Today and Fuel.
  bool hit(Area a) => switch (a) {
        Area.activities => planned > 0 && done / planned >= 0.8,
        Area.water => waterMl > 0 && waterMl >= waterTargetMl,
        Area.protein => mealsLogged && proteinG >= proteinTargetG,
        Area.study => studyBlocksDone || (studyTargetMin > 0 && studyMin >= studyTargetMin),
        Area.workout => trained,
      };

  /// [a]'s amount, for the trend charts: % of activities done, ml, g, minutes,
  /// or 1 for a workout.
  double amount(Area a) => switch (a) {
        Area.activities => planned == 0 ? 0 : done * 100 / planned,
        Area.water => waterMl.toDouble(),
        Area.protein => proteinG.toDouble(),
        Area.study => studyMin.toDouble(),
        Area.workout => trained ? 1 : 0,
      };
}

/// Score bins for the consistency heatmap: 0 is nothing, 4 is a strong day.
int scoreBin(int score) => switch (score) {
      <= 0 => 0,
      < 40 => 1,
      < 60 => 2,
      < 80 => 3,
      _ => 4,
    };

/// A run of days in a row with [Area]'s target met.
class Streak {
  const Streak(this.current, this.best);

  final int current;
  final int best;

  static const none = Streak(0, 0);
}

/// Days in a row with [a] hit, over [days] (oldest first, ending today).
/// Days where [a] doesn't apply are skipped; today only adds once it's hit.
Streak streakOf(List<DayRecord> days, Area a) {
  var run = 0, best = 0;
  for (final d in days) {
    if (!d.counts(a)) continue;
    if (d.hit(a)) {
      run++;
      best = math.max(best, run);
    } else if (!d.isToday) {
      run = 0;
    }
  }
  return Streak(run, best);
}

/// The numbers for one stretch of days.
class PeriodSummary {
  PeriodSummary(Iterable<DayRecord> records) : days = [for (final r in records) if (!r.isToday) r];

  /// Finished days only: today stays out until it's over.
  final List<DayRecord> days;

  int get count => days.length;
  bool get isEmpty => days.isEmpty;

  double? get averageScore => isEmpty ? null : days.fold(0, (n, d) => n + d.score) / count;

  /// Days with a Day Score of 80 or more.
  int get strongDays => days.where((d) => d.score >= 80).length;

  DayRecord? get best => isEmpty ? null : days.reduce((a, b) => b.score > a.score ? b : a);

  /// (days hit, days it applied).
  (int, int) rate(Area a) {
    var hit = 0, counted = 0;
    for (final d in days) {
      if (!d.counts(a)) continue;
      counted++;
      if (d.hit(a)) hit++;
    }
    return (hit, counted);
  }

  double? fraction(Area a) {
    final (hit, counted) = rate(a);
    return counted == 0 ? null : hit / counted;
  }

  int get studyMin => days.fold(0, (n, d) => n + d.studyMin);
  int get workouts => days.where((d) => d.trained).length;

  /// Average of [a]'s amount over the days it applied.
  double? average(Area a) {
    final ds = days.where((d) => a == Area.protein ? d.mealsLogged : d.counts(a)).toList();
    return ds.isEmpty ? null : ds.fold<double>(0, (n, d) => n + d.amount(a)) / ds.length;
  }
}

/// Average Day Score per weekday (1 = Monday), for weekdays with [min] days.
Map<int, double> weekdayScores(Iterable<DayRecord> records, {int min = 2}) {
  final sums = <int, (int, int)>{};
  for (final r in records) {
    if (r.isToday) continue;
    final (s, n) = sums[r.day.weekday] ?? (0, 0);
    sums[r.day.weekday] = (s + r.score, n + 1);
  }
  return {
    for (final e in sums.entries)
      if (e.value.$2 >= min) e.key: e.value.$1 / e.value.$2,
  };
}

/// Something worth knowing about your progress, found in the numbers.
class Insight {
  const Insight(this.kind, this.title, this.body, this.weight, {this.area});

  final InsightKind kind;
  final String title;
  final String body;
  final Area? area;

  /// How much it stands out; the biggest come first.
  final double weight;
}

enum InsightKind { up, down, pattern, streak, record, study }

const _weekdays = ['Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];

String _pct(double f) => '${(f * 100).round()}%';

String _hours(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  return h == 0 ? '${m}m' : (m == 0 ? '${h}h' : '${h}h ${m}m');
}

/// What stands out in [now] against [before] (the stretch just before it),
/// with [streaks] over all your history. Biggest first, at most [max].
List<Insight> insightsFor(
  PeriodSummary now,
  PeriodSummary before,
  Map<Area, Streak> streaks, {
  required ProgressRange range,
  int max = 4,
}) {
  final out = <Insight>[];
  final prev = 'the previous ${range.noun}';

  // The Day Score against the stretch before.
  final avg = now.averageScore, prevAvg = before.averageScore;
  if (avg != null && prevAvg != null && now.count >= 3 && before.count >= 3) {
    final d = (avg - prevAvg).round();
    if (d.abs() >= 3) {
      out.add(Insight(
        d > 0 ? InsightKind.up : InsightKind.down,
        d > 0 ? 'Day Score up $d' : 'Day Score down ${-d}',
        'Average ${avg.round()}, from ${prevAvg.round()} in $prev.',
        d.abs() * 1.2,
      ));
    }
  }

  // Areas that moved the most.
  for (final a in Area.values) {
    final f = now.fraction(a), p = before.fraction(a);
    if (f == null || p == null || now.rate(a).$2 < 3 || before.rate(a).$2 < 3) continue;
    final d = f - p;
    if (d.abs() < 0.2) continue;
    out.add(Insight(
      d > 0 ? InsightKind.up : InsightKind.down,
      d > 0 ? '${a.label} is up' : '${a.label} slipped',
      'Target met on ${_pct(f)} of days, from ${_pct(p)} in $prev.',
      d.abs() * 30,
      area: a,
    ));
  }

  // Best and weakest weekday.
  if (now.count >= 14) {
    final byDay = weekdayScores(now.days);
    if (byDay.length >= 3) {
      final best = byDay.entries.reduce((a, b) => b.value > a.value ? b : a);
      final worst = byDay.entries.reduce((a, b) => b.value < a.value ? b : a);
      final d = best.value - worst.value;
      if (d >= 12) {
        out.add(Insight(
          InsightKind.pattern,
          '${_weekdays[best.key - 1]} are your best days',
          'Average ${best.value.round()} on ${_weekdays[best.key - 1]}, ${worst.value.round()} on ${_weekdays[worst.key - 1]}.',
          d / 2,
        ));
      }
    }
  }

  // An area that drops at the weekend.
  if (now.count >= 10) {
    for (final a in Area.values) {
      var wHit = 0, wN = 0, eHit = 0, eN = 0;
      for (final d in now.days) {
        if (!d.counts(a)) continue;
        final weekend = d.day.weekday >= DateTime.saturday;
        if (weekend) {
          eN++;
          if (d.hit(a)) eHit++;
        } else {
          wN++;
          if (d.hit(a)) wHit++;
        }
      }
      if (wN < 4 || eN < 2) continue;
      final diff = wHit / wN - eHit / eN;
      if (diff >= 0.3) {
        out.add(Insight(
          InsightKind.pattern,
          '${a.label} drops at the weekend',
          'Target met on ${_pct(wHit / wN)} of weekdays, ${_pct(eHit / eN)} of weekend days.',
          diff * 25,
          area: a,
        ));
      }
    }
  }

  // Streaks: a record being set, or one within reach.
  for (final a in Area.values) {
    final s = streaks[a] ?? Streak.none;
    if (s.current >= 5 && s.current == s.best) {
      out.add(Insight(InsightKind.streak, 'Your longest ${a.noun} streak yet',
          '${s.current} days in a row. Keep it going today.', 14 + s.current / 5,
          area: a));
    } else if (s.current >= 3 && s.best - s.current <= 3 && s.best > s.current) {
      final gap = s.best - s.current;
      out.add(Insight(InsightKind.streak, '$gap ${gap == 1 ? 'day' : 'days'} from your best ${a.noun} streak',
          '${s.current} days in a row; your best is ${s.best}.', 12,
          area: a));
    }
  }

  // Study time.
  if (now.studyMin >= 60) {
    final p = before.studyMin;
    out.add(Insight(
      InsightKind.study,
      '${_hours(now.studyMin)} of study',
      p > 0 ? 'From ${_hours(p)} in $prev.' : 'Over ${now.count} days, about ${_hours((now.studyMin / math.max(1, now.count)).round())} a day.',
      p > 0 ? 4 + ((now.studyMin - p).abs() / math.max(p, 60)) * 6 : 4,
      area: Area.study,
    ));
  }

  // Strong days and the best one.
  if (now.count >= 7 && now.strongDays > 0) {
    final b = now.best!;
    out.add(Insight(
      InsightKind.record,
      '${now.strongDays} strong ${now.strongDays == 1 ? 'day' : 'days'}',
      'A Day Score of 80 or more on ${now.strongDays} of ${now.count} days. Best: ${b.score} on ${_dayName(b.day)}.',
      3 + now.strongDays / now.count * 6,
    ));
  }

  out.sort((a, b) => b.weight.compareTo(a.weight));
  return out.take(max).toList();
}

String _dayName(DateTime d) => '${_weekdays[d.weekday - 1].substring(0, 3)} ${d.day} ${_monthShort[d.month - 1]}';

const _monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The [n] days ending on [last], oldest first.
List<DateTime> daysEnding(DateTime last, int n) => [
      for (var i = n - 1; i >= 0; i--) DateTime(last.year, last.month, last.day - i),
    ];

/// Monday of [d]'s week.
DateTime weekStart(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));
