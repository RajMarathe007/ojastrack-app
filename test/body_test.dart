import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/body.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/body/body_charts.dart';

var _seq = 0;

/// A weigh-in row as the database would hand it back.
BodyLogRow weighIn(
  DateTime at,
  double kg, {
  String source = BodySource.manual,
  DateTime? created,
  DateTime? deletedAt,
  double? waistCm,
  double? bodyFatPct,
}) {
  _seq++;
  return BodyLogRow(
    id: 'w$_seq',
    createdAt: created ?? at,
    updatedAt: created ?? at,
    deletedAt: deletedAt,
    day: dateKey(at),
    loggedAt: at,
    weightKg: kg,
    waistCm: waistCm,
    bodyFatPct: bodyFatPct,
    source: source,
  );
}

PhotoRow photo(DateTime at, BodyPose? pose, {DateTime? deletedAt}) {
  _seq++;
  return PhotoRow(
    id: 'p$_seq',
    createdAt: at,
    updatedAt: at,
    deletedAt: deletedAt,
    kind: PhotoKind.progress,
    day: dateKey(at),
    takenAt: at,
    pose: pose,
  );
}

/// [n] days after 1 December 2026, at [hour].
DateTime d(int n, [int hour = 7, int minute = 0]) => DateTime(2026, 12, 1 + n, hour, minute);

List<DayWeight> daily(List<double> kgs, {int every = 1}) =>
    dailyWeights([for (var i = 0; i < kgs.length; i++) weighIn(d(i * every), kgs[i])]);

