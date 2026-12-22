/// Weigh-ins turned into what is worth seeing: one reading a day, a smoothed
/// trend through the daily ups and downs, the weekly pace and how that pace
/// sits with your goal. Pure functions, so they are easy to test.
library;

import 'dart:math' as math;

import '../data/db/database.dart';
import 'body_types.dart';
import 'profile_enums.dart';
import 'schedule_types.dart';

/// How much of each new reading the trend takes in, per day.
const trendSmoothing = 0.1;

/// Whole days since 1970 for [d]'s calendar date. Free of daylight-saving
/// shifts, so gaps between days are exact.
int dayNumber(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

/// Days from [a]'s date to [b]'s date (negative when [b] is earlier).
int daysBetween(DateTime a, DateTime b) => dayNumber(b) - dayNumber(a);

/// [kg] rounded to 0.1, the precision weights are shown and kept in.
double roundKg(double kg) => (kg * 10).round() / 10;

/// The reading a day counts with: the latest that day, and a typed weigh-in
/// wins over one read from Samsung Health.
class DayWeight {
  const DayWeight({required this.day, required this.log});

  /// Midnight of the day.
  final DateTime day;
  final BodyLogRow log;

  double get weightKg => log.weightKg;

  bool get fromHealth => log.source == BodySource.health;
}

/// The trend on a day you weighed in.
class TrendPoint {
  const TrendPoint(this.day, this.weightKg, this.trendKg);

  final DateTime day;

  /// That day's reading.
  final double weightKg;

  /// The smoothed weight once that reading is taken in.
  final double trendKg;
}

/// One reading per day, oldest first (see [DayWeight]). Deleted rows are
/// left out.
List<DayWeight> dailyWeights(Iterable<BodyLogRow> logs) {
  final byDay = <String, List<BodyLogRow>>{};
  for (final l in logs) {
    if (l.deletedAt != null) continue;
    (byDay[l.day] ??= []).add(l);
  }
  final out = <DayWeight>[];
  for (final e in byDay.entries) {
    final typed = [for (final l in e.value) if (l.source != BodySource.health) l];
    final pool = typed.isEmpty ? e.value : typed;
    final pick = pool.reduce((a, b) {
      final c = a.loggedAt.compareTo(b.loggedAt);
      if (c != 0) return c > 0 ? a : b;
      return a.createdAt.isAfter(b.createdAt) ? a : b;
    });
    out.add(DayWeight(day: parseDateKey(e.key), log: pick));
  }
  out.sort((a, b) => a.day.compareTo(b.day));
  return out;
}

/// The smoothed weight on each weigh-in day: it starts at the first reading
/// and then moves [smoothing] of the way to each new one. Missed days count
/// too, so after a gap of d days a reading moves it 1 - (1 - smoothing)^d of
/// the way: a week away lets a new reading count for about half.
List<TrendPoint> weightTrend(List<DayWeight> days, {double smoothing = trendSmoothing}) {
  final out = <TrendPoint>[];
  double? trend;
  int? last;
  for (final d in days) {
    final n = dayNumber(d.day);
    final w = d.weightKg;
    if (trend == null || last == null) {
      trend = w;
    } else {
      final gap = math.max(1, n - last);
      final keep = math.pow(1 - smoothing, gap).toDouble();
      trend = trend + (1 - keep) * (w - trend);
    }
    last = n;
    out.add(TrendPoint(d.day, w, trend));
  }
  return out;
}

/// The trend as it stood on [day]: from the last weigh-in on or before it.
double? trendOn(List<TrendPoint> trend, DateTime day) {
  final n = dayNumber(day);
  TrendPoint? found;
  for (final p in trend) {
    if (dayNumber(p.day) > n) break;
    found = p;
  }
  return found?.trendKg;
}

/// Kilograms a week, from a straight line fitted (least squares) through the
/// trend over the [window] days ending [today]. Null until there are at least
/// two weigh-ins in that time, at least a week apart.
double? weeklyRate(List<TrendPoint> trend, DateTime today, {int window = 21}) {
  final end = dayNumber(today);
  final points = [
    for (final p in trend)
      if (dayNumber(p.day) > end - window && dayNumber(p.day) <= end) p,
  ];
  if (points.length < 2) return null;
  final x0 = dayNumber(points.first.day);
  if (dayNumber(points.last.day) - x0 < 7) return null;
  var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0;
  for (final p in points) {
    final x = (dayNumber(p.day) - x0).toDouble();
    sx += x;
    sy += p.trendKg;
    sxx += x * x;
    sxy += x * p.trendKg;
  }
  final n = points.length;
  final den = n * sxx - sx * sx;
  if (den == 0) return null;
  return (n * sxy - sx * sy) / den * 7;
}

/// How far the trend moved in the [days] before [today]. Null without a
/// weigh-in since then, or without one from around then to compare with
/// (no more than [days] earlier still).
double? trendChange(List<TrendPoint> trend, DateTime today, int days) {
  if (trend.isEmpty) return null;
  final from = dayNumber(today) - days;
  TrendPoint? base;
  for (final p in trend) {
    if (dayNumber(p.day) > from) break;
    base = p;
  }
  if (base == null || dayNumber(base.day) < from - days) return null;
  final last = trend.last;
  if (dayNumber(last.day) <= from) return null;
  return last.trendKg - base.trendKg;
}

/// Body mass index from [weightKg] and [heightCm], or null without a height.
double? bodyMassIndex(double weightKg, double? heightCm) {
  if (heightCm == null || heightCm <= 0) return null;
  final m = heightCm / 100;
  return weightKg / (m * m);
}

/// The lowest and highest daily readings from [from] to [to], or null when
/// there are none.
({DayWeight low, DayWeight high})? lowHigh(List<DayWeight> days, DateTime from, DateTime to) {
  final a = dayNumber(from), b = dayNumber(to);
  DayWeight? low, high;
  for (final d in days) {
    final n = dayNumber(d.day);
    if (n < a || n > b) continue;
    if (low == null || d.weightKg < low.weightKg) low = d;
    if (high == null || d.weightKg > high.weightKg) high = d;
  }
  return low == null || high == null ? null : (low: low, high: high);
}

/// Whether Today should offer a weigh-in: nothing logged today yet, and you
/// usually weigh in (on two or more of the last seven days) or it has been
/// a week or more since the last one. Never before your first weigh-in.
bool shouldNudgeWeighIn(Iterable<BodyLogRow> logs, DateTime now) {
  final today = dayNumber(now);
  final days = <int>{
    for (final l in logs)
      if (l.deletedAt == null) dayNumber(parseDateKey(l.day)),
  };
  final past = days.where((d) => d <= today);
  if (past.isEmpty || days.contains(today)) return false;
  final recent = past.where((d) => d >= today - 7).length;
  if (recent >= 2) return true;
  return today - past.reduce(math.max) >= 7;
}

/// The time of day you usually weigh in (minutes since midnight): the middle
/// of your last ten typed weigh-ins, or null with fewer than three.
int? usualWeighInMinute(Iterable<BodyLogRow> logs) {
  final typed = [
    for (final l in logs)
      if (l.deletedAt == null && l.source != BodySource.health) l,
  ]..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
  final recent = typed.length > 10 ? typed.sublist(typed.length - 10) : typed;
  if (recent.length < 3) return null;
  final minutes = [for (final l in recent) l.loggedAt.hour * 60 + l.loggedAt.minute]..sort();
  return minutes[minutes.length ~/ 2];
}

/// How much history the weight chart shows.
enum BodyRange {
  month('1M', 'last 30 days', 30),
  quarter('3M', 'last 3 months', 91),
  year('1Y', 'last year', 365),
  all('All', 'all time', null);

  const BodyRange(this.label, this.noun, this.days);

  final String label;

  /// "last 30 days", for headings.
  final String noun;

  /// Days shown, ending today; null shows everything.
  final int? days;

  /// The first day shown, ending [today]. "All" starts at [first] (your first
  /// weigh-in) but always shows at least a month.
  DateTime startFor(DateTime today, DateTime? first) {
    final monthStart = DateTime(today.year, today.month, today.day - 29);
    final n = days;
    if (n != null) return DateTime(today.year, today.month, today.day - (n - 1));
    if (first == null || first.isAfter(monthStart)) return monthStart;
    return DateTime(first.year, first.month, first.day);
  }
}

/// How your weight is moving against your goal.
enum PaceKind {
  /// Not enough weigh-ins in the last three weeks to tell.
  unknown,

  /// The way your goal wants, at a pace you can keep.
  onTrack,

  /// The right way, faster than planned.
  faster,

  /// The right way, slower than planned.
  slower,

  /// Barely moving.
  steady,

  /// The other way from your goal.
  away,
}

/// A short title and one calm line about your pace.
class BodyStatus {
  const BodyStatus(this.kind, this.title, this.line);

  final PaceKind kind;
  final String title;
  final String line;
}

/// [rate] (kg a week) as words: "0.4", or "0.06" when it is that small.
String fmtRate(double rate) {
  final r = rate.abs();
  return r < 0.095 ? r.toStringAsFixed(2) : r.toStringAsFixed(1);
}

/// How [rate] (kg a week, from [weeklyRate]) sits with [goal] for someone of
/// [weightKg]:
///  - lose fat: on track at 0.25 to 1 % of body weight a week; faster says
///    so; under 0.1 kg a week is holding steady;
///  - maintain: steady within 0.25 kg a week either way;
///  - build muscle: on track at 0.1 to 0.5 % a week.
BodyStatus bodyStatus(Goal goal, double? rate, double weightKg) {
  if (rate == null) {
    return const BodyStatus(PaceKind.unknown, 'Finding your pace',
        'Weigh in on a few days across a week or two to see it.');
  }
  final pct = rate / weightKg * 100;
  final r = fmtRate(rate);
  switch (goal) {
    case Goal.loseFat:
      if (pct <= -1.0) {
        return BodyStatus(PaceKind.faster, 'Faster than planned',
            'Down $r kg a week. Easing off a little keeps your muscle.');
      }
      if (pct <= -0.25) {
        return BodyStatus(PaceKind.onTrack, 'On track', 'Down $r kg a week, a pace you can keep.');
      }
      if (rate <= -0.1) {
        return BodyStatus(PaceKind.slower, 'Losing slowly', 'Down $r kg a week. Slow still adds up.');
      }
      if (rate < 0.1) {
        return const BodyStatus(PaceKind.steady, 'Holding steady', 'Your trend has barely moved lately.');
      }
      return BodyStatus(PaceKind.away, 'Trending up', 'Up $r kg a week. A few weeks tell more than one.');
    case Goal.maintain:
      if (rate.abs() <= 0.25) {
        return BodyStatus(
          PaceKind.onTrack,
          'Holding steady',
          rate.abs() < 0.05
              ? 'Level over the last three weeks.'
              : '${rate < 0 ? 'Down' : 'Up'} $r kg a week, close to level.',
        );
      }
      return rate < 0
          ? BodyStatus(PaceKind.away, 'Drifting down', 'Down $r kg a week. A little more food levels it out.')
          : BodyStatus(PaceKind.away, 'Drifting up', 'Up $r kg a week. A little less food levels it out.');
    case Goal.buildMuscle:
      if (pct >= 0.5) {
        return BodyStatus(PaceKind.faster, 'Faster than planned', 'Up $r kg a week. A slower gain stays leaner.');
      }
      if (pct >= 0.1) {
        return BodyStatus(PaceKind.onTrack, 'On track', 'Up $r kg a week, a lean pace.');
      }
      if (rate >= 0.1) {
        return BodyStatus(PaceKind.slower, 'Gaining slowly', 'Up $r kg a week. A little more food speeds it up.');
      }
      if (rate > -0.1) {
        return const BodyStatus(PaceKind.steady, 'Holding steady',
            'Your trend has barely moved. A little more food tips it up.');
      }
      return BodyStatus(PaceKind.away, 'Trending down', 'Down $r kg a week. Eating a bit more helps you build.');
  }
}

/// "72.4 kg".
String fmtKg(double kg) => '${kg.toStringAsFixed(1)} kg';

/// A signed change with a true minus sign: "−0.4 kg", "+0.2 kg", "0.0 kg"
/// (or in [unit]: "−1.5 cm", "+0.4%").
String fmtKgChange(double kg, {String unit = 'kg', int decimals = 1}) {
  final text = kg.abs().toStringAsFixed(decimals);
  final zero = double.parse(text) == 0;
  final suffix = unit.isEmpty ? '' : (unit == '%' ? '%' : ' $unit');
  return '${zero ? '' : (kg < 0 ? '−' : '+')}$text$suffix';
}

/// Progress photos taken on one day.
class PhotoDay {
  const PhotoDay(this.day, this.photos);

  final DateTime day;

  /// Front, side, back, then others; earlier first within a pose.
  final List<PhotoRow> photos;
}

int _poseOrder(PhotoRow p) => p.pose?.index ?? BodyPose.values.length;

/// Progress photos by day, newest day first; only [pose] when given.
List<PhotoDay> photosByDay(Iterable<PhotoRow> photos, {BodyPose? pose}) {
  final byDay = <String, List<PhotoRow>>{};
  for (final p in photos) {
    if (p.deletedAt != null || (pose != null && p.pose != pose)) continue;
    (byDay[p.day] ??= []).add(p);
  }
  final out = [
    for (final e in byDay.entries)
      PhotoDay(
        parseDateKey(e.key),
        e.value
          ..sort((a, b) {
            final c = _poseOrder(a).compareTo(_poseOrder(b));
            return c != 0 ? c : a.takenAt.compareTo(b.takenAt);
          }),
      ),
  ]..sort((a, b) => b.day.compareTo(a.day));
  return out;
}

/// The [pose] photos you can compare: one per day (the latest that day),
/// oldest first.
List<PhotoRow> poseTimeline(Iterable<PhotoRow> photos, BodyPose pose) {
  final byDay = <String, PhotoRow>{};
  for (final p in photos) {
    if (p.deletedAt != null || p.pose != pose) continue;
    final had = byDay[p.day];
    if (had == null || p.takenAt.isAfter(had.takenAt)) byDay[p.day] = p;
  }
  return byDay.values.toList()..sort((a, b) => a.takenAt.compareTo(b.takenAt));
}
