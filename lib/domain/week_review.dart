/// The Sunday weekly review: a week's numbers in plain words, what you wrote
/// about it, and when the review is due. Pure Dart, so it is easy to test.
library;

import '../core/format.dart';
import 'progress.dart';
import 'schedule_types.dart';
import 'settings.dart';

/// Words for how a week felt, 1 (rough) to 5 (great).
const feelWords = ['Rough', 'Meh', 'Okay', 'Good', 'Great'];

/// [rating]'s word ("Good"), or null when the week wasn't rated.
String? feelWord(int? rating) => rating == null || rating < 1 || rating > 5 ? null : feelWords[rating - 1];

/// The weekly review opens on Sunday at 5 PM and stays open all Monday.
const reviewOpensMin = 17 * 60;

/// The Sunday reminder's settings. They sit with the other alert settings
/// (same "alerts_" keys) and sync with them.
class ReviewPrefs {
  const ReviewPrefs({this.on = true, this.atMin = defaultAtMin});

  /// Reads them from [settings]: on, at 7 PM, until changed.
  factory ReviewPrefs.of(KSettings settings) => ReviewPrefs(
        on: settings.flag(keyOn, fallback: true),
        atMin: settings.number(keyAt, defaultAtMin, min: 0, max: 24 * 60 - 1),
      );

  /// Whether the Sunday reminder rings ("true" or "false").
  static const keyOn = 'alerts_review';

  /// Minutes since midnight on Sunday.
  static const keyAt = 'alerts_review_at';
  static const defaultAtMin = 19 * 60;

  final bool on;
  final int atMin;
}

/// The reminder's title.
const reviewReminderTitle = 'Your week in review';

/// The reminder's line under the title.
const reviewReminderBody = 'Three minutes to look back and choose one focus for next week.';

const _monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The Sunday of the week that starts on [weekStart].
DateTime weekEndOf(DateTime weekStart) => DateTime(weekStart.year, weekStart.month, weekStart.day + 6);

/// "14 – 20 Dec", or "28 Dec – 3 Jan" when the week crosses a month.
String weekRange(DateTime weekStart) {
  final end = weekEndOf(weekStart);
  final last = '${end.day} ${_monthShort[end.month - 1]}';
  return weekStart.month == end.month
      ? '${weekStart.day} – $last'
      : '${weekStart.day} ${_monthShort[weekStart.month - 1]} – $last';
}

// ---- When it's due ----

/// The week a review is for at [now]: this week from Sunday 5 PM, last week
/// all of Monday, and none on other days.
DateTime? reviewWeekAt(DateTime now) {
  final monday = weekStart(now);
  if (now.weekday == DateTime.sunday && now.hour * 60 + now.minute >= reviewOpensMin) return monday;
  if (now.weekday == DateTime.monday) return DateTime(monday.year, monday.month, monday.day - 7);
  return null;
}

/// Whether Today should offer the weekly review: from Sunday 5 PM until
/// Monday 11:59 PM, while that week's review isn't done. [doneWeekStarts]
/// holds the Mondays ("yyyy-mm-dd") of the weeks already reviewed.
bool reviewDue(DateTime now, Set<String> doneWeekStarts) {
  final week = reviewWeekAt(now);
  return week != null && !doneWeekStarts.contains(dateKey(week));
}

/// When the next Sunday reminder should ring: this Sunday at [atMin] if
/// that's still ahead and the week isn't reviewed yet, otherwise the Sunday
/// after (and so on). Null only if the next few weeks are all reviewed.
DateTime? nextReviewReminder(DateTime now, Set<String> doneWeekStarts, {int atMin = ReviewPrefs.defaultAtMin}) {
  final minute = atMin.clamp(0, 24 * 60 - 1);
  final monday = weekStart(now);
  for (var w = 0; w < 4; w++) {
    final start = DateTime(monday.year, monday.month, monday.day + 7 * w);
    final at = DateTime(start.year, start.month, start.day + 6, minute ~/ 60, minute % 60);
    if (!at.isAfter(now) || doneWeekStarts.contains(dateKey(start))) continue;
    return at;
  }
  return null;
}