void main() {
  group('one reading a day', () {
    test('the latest reading of the day counts', () {
      final days = dailyWeights([weighIn(d(0, 7), 72.0), weighIn(d(0, 21), 73.0), weighIn(d(1), 72.2)]);
      expect(days.map((x) => x.weightKg), [73.0, 72.2]);
      expect(days.first.day, DateTime(2026, 12, 1));
    });

    test('a typed weigh-in beats a later one from Samsung Health', () {
      final days = dailyWeights([
        weighIn(d(0, 7), 72.0),
        weighIn(d(0, 9), 71.4, source: BodySource.health),
      ]);
      expect(days.single.weightKg, 72.0);
      expect(days.single.fromHealth, isFalse);
    });

    test('Samsung Health counts on days with nothing typed', () {
      final days = dailyWeights([
        weighIn(d(0, 6), 72.6, source: BodySource.health),
        weighIn(d(0, 8), 72.3, source: BodySource.health),
      ]);
      expect(days.single.weightKg, 72.3);
      expect(days.single.fromHealth, isTrue);
    });

    test('deleted rows are left out and days come oldest first', () {
      final days = dailyWeights([
        weighIn(d(3), 71.0),
        weighIn(d(1), 72.0),
        weighIn(d(2), 99.0, deletedAt: d(2, 8)),
      ]);
      expect(days.map((x) => x.day.day), [2, 4]);
    });

    test('readings at the same minute go to the one kept last', () {
      final days = dailyWeights([
        weighIn(d(0), 72.0, created: d(0, 8)),
        weighIn(d(0), 72.4, created: d(0, 9)),
      ]);
      expect(days.single.weightKg, 72.4);
    });
  });

  group('trend', () {
    test('is empty without weigh-ins and starts at the first reading', () {
      expect(weightTrend(const []), isEmpty);
      final t = weightTrend(daily([80.0]));
      expect(t.single.trendKg, 80.0);
      expect(t.single.weightKg, 80.0);
    });

    test('moves a tenth of the way each day', () {
      final t = weightTrend(daily([80.0, 81.0, 81.0]));
      expect(t[1].trendKg, closeTo(80.1, 1e-9));
      expect(t[2].trendKg, closeTo(80.19, 1e-9));
    });

    test('a gap lets the next reading count for the days missed', () {
      final gap = weightTrend(daily([80.0, 81.0], every: 7));
      expect(gap.last.trendKg, closeTo(80 + (1 - math.pow(0.9, 7)), 1e-9));

      // Seven daily readings of 81 land in the same place as one after a week.
      final everyDay = weightTrend(daily([80.0, 81, 81, 81, 81, 81, 81, 81]));
      expect(everyDay.last.trendKg, closeTo(gap.last.trendKg, 1e-9));
    });

    test('stays put on a plateau and smooths daily swings', () {
      final flat = weightTrend(daily(List.filled(30, 75.0)));
      expect(flat.every((p) => p.trendKg == 75.0), isTrue);

      final swings = weightTrend(daily([for (var i = 0; i < 60; i++) i.isEven ? 79.0 : 81.0]));
      expect(swings.last.trendKg, closeTo(80, 0.1));
    });

    test('trendOn reads the trend as it stood on a day', () {
      final t = weightTrend(daily([80.0, 79.0], every: 4));
      expect(trendOn(t, d(-1)), isNull);
      expect(trendOn(t, d(2)), 80.0);
      expect(trendOn(t, d(4)), t.last.trendKg);
      expect(trendOn(t, d(9)), t.last.trendKg);
    });
  });

  group('weekly rate', () {
    List<TrendPoint> line(int from, int to, double perWeek) => [
          for (var i = from; i <= to; i++) TrendPoint(d(i), 80, 80 + perWeek / 7 * i),
        ];

    test('needs two weigh-ins at least a week apart', () {
      expect(weeklyRate(const [], d(20)), isNull);
      expect(weeklyRate([TrendPoint(d(20), 80, 80)], d(20)), isNull);
      expect(weeklyRate([TrendPoint(d(14), 80, 80), TrendPoint(d(20), 79, 79.9)], d(20)), isNull);
      expect(weeklyRate([TrendPoint(d(13), 80, 80), TrendPoint(d(20), 79, 79.9)], d(20)), closeTo(-0.1, 1e-9));
    });

    test('fits a straight line through the trend', () {
      expect(weeklyRate(line(0, 30, -0.5), d(30)), closeTo(-0.5, 1e-9));
      expect(weeklyRate(line(0, 30, 0.25), d(30)), closeTo(0.25, 1e-9));
    });

    test('only looks at the last three weeks', () {
      final points = [
        TrendPoint(d(0), 90, 90),
        for (var i = 10; i <= 30; i++) TrendPoint(d(i), 80, 80),
      ];
      expect(weeklyRate(points, d(30)), closeTo(0, 1e-9));
      // Nothing in the last three weeks: no pace to show.
      expect(weeklyRate(line(0, 5, -0.5), d(40)), isNull);
    });

    test('follows steadily falling weigh-ins once the trend catches up', () {
      final t = weightTrend(daily([for (var i = 0; i < 60; i++) 85 - 0.5 / 7 * i]));
      expect(weeklyRate(t, d(59)), closeTo(-0.5, 0.05));
    });
  });

  test('change over 7, 30 and 90 days needs a reading from around then', () {
    final t = weightTrend(daily([for (var i = 0; i <= 40; i++) 80 - 0.1 * i]));
    final c7 = trendChange(t, d(40), 7)!;
    expect(c7, closeTo(t.last.trendKg - t[33].trendKg, 1e-9));
    expect(c7, lessThan(0));
    expect(trendChange(t, d(40), 30), closeTo(t.last.trendKg - t[10].trendKg, 1e-9));
    expect(trendChange(t, d(40), 90), isNull); // started 40 days ago
    expect(trendChange(const [], d(40), 7), isNull);

    // Nothing since a week ago: nothing to say about the last week.
    final old = weightTrend(daily([80.0, 79.5]));
    expect(trendChange(old, d(20), 7), isNull);
    // The closest earlier reading is too old to compare with.
    final sparse = weightTrend(dailyWeights([weighIn(d(0), 80), weighIn(d(30), 79)]));
    expect(trendChange(sparse, d(30), 7), isNull);
  });

  group('status against your goal', () {
    test('without a pace yet', () {
      final s = bodyStatus(Goal.loseFat, null, 80);
      expect(s.kind, PaceKind.unknown);
      expect(s.title, 'Finding your pace');
    });

    test('losing fat: 0.25 to 1% of body weight a week is on track', () {
      expect(bodyStatus(Goal.loseFat, -0.4, 80).kind, PaceKind.onTrack);
      expect(bodyStatus(Goal.loseFat, -0.4, 80).line, 'Down 0.4 kg a week, a pace you can keep.');
      expect(bodyStatus(Goal.loseFat, -1.0, 80).kind, PaceKind.faster);
      expect(bodyStatus(Goal.loseFat, -1.0, 80).title, 'Faster than planned');
      expect(bodyStatus(Goal.loseFat, -0.15, 80).kind, PaceKind.slower);
      expect(bodyStatus(Goal.loseFat, -0.05, 80).title, 'Holding steady');
      expect(bodyStatus(Goal.loseFat, 0.05, 80).kind, PaceKind.steady);
      expect(bodyStatus(Goal.loseFat, 0.3, 80).kind, PaceKind.away);
      // The same pace is quicker for a lighter body.
      expect(bodyStatus(Goal.loseFat, -0.7, 60).kind, PaceKind.faster);
    });

    test('maintaining: within 0.25 kg a week either way is steady', () {
      final level = bodyStatus(Goal.maintain, 0.02, 80);
      expect(level.kind, PaceKind.onTrack);
      expect(level.title, 'Holding steady');
      expect(level.line, 'Level over the last three weeks.');
      expect(bodyStatus(Goal.maintain, -0.2, 80).line, 'Down 0.2 kg a week, close to level.');
      expect(bodyStatus(Goal.maintain, -0.4, 80).title, 'Drifting down');
      expect(bodyStatus(Goal.maintain, 0.4, 80).title, 'Drifting up');
      expect(bodyStatus(Goal.maintain, 0.4, 80).kind, PaceKind.away);
    });

    test('building muscle: 0.1 to 0.5% a week is on track', () {
      expect(bodyStatus(Goal.buildMuscle, 0.2, 80).kind, PaceKind.onTrack);
      expect(bodyStatus(Goal.buildMuscle, 0.2, 80).line, 'Up 0.2 kg a week, a lean pace.');
      expect(bodyStatus(Goal.buildMuscle, 0.5, 80).kind, PaceKind.faster);
      expect(bodyStatus(Goal.buildMuscle, 0.05, 80).kind, PaceKind.steady);
      expect(bodyStatus(Goal.buildMuscle, 0.12, 150).kind, PaceKind.slower);
      expect(bodyStatus(Goal.buildMuscle, -0.3, 80).title, 'Trending down');
    });

    test('lines stay calm: no exclamation marks or judging words', () {
      for (final goal in Goal.values) {
        for (var r = -2.0; r <= 2.0; r += 0.05) {
          final s = bodyStatus(goal, r, 75);
          final text = '${s.title} ${s.line}'.toLowerCase();
          expect(text, isNot(contains('!')));
          for (final word in ['bad', 'fail', 'overweight', 'obese', 'must']) {
            expect(text, isNot(contains(word)), reason: text);
          }
        }
      }
    });

    test('small paces keep two decimals', () {
      expect(fmtRate(-0.06), '0.06');
      expect(fmtRate(0.44), '0.4');
      expect(bodyStatus(Goal.maintain, 0.06, 80).line, 'Up 0.06 kg a week, close to level.');
    });
  });

  test('BMI needs a height', () {
    expect(bodyMassIndex(72, 180), closeTo(22.2, 0.05));
    expect(bodyMassIndex(72, null), isNull);
    expect(bodyMassIndex(72, 0), isNull);
  });

  test('lowest and highest in a range', () {
    final days = daily([80.0, 79.2, 81.4, 80.6, 78.9]);
    final r = lowHigh(days, d(1), d(3))!;
    expect(r.low.weightKg, 79.2);
    expect(r.high.weightKg, 81.4);
    expect(lowHigh(days, d(10), d(12)), isNull);
  });

  group('weigh-in nudge', () {
    final now = d(22, 9);

    test('never before the first weigh-in, never once you weighed in today', () {
      expect(shouldNudgeWeighIn(const [], now), isFalse);
      expect(shouldNudgeWeighIn([weighIn(d(21), 72), weighIn(d(19), 72), weighIn(d(22, 6), 72)], now), isFalse);
      // A reading from Samsung Health today counts too.
      expect(
          shouldNudgeWeighIn(
              [weighIn(d(21), 72), weighIn(d(19), 72), weighIn(d(22, 6), 72, source: BodySource.health)], now),
          isFalse);
    });

    test('when you usually weigh in: two or more of the last seven days', () {
      expect(shouldNudgeWeighIn([weighIn(d(21), 72), weighIn(d(18), 72)], now), isTrue);
      expect(shouldNudgeWeighIn([weighIn(d(20), 72)], now), isFalse);
      expect(shouldNudgeWeighIn([weighIn(d(20), 72), weighIn(d(9), 72)], now), isFalse);
    });

    test('when a week or more has passed since the last one', () {
      expect(shouldNudgeWeighIn([weighIn(d(15), 72)], now), isTrue);
      expect(shouldNudgeWeighIn([weighIn(d(16), 72)], now), isFalse);
      expect(shouldNudgeWeighIn([weighIn(d(2), 72)], now), isTrue);
    });

    test('deleted weigh-ins do not count', () {
      expect(
          shouldNudgeWeighIn([weighIn(d(21), 72), weighIn(d(19), 72), weighIn(d(22, 6), 72, deletedAt: d(22, 7))], now),
          isTrue);
      expect(shouldNudgeWeighIn([weighIn(d(15), 72, deletedAt: d(15, 8))], now), isFalse);
    });

    test('usual time is the middle of your recent typed weigh-ins', () {
      expect(usualWeighInMinute([weighIn(d(0, 7), 72), weighIn(d(1, 8), 72)]), isNull);
      expect(
        usualWeighInMinute([
          weighIn(d(0, 7, 0), 72),
          weighIn(d(1, 8, 10), 72),
          weighIn(d(2, 7, 30), 72),
          weighIn(d(3, 22), 72, source: BodySource.health),
        ]),
        7 * 60 + 30,
      );
      // Only the last ten count.
      final logs = [
        for (var i = 0; i < 10; i++) weighIn(d(i, 21), 72),
        for (var i = 10; i < 20; i++) weighIn(d(i, 6, 45), 72),
      ];
      expect(usualWeighInMinute(logs), 6 * 60 + 45);
    });
  });

  test('chart ranges end today; All starts at the first weigh-in', () {
    final today = DateTime(2026, 12, 23);
    expect(BodyRange.month.startFor(today, null), DateTime(2026, 11, 24));
    expect(BodyRange.quarter.startFor(today, null), DateTime(2026, 9, 24));
    expect(BodyRange.year.startFor(today, null), DateTime(2025, 12, 24));
    expect(BodyRange.all.startFor(today, null), DateTime(2026, 11, 24));
    expect(BodyRange.all.startFor(today, DateTime(2026, 12, 20, 7)), DateTime(2026, 11, 24));
    expect(BodyRange.all.startFor(today, DateTime(2026, 3, 2, 7)), DateTime(2026, 3, 2));
  });

  test('days between dates ignore clock changes', () {
    expect(daysBetween(DateTime(2026, 3, 28, 23), DateTime(2026, 3, 30, 1)), 2);
    expect(daysBetween(DateTime(2026, 10, 24), DateTime(2026, 10, 26)), 2);
    expect(daysBetween(DateTime(2026, 12, 23), DateTime(2026, 12, 20)), -3);
  });

  test('weights and changes read the same everywhere', () {
    expect(fmtKg(72.44), '72.4 kg');
    expect(fmtKgChange(-0.44), '−0.4 kg');
    expect(fmtKgChange(0.2), '+0.2 kg');
    expect(fmtKgChange(-0.04), '0.0 kg');
    expect(fmtKgChange(-1.5, unit: 'cm'), '−1.5 cm');
    expect(fmtKgChange(0.4, unit: '%'), '+0.4%');
    expect(fmtKgChange(-0.2, unit: ''), '−0.2');
    expect(roundKg(72.46), 72.5);
  });

  group('progress photos', () {
    final photos = [
      photo(d(0, 7), BodyPose.side),
      photo(d(0, 7, 1), BodyPose.front),
      photo(d(0, 7, 2), BodyPose.back),
      photo(d(14, 7), BodyPose.front),
      photo(d(14, 19), BodyPose.front),
      photo(d(20, 7), BodyPose.back, deletedAt: d(20, 8)),
    ];

    test('grouped by day, newest first, front then side then back', () {
      final days = photosByDay(photos);
      expect(days.map((g) => g.day.day), [15, 1]);
      expect(days.last.photos.map((p) => p.pose), [BodyPose.front, BodyPose.side, BodyPose.back]);
      expect(photosByDay(photos, pose: BodyPose.back).single.day.day, 1);
    });

    test('a pose timeline keeps one photo a day, oldest first', () {
      final front = poseTimeline(photos, BodyPose.front);
      expect(front.map((p) => p.takenAt), [d(0, 7, 1), d(14, 19)]);
      expect(poseTimeline(photos, BodyPose.back).length, 1);
    });
  });

  test('chart scales round to even steps and never exaggerate small changes', () {
    final s = niceScale(72.3, 72.6);
    expect(s.hi - s.lo, greaterThanOrEqualTo(2));
    expect(s.lo, lessThanOrEqualTo(72.3));
    expect(s.hi, greaterThanOrEqualTo(72.6));
    final wide = niceScale(61.2, 88.7);
    expect((wide.hi - wide.lo) / wide.step, lessThanOrEqualTo(5));
    expect(wide.step, anyOf(1, 2, 5, 10, 20));
    expect(wide.lo, lessThanOrEqualTo(61.2));
    expect(wide.hi, greaterThanOrEqualTo(88.7));
  });
}
