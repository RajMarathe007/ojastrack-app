/// Steps and sleep read from Samsung Health, worked out for showing: goals,
/// streaks, averages, how steady your bedtime is, and which day a sleep
/// counts for. Pure Dart, so Today, Progress and the Samsung Health screen
/// all agree and it is easy to test.
library;

import 'dart:math' as math;

import '../core/format.dart';
import 'schedule_types.dart';
import 'settings.dart';

/// Settings for Samsung Health. Every key starts with "health_", so they stay
/// on this phone: never synced and never restored from a backup.
abstract final class HealthKeys {
  /// Whether OjasTrack reads Samsung Health (through Health Connect).
  static const on = 'health_on';

  /// Steps a day to aim for.
  static const stepsGoal = 'health_steps_goal';

  /// Minutes of sleep a night to aim for. Unset, the goal follows the sleep
  /// and wake-up times in your profile.
  static const sleepGoalMin = 'health_sleep_goal_min';

  /// When Health Connect was last read, in milliseconds since 1970.
  static const lastRead = 'health_last_read';

  /// Whether the invitation to connect was put away on Today.
  static const inviteDismissed = 'health_invite_dismissed';
}

/// What OjasTrack follows from Samsung Health with a goal and a streak.
/// Neither counts in the Day Score: they keep their own streaks.
enum HealthMetric {
  steps('Steps', 'day'),
  sleep('Sleep', 'night');

  const HealthMetric(this.label, this.per);
  final String label;

  /// The unit a streak counts in: "day", "night".
  final String per;
}

const defaultStepsGoal = 8000;
const defaultSleepGoalMin = 8 * 60;

/// The lowest and highest goals the app offers.
const minStepsGoal = 1000, maxStepsGoal = 40000;
const minSleepGoalMin = 4 * 60, maxSleepGoalMin = 12 * 60;

/// Your steps goal: the one you set, else 8,000.
int stepsGoalOf(KSettings s) => s.number(HealthKeys.stepsGoal, defaultStepsGoal, min: minStepsGoal, max: maxStepsGoal);

/// Your sleep goal in minutes: the one you set, else the time from your
/// bedtime to your wake-up in your profile ([bedMin], [wakeMin], minutes
/// since midnight), else 8 hours. An empty setting follows the profile again.
int sleepGoalOf(KSettings s, {int? bedMin, int? wakeMin}) => sleepGoalFollowsProfile(s)
    ? profileSleepGoal(bedMin, wakeMin)
    : s.number(HealthKeys.sleepGoalMin, defaultSleepGoalMin, min: minSleepGoalMin, max: maxSleepGoalMin);

/// Whether the sleep goal comes from your sleep and wake-up times rather
/// than one you set.
bool sleepGoalFollowsProfile(KSettings s) => int.tryParse(s.raw[HealthKeys.sleepGoalMin] ?? '') == null;

/// The time between going to bed and waking up, as a sleep goal; 8 hours when
/// either is unknown or the gap is implausible.
int profileSleepGoal(int? bedMin, int? wakeMin) {
  if (bedMin == null || wakeMin == null) return defaultSleepGoalMin;
  final window = (wakeMin - bedMin) % 1440;
  return window < minSleepGoalMin || window > maxSleepGoalMin ? defaultSleepGoalMin : window;
}

/// One day as read from Samsung Health: its steps, and the sleep that ended
/// that morning (so last night belongs to today).
class HealthDay {
  const HealthDay({required this.day, this.steps, this.sleepMin, this.sleepStart, this.sleepEnd});

  /// Midnight of the day.
  final DateTime day;
  final int? steps;

  /// Minutes asleep, and when that sleep started and ended.
  final int? sleepMin;
  final DateTime? sleepStart;
  final DateTime? sleepEnd;

  /// [metric]'s amount (steps, or minutes asleep), or null when nothing was read.
  int? valueOf(HealthMetric metric) {
    final v = switch (metric) {
      HealthMetric.steps => steps,
      HealthMetric.sleep => sleepMin,
    };
    return v == null || v <= 0 ? null : v;
  }

  /// Whether the sleep window is known (start and end).
  bool get hasWindow => sleepStart != null && sleepEnd != null && sleepEnd!.isAfter(sleepStart!);
}

/// The days in [days] by their day key.
Map<String, HealthDay> healthByDay(Iterable<HealthDay> days) => {for (final d in days) dateKey(d.day): d};

/// A run of days in a row meeting a goal, now and at its longest.
class HealthStreak {
  const HealthStreak(this.current, this.best);

  final int current;
  final int best;