// ---- A saved review ----

/// What you wrote about one week: how it felt, what went well, what to
/// change, and one focus and intention for the week after.
class WeekReview {
  const WeekReview({
    required this.weekStart,
    this.id,
    this.rating,
    this.wentWell,
    this.toChange,
    this.focus,
    this.intention,
    this.doneAt,
  });

  /// Monday of the week reviewed.
  final DateTime weekStart;

  /// The database row's id, once saved.
  final String? id;

  /// How the week felt, 1 (rough) to 5 (great).
  final int? rating;
  final String? wentWell;
  final String? toChange;

  /// The area to give extra care the week after, if any.
  final Area? focus;
  final String? intention;

  /// When you finished it; null while it's a draft.
  final DateTime? doneAt;

  /// Finished, not a draft.
  bool get done => doneAt != null;

  /// Monday as "yyyy-mm-dd", the key a week's review is stored under.
  String get weekKey => dateKey(weekStart);

  /// An intention line was written.
  bool get hasIntention => intention?.trim().isNotEmpty ?? false;

  /// Nothing written or chosen yet.
  bool get isBlank =>
      rating == null &&
      (wentWell?.trim().isEmpty ?? true) &&
      (toChange?.trim().isEmpty ?? true) &&
      focus == null &&
      !hasIntention;
}

/// The [Area] stored as [name] ("water"), or null.
Area? areaNamed(String? name) => Area.values.where((a) => a.name == name).firstOrNull;

// ---- A week in numbers ----

/// How one area went on one day of a week.
enum DayMark {
  /// The target was met.
  hit,

  /// It applied and the target was missed.
  missed,

  /// Today, not met yet: it still can be.
  open,

  /// It didn't apply (a rest day, no study planned), or the day isn't tracked.
  none,
}

/// Whether anything was logged on [r]'s day: an activity done, water, a
/// meal, a workout or study. The review counts a day with nothing logged as
/// not tracked, so a few days away from the app read as gaps, not misses.
bool loggedAnything(DayRecord r) =>
    r.score > 0 || r.done > 0 || r.waterMl > 0 || r.mealsLogged || r.trained || r.studyMin > 0;

/// [days] with the ones where nothing was logged left out (null).
List<DayRecord?> onlyLogged(List<DayRecord?> days) => [
      for (final d in days) d != null && loggedAnything(d) ? d : null,
    ];

/// [a] on the day of [r], by the same rules as the Progress tab. Today only
/// counts once its target is met.
DayMark markOf(DayRecord? r, Area a) {
  if (r == null || !r.counts(a)) return DayMark.none;
  if (r.hit(a)) return DayMark.hit;
  return r.isToday ? DayMark.open : DayMark.missed;
}

/// One area over a week: its marks from Monday to Sunday, the days hit
/// against the days it applied, and the same counts for the week before.
class AreaWeek {
  const AreaWeek({required this.area, required this.marks, this.prevHit = 0, this.prevCounted = 0});

  /// [a] over [days] (Monday first) and [previous] (the week before).
  factory AreaWeek.of(Area a, List<DayRecord?> days, {List<DayRecord?> previous = const []}) {
    final before = [for (final r in previous) markOf(r, a)];
    return AreaWeek(
      area: a,
      marks: [for (final r in days) markOf(r, a)],
      prevHit: before.where((m) => m == DayMark.hit).length,
      prevCounted: before.where((m) => m == DayMark.hit || m == DayMark.missed).length,
    );
  }

  final Area area;
  final List<DayMark> marks;
  final int prevHit;
  final int prevCounted;

  /// Days hit this week.
  int get hit => marks.where((m) => m == DayMark.hit).length;

  /// Days the area applied this week, hit or missed (today only once hit).
  int get counted => marks.where((m) => m == DayMark.hit || m == DayMark.missed).length;

  /// The share of counted days hit, this week and the week before; null with
  /// nothing to count.
  double? get fraction => counted == 0 ? null : hit / counted;
  double? get prevFraction => prevCounted == 0 ? null : prevHit / prevCounted;

