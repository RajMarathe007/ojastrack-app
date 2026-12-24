import 'dart:math' as math;

import '../data/db/database.dart';
import 'schedule_types.dart';

/// The part of the day to drink in: from waking up until two hours before
/// bed, so big drinks don't wake you at night. Minutes may pass 1440 when
/// bedtime is after midnight.
class DrinkWindow {
  const DrinkWindow(this.startMin, this.endMin);

  factory DrinkWindow.fromRhythm({required int wakeMin, required int sleepMin}) {
    final bed = sleepMin <= wakeMin ? sleepMin + 1440 : sleepMin;
    return DrinkWindow(wakeMin, math.max(wakeMin + 6 * 60, bed - 120));
  }

  /// 6 AM to 10 PM, before a profile exists.
  static const standard = DrinkWindow(360, 1320);

  final int startMin;
  final int endMin;

  int get length => endMin - startMin;

  /// Puts a clock minute (0–1439) on the window's timeline.
  int place(int minuteOfDay) =>
      minuteOfDay < startMin && minuteOfDay + 1440 <= endMin ? minuteOfDay + 1440 : minuteOfDay;

  /// How far through the window [minuteOfDay] is, from 0 to 1.
  double progressAt(int minuteOfDay) => ((place(minuteOfDay) - startMin) / length).clamp(0.0, 1.0);
}

/// How much you'd have had by now on an even pace.
int expectedBy(int minuteOfDay, int targetMl, DrinkWindow window) =>
    (targetMl * window.progressAt(minuteOfDay)).round();

enum PaceState { reached, ahead, onPace, behind }

class Pace {
  const Pace(this.state, this.expectedMl, this.deltaMl);

  final PaceState state;
  final int expectedMl;

  /// Positive when ahead, negative when behind.
  final int deltaMl;
}

/// Ahead or behind by more than [toleranceMl] counts; anything closer is on pace.
Pace paceAt(int minuteOfDay, int consumedMl, int targetMl, DrinkWindow window, {int toleranceMl = 250}) {
  final expected = expectedBy(minuteOfDay, targetMl, window);
  final delta = consumedMl - expected;
  final state = consumedMl >= targetMl
      ? PaceState.reached
      : delta > toleranceMl
          ? PaceState.ahead
          : delta < -toleranceMl
              ? PaceState.behind
              : PaceState.onPace;
  return Pace(state, expected, delta);
}

/// When a sip of [sipMl] is next due to stay on pace: now if you are already
/// that far behind, later in the window otherwise, or null once the target is
/// met or the window is over. The answer is a clock minute (0–1439).
int? nextSipAt(int minuteOfDay, int consumedMl, int targetMl, DrinkWindow window, int sipMl) {
  if (consumedMl >= targetMl) return null;
  final now = window.place(minuteOfDay);
  if (now >= window.endMin) return null;
  final need = math.min(consumedMl + sipMl, targetMl);
  // Minute at which the even-pace line reaches what you'll have after the sip.
  final due = window.startMin + (need / targetMl * window.length).ceil();
  return math.max(now, due) % 1440;
}

/// Total ml per day key.
Map<String, int> totalsByDay(Iterable<WaterLogRow> logs) {
  final out = <String, int>{};
  for (final l in logs) {
    if (l.deletedAt == null) out[l.day] = (out[l.day] ?? 0) + l.ml;
  }
  return out;
}

const defaultAmounts = [150, 250, 500, 750];

/// The amounts you log most in the last 30 days (ties go to the most recent),
/// topped up with sensible defaults, smallest first.
List<int> learnedAmounts(Iterable<WaterLogRow> logs, DateTime now, {int count = 4}) {
  final since = now.subtract(const Duration(days: 30));
  final uses = <int, int>{};
  final last = <int, DateTime>{};
  for (final l in logs) {
    if (l.deletedAt != null || l.loggedAt.isBefore(since)) continue;
    uses[l.ml] = (uses[l.ml] ?? 0) + 1;
    final seen = last[l.ml];
    if (seen == null || l.loggedAt.isAfter(seen)) last[l.ml] = l.loggedAt;
  }
  final ranked = uses.keys.toList()
    ..sort((a, b) {
      final byUse = uses[b]!.compareTo(uses[a]!);
      return byUse != 0 ? byUse : last[b]!.compareTo(last[a]!);
    });
  final picked = ranked.take(count).toList();
  for (final d in defaultAmounts) {
    if (picked.length >= count) break;
    if (!picked.contains(d)) picked.add(d);
  }
  return picked..sort();
}

/// The single amount you log most often (for one-tap actions).
int usualAmount(Iterable<WaterLogRow> logs, DateTime now) {
  final since = now.subtract(const Duration(days: 30));
  final uses = <int, int>{};
  for (final l in logs) {
    if (l.deletedAt == null && !l.loggedAt.isBefore(since)) uses[l.ml] = (uses[l.ml] ?? 0) + 1;
  }
  if (uses.isEmpty) return 250;
  return uses.entries.reduce((a, b) => b.value > a.value || (b.value == a.value && b.key < a.key) ? b : a).key;
}

/// Consecutive days the water target was met, counting back from today.
/// Today only adds to the streak once it is met; it never breaks it.
int hydrationStreak({
  required DateTime today,
  required Map<String, int> totals,
  required int Function(DateTime day) targetFor,
  int maxDays = 365,
}) {
  var streak = 0;
  for (var i = 0; i < maxDays; i++) {
    final day = DateTime(today.year, today.month, today.day - i);
    final hit = (totals[dateKey(day)] ?? 0) >= targetFor(day);
    if (hit) {
      streak++;
    } else if (i > 0) {
      break;
    }
  }
  return streak;
}

/// Totals over a set of days.
class HydrationSummary {
  const HydrationSummary({
    required this.days,
    required this.loggedDays,
    required this.hitDays,
    required this.totalMl,
    required this.bestDay,
    required this.bestMl,
  });

  /// Days counted (up to and including today).
  final int days;

  /// Days with at least one log.
  final int loggedDays;
  final int hitDays;
  final int totalMl;
  final DateTime? bestDay;
  final int bestMl;

  /// Average per day, over all counted days.
  int get averageMl => days == 0 ? 0 : (totalMl / days).round();
}

HydrationSummary summarize(
  List<DateTime> days,
  Map<String, int> totals,
  int Function(DateTime day) targetFor,
) {
  var logged = 0, hit = 0, total = 0, best = 0;
  DateTime? bestDay;
  for (final d in days) {
    final ml = totals[dateKey(d)] ?? 0;
    if (ml > 0) logged++;
    if (ml > 0 && ml >= targetFor(d)) hit++;
    total += ml;
    if (ml > best) {
      best = ml;
      bestDay = d;
    }
  }
  return HydrationSummary(
    days: days.length,
    loggedDays: logged,
    hitDays: hit,
    totalMl: total,
    bestDay: bestDay,
    bestMl: best,
  );
}

/// What a drink of [ml] most looks like, for labels and icons. From 300 ml
/// it is a mug, as the built-in Mug is.
String containerName(int ml) => switch (ml) {
      <= 120 => 'Sip',
      <= 200 => 'Small glass',
      < 300 => 'Glass',
      <= 400 => 'Mug',
      <= 600 => 'Small bottle',
      <= 800 => 'Sports bottle',
      _ => 'Bottle',
    };