  static const none = HealthStreak(0, 0);
}

/// Days in a row with [metric] at [goal] or more, ending [today]. A day with
/// nothing read ends a run. Today's steps are still adding up, so today only
/// adds once its goal is met, and until then the run from yesterday still
/// stands. Last night's sleep is over once it has been read, so a short
/// night ends the run straight away.
HealthStreak healthStreak(Iterable<HealthDay> days, HealthMetric metric, int goal, DateTime today) {
  final values = <String, int?>{};
  DateTime? first;
  for (final d in days) {
    values[dateKey(d.day)] = d.valueOf(metric);
    if (first == null || d.day.isBefore(first)) first = d.day;
  }
  if (first == null) return HealthStreak.none;
  final last = dayOf(today);
  var run = 0, best = 0;
  for (var d = dayOf(first); !d.isAfter(last); d = DateTime(d.year, d.month, d.day + 1)) {
    final v = values[dateKey(d)];
    if (v != null && v >= goal) {
      run++;
      best = math.max(best, run);
    } else if (d != last || (metric == HealthMetric.sleep && v != null)) {
      run = 0;
    }
  }
  return HealthStreak(run, best);
}

/// The last day whose [metric] is complete: today for sleep (last night is
/// over), yesterday for steps (today's are still adding up).
DateTime lastFullDay(HealthMetric metric, DateTime today) {
  final t = dayOf(today);
  return metric == HealthMetric.sleep ? t : DateTime(t.year, t.month, t.day - 1);
}

/// An average and how many days it is over.
class HealthAverage {
  const HealthAverage(this.value, this.days);

  final double value;
  final int days;
}

/// The average of [metric] over the [n] complete days up to [today] (see
/// [lastFullDay]), over the days that have a reading; null when none has.
HealthAverage? healthAverage(Iterable<HealthDay> days, HealthMetric metric, DateTime today, int n) {
  final last = lastFullDay(metric, today);
  final from = DateTime(last.year, last.month, last.day - (n - 1));
  var sum = 0, count = 0;
  for (final d in days) {
    if (d.day.isBefore(from) || d.day.isAfter(last)) continue;
    final v = d.valueOf(metric);
    if (v == null) continue;
    sum += v;
    count++;
  }
  return count == 0 ? null : HealthAverage(sum / count, count);
}

/// The day with the most of [metric] from [from] to [to], both included.
HealthDay? healthBest(Iterable<HealthDay> days, HealthMetric metric, {required DateTime from, required DateTime to}) {
  HealthDay? best;
  for (final d in days) {
    if (d.day.isBefore(dayOf(from)) || d.day.isAfter(dayOf(to))) continue;
    final v = d.valueOf(metric);
    if (v != null && (best == null || v > best.valueOf(metric)!)) best = d;
  }
  return best;
}

/// How many of the days from [from] to [to] met [goal], out of those read.
({int met, int read}) healthGoalDays(
  Iterable<HealthDay> days,
  HealthMetric metric,
  int goal, {
  required DateTime from,
  required DateTime to,
}) {
  var met = 0, read = 0;
  for (final d in days) {
    if (d.day.isBefore(dayOf(from)) || d.day.isAfter(dayOf(to))) continue;
    final v = d.valueOf(metric);
    if (v == null) continue;
    read++;
    if (v >= goal) met++;
  }
  return (met: met, read: read);
}

/// Minutes from 6 PM the evening before to [t]: 6 PM is 0, midnight 360 and
/// 6 AM 720. Bedtimes and wake-ups don't wrap around midnight on this scale.
int minutesFromEvening(DateTime t) => ((t.hour * 60 + t.minute) - 18 * 60) % 1440;

/// How steady bedtimes are.
enum BedtimeSteadiness {
  steady('Steady'),
  fair('Fairly steady'),
  irregular('Irregular');

  const BedtimeSteadiness(this.label);
  final String label;
}

/// When you usually go to bed and wake up, and how much your bedtime moves.
class SleepRhythm {
  const SleepRhythm({required this.bedMin, required this.wakeMin, required this.spreadMin, required this.nights});

  /// The usual bedtime and wake-up, in minutes since midnight.
  final int bedMin;
  final int wakeMin;

  /// How far bedtimes stray from the usual one, in minutes (the standard
  /// deviation).
  final int spreadMin;
  final int nights;

  /// Within half an hour is steady; within an hour, fairly steady.
  BedtimeSteadiness get steadiness => spreadMin <= 30
      ? BedtimeSteadiness.steady
      : spreadMin <= 60
          ? BedtimeSteadiness.fair
          : BedtimeSteadiness.irregular;
}