  /// The change in the share of days hit against the week before, in points; null
  /// when either week has nothing to compare.
  int? get changePts {
    final f = fraction, p = prevFraction;
    return f == null || p == null ? null : ((f - p) * 100).round();
  }

  /// "3 of 5 days".
  String get daysText => '$hit of $counted ${counted == 1 ? 'day' : 'days'}';

  /// How it's going in a week still under way: "3 of 5 days so far".
  String get soFarText {
    if (counted == 0) return marks.contains(DayMark.open) ? 'Today’s the first day of it' : 'Nothing to count yet';
    return '$daysText so far';
  }
}

/// A streak still going at the end of a week.
class WeekStreak {
  const WeekStreak(this.area, this.days);

  final Area area;
  final int days;
}

/// What a [WeekLine] is about, for its icon.
enum WeekLineKind { perfect, up, down, streak, score, best, study, workouts, weekend, weak, missed, steady }

/// One plain sentence about the week, found in the numbers.
class WeekLine {
  const WeekLine(this.kind, this.text, {this.area});

  final WeekLineKind kind;
  final String text;

  /// The area it's about, if one.
  final Area? area;
}

/// One week, Monday to Sunday, in numbers and plain words, for the Sunday
/// review. Today (when the week is still going) shows in the totals and
/// counts in an area once its target is met, but stays out of averages, as
/// on the Progress tab.
class WeekSummary {
  WeekSummary._({
    required this.weekStart,
    required this.days,
    required this.previous,
    required this.averageScore,
    required this.previousAverage,
    required this.best,
    required this.areas,
    required this.waterMl,
    required this.waterAvgMl,
    required this.proteinAvgG,
    required this.studyMin,
    required this.previousStudyMin,
    required this.workouts,
    required this.workoutsPlanned,
    required this.focusMin,
    required this.streak,
  });

  /// The week starting on Monday [weekStart] from its seven [days] (Monday
  /// first; null before you started or still to come) and the seven days
  /// before it. Days with nothing logged count as not tracked (see
  /// [loggedAnything]). [streaks] are over all your history up to the week's
  /// end (when left out, they are counted over these two weeks). [focusMin]
  /// is the minutes of focus activities (deep work, reading) done each day.
  factory WeekSummary.from({
    required DateTime weekStart,
    required List<DayRecord?> days,
    List<DayRecord?> previous = const [],
    Map<Area, Streak>? streaks,
    List<int> focusMin = const [],
  }) {
    final week = onlyLogged(days), weekBefore = onlyLogged(previous);
    final finished = [for (final d in week) if (d != null && !d.isToday) d];
    final before = [for (final d in weekBefore) if (d != null && !d.isToday) d];
    double? average(List<DayRecord> ds) => ds.isEmpty ? null : ds.fold<int>(0, (n, d) => n + d.score) / ds.length;
    final tracked = week.nonNulls.toList();
    final mealDays = finished.where((d) => d.mealsLogged).toList();

    // Streaks count every day, logged or not, as on the Progress tab.
    final runs = streaks ??
        {
          for (final a in Area.values) a: streakOf([...previous.nonNulls, ...days.nonNulls], a),
        };
    WeekStreak? streak;
    for (final a in Area.values) {
      final n = runs[a]?.current ?? 0;
      if (n >= 2 && (streak == null || n > streak.days)) streak = WeekStreak(a, n);
    }

    return WeekSummary._(
      weekStart: DateTime(weekStart.year, weekStart.month, weekStart.day),
      days: List.unmodifiable(week),
      previous: List.unmodifiable(weekBefore),
      averageScore: average(finished),
      previousAverage: average(before),
      best: finished.isEmpty ? null : finished.reduce((a, b) => b.score > a.score ? b : a),
      areas: {for (final a in Area.values) a: AreaWeek.of(a, week, previous: weekBefore)},
      waterMl: tracked.fold(0, (n, d) => n + d.waterMl),
      waterAvgMl: finished.isEmpty ? null : (finished.fold(0, (n, d) => n + d.waterMl) / finished.length).round(),
      proteinAvgG: mealDays.isEmpty ? null : (mealDays.fold(0, (n, d) => n + d.proteinG) / mealDays.length).round(),
      studyMin: tracked.fold(0, (n, d) => n + d.studyMin),
      previousStudyMin: weekBefore.nonNulls.fold(0, (n, d) => n + d.studyMin),
      workouts: tracked.where((d) => d.trained).length,
      workoutsPlanned: tracked.where((d) => d.workoutPlanned).length,
      focusMin: focusMin.fold(0, (n, m) => n + m),
      streak: streak,
    );
  }

  /// Monday of the week.
  final DateTime weekStart;

  /// Monday to Sunday; null before you started, with nothing logged, or
  /// still to come.
  final List<DayRecord?> days;

  /// The week before, Monday first.
  final List<DayRecord?> previous;

  /// The average Day Score of the finished days, and of the week before.
  final double? averageScore;
  final double? previousAverage;

  /// The finished day with the highest Day Score.
  final DayRecord? best;

  /// Each area's days hit, with the week before.
  final Map<Area, AreaWeek> areas;

  /// Water drunk over the week (today so far included), and per finished day.
  final int waterMl;
  final int? waterAvgMl;

  /// Average protein on finished days with meals logged.
  final int? proteinAvgG;

  /// Minutes studied in the week (focus blocks and logged time) and the week before.
  final int studyMin;
  final int previousStudyMin;

  /// Days you trained, and days a workout was planned.
  final int workouts;
  final int workoutsPlanned;

  /// Minutes of focus activities done (deep work, reading).
  final int focusMin;

  /// The longest streak still going at the end of the week.
  final WeekStreak? streak;

  /// Sunday of the week.
  DateTime get weekEnd => weekEndOf(weekStart);

  /// Days with anything tracked, today included.
  int get trackedDays => days.nonNulls.length;

  /// Tracked days that are over (today not included).
  int get finishedDays => days.where((d) => d != null && !d.isToday).length;

  /// Nothing tracked all week.
  bool get isEmpty => trackedDays == 0;

  /// Days with a Day Score of 80 or more.
  int get strongDays => days.where((d) => d != null && !d.isToday && d.score >= 80).length;

  /// The average Day Score against the week before, when both had three finished days.
  int? get scoreChange {
    final a = averageScore, p = previousAverage;
    final prevDays = previous.where((d) => d != null && !d.isToday).length;
    if (a == null || p == null || finishedDays < 3 || prevDays < 3) return null;
    return (a - p).round();
  }

  /// The target most days had, for intention ideas.
  int get _waterTargetMl => _usual([for (final d in days.nonNulls) d.waterTargetMl], 3000);
  int get _proteinTargetG => _usual([for (final d in days.nonNulls) d.proteinTargetG], 140);
  int get _studyTargetMin => _usual([for (final d in days.nonNulls) d.studyTargetMin], 90);