/// Bedtime and wake-up over the [n] nights up to [today]; null with fewer
/// than [minNights] known sleep windows.
SleepRhythm? sleepRhythm(Iterable<HealthDay> days, DateTime today, int n, {int minNights = 3}) {
  final last = dayOf(today);
  final from = DateTime(last.year, last.month, last.day - (n - 1));
  final beds = <int>[], wakes = <int>[];
  for (final d in days) {
    if (d.day.isBefore(from) || d.day.isAfter(last) || !d.hasWindow) continue;
    beds.add(minutesFromEvening(d.sleepStart!));
    wakes.add(minutesFromEvening(d.sleepEnd!));
  }
  if (beds.length < minNights) return null;
  double mean(List<int> xs) => xs.fold(0, (s, x) => s + x) / xs.length;
  final bed = mean(beds);
  final spread = math.sqrt(beds.fold<double>(0, (s, x) => s + (x - bed) * (x - bed)) / beds.length);
  return SleepRhythm(
    bedMin: (bed.round() + 18 * 60) % 1440,
    wakeMin: (mean(wakes).round() + 18 * 60) % 1440,
    spreadMin: spread.round(),
    nights: beds.length,
  );
}

/// A sleep as Health Connect holds it: when it started and ended, and the
/// minutes asleep (awake time left out where it was recorded).
class SleepSession {
  const SleepSession({required this.start, required this.end, required this.asleepMin, this.id = ''});

  final DateTime start;
  final DateTime end;
  final int asleepMin;

  /// The Health Connect record it came from.
  final String id;

  @override
  String toString() => 'SleepSession($start – $end, $asleepMin min)';
}

/// The day a sleep counts for: the day it ended, so last night belongs to
/// today. A sleep ending at 6 PM or later counts for the next day, where the
/// night that follows it outweighs it.
DateTime sleepDayOf(DateTime end) => dayOf(end.add(const Duration(hours: 6)));

/// Two sleeps this close together make one broken night.
const nightGap = Duration(minutes: 90);

/// The main sleep for each day (see [sleepDayOf]), by day key: the longest,
/// joined by sleeps within [nightGap] of it (a night broken by waking up).
/// Sleeps that overlap it, such as the same night from another app, are left
/// out rather than counted twice; naps stay out too.
Map<String, SleepSession> nightsByDay(Iterable<SleepSession> sessions) {
  final byDay = <String, List<SleepSession>>{};
  for (final s in sessions) {
    if (!s.end.isAfter(s.start) || s.asleepMin <= 0) continue;
    (byDay[dateKey(sleepDayOf(s.end))] ??= []).add(s);
  }
  return {for (final e in byDay.entries) e.key: mainSleep(e.value)};
}

/// The main sleep among [sessions] of one day (see [nightsByDay]).
SleepSession mainSleep(List<SleepSession> sessions) {
  final rest = [...sessions]..sort((a, b) {
      final c = b.asleepMin.compareTo(a.asleepMin);
      return c != 0 ? c : b.end.difference(b.start).compareTo(a.end.difference(a.start));
    });
  var night = rest.removeAt(0);
  var grew = true;
  while (grew && rest.isNotEmpty) {
    grew = false;
    for (final s in [...rest]) {
      final overlaps = s.start.isBefore(night.end) && s.end.isAfter(night.start);
      if (!overlaps) {
        final gap = s.start.isBefore(night.start) ? night.start.difference(s.end) : s.start.difference(night.end);
        if (gap > nightGap) continue;
        night = SleepSession(
          start: s.start.isBefore(night.start) ? s.start : night.start,
          end: s.end.isAfter(night.end) ? s.end : night.end,
          asleepMin: night.asleepMin + s.asleepMin,
          id: night.id,
        );
        grew = true;
      }
      rest.remove(s);
    }
  }
  return night;
}

/// When something was read, as a short phrase: "just now", "4 min ago",
/// "at 9:40 AM", "yesterday at 9:40 PM", "on Tue 22 Dec".
String readAgo(DateTime at, DateTime now) {
  final gap = now.difference(at);
  if (gap.inMinutes < 1) return 'just now';
  if (gap.inMinutes < 60) return '${gap.inMinutes} min ago';
  final days = (dayOf(now).difference(dayOf(at)).inHours / 24).round();
  if (days <= 0) return 'at ${fmtTime(at)}';
  if (days == 1) return 'yesterday at ${fmtTime(at)}';
  return 'on ${fmtShortDate(at)}';
}