  static int _usual(List<int> xs, int fallback) {
    if (xs.isEmpty) return fallback;
    final counts = <int, int>{};
    for (final x in xs) {
      counts[x] = (counts[x] ?? 0) + 1;
    }
    return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// The activity missed on most days (at least two), with how many.
  (String, int)? get mostMissed {
    final counts = <String, int>{};
    for (final d in days.nonNulls) {
      if (d.isToday) continue;
      for (final t in d.missedTitles.toSet()) {
        counts[t] = (counts[t] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) return null;
    final top = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
    return top.value >= 2 ? (top.key, top.value) : null;
  }

  // ---- In plain words ----

  /// The best thing about the week, or null when nothing was tracked.
  WeekLine? get highlight {
    if (isEmpty) return null;
    final found = <(WeekLine, double)>[];
    for (final w in areas.values) {
      if (w.counted >= 4 && w.hit == w.counted) {
        found.add((WeekLine(WeekLineKind.perfect, _everyText(w), area: w.area), 10.0 + w.counted));
      }
      final pts = w.changePts;
      if (pts != null && pts >= 25 && w.hit - w.prevHit >= 2) {
        found.add((
          WeekLine(WeekLineKind.up, '${_metText(w)}, up from ${w.prevHit} the week before.', area: w.area),
          6 + pts / 10,
        ));
      }
    }
    if (streak case final s? when s.days >= 5) {
      found.add((WeekLine(WeekLineKind.streak, 'A ${s.days}-day ${s.area.noun} streak, still going.', area: s.area), 5 + s.days / 3));
    }
    if (scoreChange case final d? when d >= 5) {
      found.add((WeekLine(WeekLineKind.score, 'Your Day Score averaged ${averageScore!.round()}, up $d on the week before.'), 4 + d / 3));
    }
    if (best case final b? when b.score >= 80) {
      found.add((WeekLine(WeekLineKind.best, 'Your best day was ${weekdayName(b.day)}, with a Day Score of ${b.score}.'), 3));
    }
    if (studyMin >= 120) {
      final up = previousStudyMin > 0 && studyMin > previousStudyMin
          ? ', up from ${fmtMins(previousStudyMin)} the week before'
          : '';
      found.add((WeekLine(WeekLineKind.study, 'You studied for ${fmtMins(studyMin)}$up.', area: Area.study), 3 + studyMin / 120));
    }
    if (workouts >= 3) {
      found.add((WeekLine(WeekLineKind.workouts, 'You trained on $workouts days.', area: Area.workout), 3 + workouts / 2));
    }
    if (found.isEmpty) {
      final n = trackedDays;
      return WeekLine(WeekLineKind.steady, 'You tracked $n ${n == 1 ? 'day' : 'days'}. Every day you log makes the next review clearer.');
    }
    return found.reduce((a, b) => b.$2 > a.$2 ? b : a).$1;
  }

  /// What needs care in the week ahead, or null when nothing stands out.
  WeekLine? get watchOut {
    if (isEmpty) return null;
    final found = <(WeekLine, double)>[];
    for (final w in areas.values) {
      final f = w.fraction;
      if (f != null && f <= 0.5 && w.counted >= 3) {
        found.add((WeekLine(WeekLineKind.weak, '${_metText(w)}.', area: w.area), 10 * (1 - f) + w.counted / 2));
      }
      final pts = w.changePts;
      if (pts != null && pts <= -25 && w.prevHit - w.hit >= 2) {
        found.add((
          WeekLine(WeekLineKind.down, '${_metText(w)}, down from ${w.prevHit} the week before.', area: w.area),
          7 + pts.abs() / 10,
        ));
      }
      if (_weekendDip(w)) {
        found.add((WeekLine(WeekLineKind.weekend, '${w.area.label} slipped at the weekend.', area: w.area), 6));
      }
    }
    if (scoreChange case final d? when d <= -5) {
      found.add((WeekLine(WeekLineKind.score, 'Your Day Score averaged ${averageScore!.round()}, down ${-d} on the week before.'), 5 + d.abs() / 3));
    }
    if (mostMissed case (final title, final n)? when n >= 3) {
      found.add((WeekLine(WeekLineKind.missed, 'You missed $title on $n days.', area: Area.activities), 4.0 + n));
    }
    if (found.isEmpty) return null;
    return found.reduce((a, b) => b.$2 > a.$2 ? b : a).$1;
  }

  /// Met on most weekdays but on no finished weekend day.
  bool _weekendDip(AreaWeek w) {
    var wHit = 0, wN = 0, eN = 0, eHit = 0;
    for (final (i, m) in w.marks.indexed) {
      if (m != DayMark.hit && m != DayMark.missed) continue;
      final hit = m == DayMark.hit;
      if (i >= 5) {
        eN++;
        if (hit) eHit++;
      } else {
        wN++;
        if (hit) wHit++;
      }
    }
    return wN >= 3 && wHit / wN >= 0.75 && eN >= 1 && eHit == 0;
  }

  /// The area to suggest as the next week's focus: the one to watch out for, or
  /// else the one met least often.
  Area? get suggestedFocus {
    if (watchOut?.area case final a?) return a;
    AreaWeek? low;
    for (final w in areas.values) {
      final f = w.fraction;
      if (f == null || w.counted < 3 || f >= 0.8) continue;
      if (low == null || f < low.fraction!) low = w;
    }
    return low?.area;
  }

  /// Three short things that went well, to tap into "What went well".
  List<String> get wentWellIdeas {
    final out = <String>[];
    final strong = [
      for (final w in areas.values)
        if ((w.fraction ?? 0) >= 0.7 && w.counted >= 3) w,
    ]..sort((a, b) => b.fraction!.compareTo(a.fraction!));
    for (final w in strong) {
      out.add(switch (w.area) {
        Area.activities => 'Kept to my plan',
        Area.water => 'Drank enough water',
        Area.protein => 'Hit my protein',
        Area.study => 'Kept up my study',
        Area.workout => 'Got my workouts in',
      });
    }
    if (streak case final s? when s.days >= 3) out.add('Kept my ${s.area.noun} streak going');
    if (best case final b? when b.score >= 70) out.add('${weekdayName(b.day)} was a strong day');
    for (final w in areas.values) {
      if ((w.changePts ?? 0) >= 20) out.add('${w.area.label} improved');
    }
    out.addAll(const ['Showed up most days', 'Kept going on busy days', 'Rested when I needed to']);
    return out.toSet().take(3).toList();
  }

  /// Three small changes for the week ahead, led by what to watch out for.
  List<String> get changeIdeas {
    final out = <String>[];
    final watch = watchOut;
    if (watch?.kind == WeekLineKind.weekend) out.add('Keep weekends closer to weekdays');
    if (mostMissed case (final title, _)?) out.add('Find a better time for $title');
    final area = watch?.area ?? suggestedFocus;
    if (area != null) {
      out.addAll(switch (area) {
        Area.activities => const ['Plan a little less each day', 'Move what I keep skipping', 'Look at my plan each morning'],
        Area.water => const ['Start drinking earlier in the day', 'Keep a bottle within reach', 'A glass with every meal'],
        Area.protein => const ['Log every meal', 'Add protein to breakfast', 'Keep a protein snack handy'],
        Area.study => const ['Protect my study block', 'Study before screens at night', 'Shorter sessions on busy days'],
        Area.workout => const ['Plan workouts I can keep', 'Lay out my kit the night before', 'A short workout beats none'],
      });
    }
    out.addAll(const ['Go to bed on time', 'Plan the week on Sunday', 'One small thing at a time']);
    return out.toSet().take(3).toList();
  }

  /// A starting point for the next week's intention with [focus] as the focus.
  String intentionIdea(Area? focus) => switch (focus) {
        null => 'One small thing to do a little better',
        Area.activities => 'Get through most of my plan every day',
        Area.water => 'Drink ${fmtLitres(_waterTargetMl)} every day',
        Area.protein => 'Reach $_proteinTargetG g of protein every day',
        Area.study => 'Study ${fmtMins(_studyTargetMin)} on every study day',
        Area.workout => workoutsPlanned > 0
            ? 'Do all $workoutsPlanned planned ${workoutsPlanned == 1 ? 'workout' : 'workouts'}'
            : 'Train three times this week',
      };

  /// "You met your water target on 2 of 7 days".
  static String _metText(AreaWeek w) {
    final h = w.hit, n = w.counted;
    return switch (w.area) {
      Area.activities => 'You kept to your plan on $h of $n days',
      Area.water => 'You met your water target on $h of $n days',
      Area.protein => 'You reached your protein target on $h of $n days',
      Area.study => 'You met your study goal on $h of $n study days',
      Area.workout => 'You did $h of $n workouts',
    };
  }

  /// "You met your water target every day".
  static String _everyText(AreaWeek w) {
    final n = w.counted;
    final every = n == 7 ? 'every day' : 'on all $n days';
    return switch (w.area) {
      Area.activities => 'You kept to your plan $every.',
      Area.water => 'You met your water target $every.',
      Area.protein => 'You reached your protein target $every.',
      Area.study => n == 7 ? 'You met your study goal every day.' : 'You met your study goal on all $n study days.',
      Area.workout => 'You did every workout: $n of $n.',
    };
  }
}
