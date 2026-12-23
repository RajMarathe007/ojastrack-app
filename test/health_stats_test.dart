import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/domain/health_stats.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';

DateTime d(int day, [int hour = 0, int minute = 0]) => DateTime(2026, 12, day, hour, minute);

HealthDay steps(int day, int n) => HealthDay(day: d(day), steps: n);

HealthDay night(int day, int minutes, {DateTime? start, DateTime? end}) =>
    HealthDay(day: d(day), sleepMin: minutes, sleepStart: start, sleepEnd: end);

void main() {
  group('goals', () {
    test('steps default to 8,000 and stay within bounds', () {
      expect(stepsGoalOf(KSettings.fromMap({})), 8000);
      expect(stepsGoalOf(KSettings.fromMap({HealthKeys.stepsGoal: '10500'})), 10500);
      expect(stepsGoalOf(KSettings.fromMap({HealthKeys.stepsGoal: '50'})), minStepsGoal);
      expect(stepsGoalOf(KSettings.fromMap({HealthKeys.stepsGoal: '99999'})), maxStepsGoal);
    });

    test('sleep follows the profile until one is set, and again when cleared', () {
      final none = KSettings.fromMap({});
      expect(sleepGoalOf(none, bedMin: 22 * 60 + 30, wakeMin: 6 * 60 + 30), 480);
      expect(sleepGoalOf(none, bedMin: 23 * 60, wakeMin: 6 * 60), 420);
      expect(sleepGoalOf(none), 480, reason: 'no profile: 8 hours');
      expect(sleepGoalOf(none, bedMin: 2 * 60, wakeMin: 3 * 60), 480, reason: 'an hour is not a night');
      expect(sleepGoalFollowsProfile(none), isTrue);

      final set = KSettings.fromMap({HealthKeys.sleepGoalMin: '450'});
      expect(sleepGoalOf(set, bedMin: 23 * 60, wakeMin: 6 * 60), 450);
      expect(sleepGoalFollowsProfile(set), isFalse);

      final cleared = KSettings.fromMap({HealthKeys.sleepGoalMin: ''});
      expect(sleepGoalOf(cleared, bedMin: 23 * 60, wakeMin: 6 * 60), 420);
      expect(sleepGoalFollowsProfile(cleared), isTrue);
    });

    test('every key stays on this phone', () {
      for (final key in [
        HealthKeys.on,
        HealthKeys.stepsGoal,
        HealthKeys.sleepGoalMin,
        HealthKeys.lastRead,
        HealthKeys.inviteDismissed,
      ]) {
        expect(key, startsWith('health_'));
      }
    });
  });

  group('streaks', () {
    test('today adds once met; until then the run to yesterday stands', () {
      final days = [for (var i = 15; i <= 21; i++) steps(i, 9000), steps(22, 4000)];
      expect(healthStreak(days, HealthMetric.steps, 8000, d(22, 15)).current, 7);
      final met = [...days.take(7), steps(22, 8000)];
      expect(healthStreak(met, HealthMetric.steps, 8000, d(22, 21)).current, 8);
    });

    test('a missed or missing day ends the run; the best run is kept', () {
      final days = [
        for (var i = 10; i <= 14; i++) steps(i, 10000), // 5 in a row
        steps(15, 3000),
        steps(16, 9000),
        // 17th: nothing read.
        steps(18, 9000),
        steps(19, 9000),
      ];
      final s = healthStreak(days, HealthMetric.steps, 8000, d(20, 9));
      expect(s.current, 2, reason: '18th and 19th; today not met yet');
      expect(s.best, 5);
      expect(healthStreak(days, HealthMetric.steps, 8000, d(21)).current, 0, reason: 'the 20th was missed');
    });

    test('sleep counts nights, with last night as today', () {
      final days = [night(20, 470), night(21, 490), night(22, 500)];
      expect(healthStreak(days, HealthMetric.sleep, 480, d(22, 7)).current, 2);
      expect(healthStreak(const [], HealthMetric.sleep, 480, d(22)), same(HealthStreak.none));
    });

    test('a short night ends the run as soon as it is read; until then the run stands', () {
      final nights = [night(19, 500), night(20, 490), night(21, 485)];
      final waiting = healthStreak(nights, HealthMetric.sleep, 480, d(22, 5));
      expect(waiting.current, 3, reason: 'last night not read yet');
      final short = healthStreak([...nights, night(22, 445)], HealthMetric.sleep, 480, d(22, 8));
      expect(short.current, 0, reason: 'last night is over and fell short');
      expect(short.best, 3);
    });
  });

  group('averages and figures', () {
    final week = [
      for (var i = 15; i <= 21; i++) HealthDay(day: d(i), steps: 1000 * (i - 14), sleepMin: 400 + i),
      HealthDay(day: d(22), steps: 99999, sleepMin: 300), // today, still adding up
    ];

    test('steps average the whole days before today; sleep includes last night', () {
      final steps = healthAverage(week, HealthMetric.steps, d(22, 18), 7)!;
      expect(steps.value, 4000); // 1,000 … 7,000
      expect(steps.days, 7);
      final sleep = healthAverage(week, HealthMetric.sleep, d(22, 18), 7)!;
      expect(sleep.days, 7);
      expect(sleep.value, closeTo((416 + 417 + 418 + 419 + 420 + 421 + 300) / 7, 0.001));
      expect(healthAverage(const [], HealthMetric.steps, d(22), 7), isNull);
    });

    test('best day and days at the goal', () {
      final best = healthBest(week, HealthMetric.steps, from: d(15), to: d(21))!;
      expect(best.day, d(21));
      final met = healthGoalDays(week, HealthMetric.steps, 5000, from: d(15), to: d(21));
      expect(met, (met: 3, read: 7));
    });

    test('bedtime and wake-up average across midnight', () {
      final nights = [
        night(20, 450, start: d(19, 23, 30), end: d(20, 7)),
        night(21, 450, start: d(21, 0, 10), end: d(21, 7, 20)),
        night(22, 450, start: d(21, 23, 50), end: d(22, 6, 40)),
      ];
      final r = sleepRhythm(nights, d(22), 7)!;
      expect(r.bedMin, 23 * 60 + 50);
      expect(r.wakeMin, 7 * 60);
      expect(r.nights, 3);
      expect(r.spreadMin, 16);
      expect(r.steadiness, BedtimeSteadiness.steady);
      expect(sleepRhythm(nights.take(2), d(22), 7), isNull, reason: 'fewer than 3 nights');
    });

    test('minutes from the evening run 6 PM to the next evening', () {
      expect(minutesFromEvening(d(1, 18)), 0);
      expect(minutesFromEvening(d(1, 23, 30)), 330);
      expect(minutesFromEvening(d(2, 0)), 360);
      expect(minutesFromEvening(d(2, 6)), 720);
      expect(minutesFromEvening(d(2, 17, 59)), 1439);
    });
  });

  group('nights', () {
    test('a sleep across midnight belongs to the morning it ended', () {
      final s = SleepSession(start: d(21, 23, 10), end: d(22, 6, 50), asleepMin: 420, id: 'a');
      expect(dateKey(sleepDayOf(s.end)), '2026-12-22');
      final nights = nightsByDay([s]);
      expect(nights.keys, ['2026-12-22']);
      expect(nights['2026-12-22']!.asleepMin, 420);
    });

    test('an evening sleep counts for the next day; naps stay out', () {
      final evening = SleepSession(start: d(21, 18, 10), end: d(21, 19, 5), asleepMin: 50, id: 'e');
      expect(dateKey(sleepDayOf(evening.end)), '2026-12-22');
      final nap = SleepSession(start: d(22, 14), end: d(22, 14, 40), asleepMin: 35, id: 'nap');
      final main = SleepSession(start: d(21, 23), end: d(22, 7), asleepMin: 450, id: 'main');
      final n = nightsByDay([nap, main])['2026-12-22']!;
      expect(n.id, 'main');
      expect(n.asleepMin, 450);
    });

    test('a night broken by waking up is one night; the same night from two apps is counted once', () {
      final first = SleepSession(start: d(21, 22, 45), end: d(22, 2, 30), asleepMin: 210, id: '1');
      final second = SleepSession(start: d(22, 3, 15), end: d(22, 6, 45), asleepMin: 200, id: '2');
      final watch = SleepSession(start: d(21, 22, 50), end: d(22, 6, 40), asleepMin: 380, id: 'watch');
      final broken = nightsByDay([first, second])['2026-12-22']!;
      expect(broken.start, d(21, 22, 45));
      expect(broken.end, d(22, 6, 45));
      expect(broken.asleepMin, 410);
      final twice = nightsByDay([first, second, watch])['2026-12-22']!;
      expect(twice.id, 'watch', reason: 'the longest record wins');
      expect(twice.asleepMin, 380, reason: 'what overlaps it is not added on top');
    });
  });

  test('when something was read, in words', () {
    final now = d(23, 9, 40);
    expect(readAgo(now.subtract(const Duration(seconds: 20)), now), 'just now');
    expect(readAgo(now.subtract(const Duration(minutes: 5)), now), '5 min ago');
    expect(readAgo(d(23, 7, 5), now), 'at 7:05 AM');
    expect(readAgo(d(22, 21, 40), now), 'yesterday at 9:40 PM');
    expect(readAgo(d(20, 8), now), 'on Sun 20 Dec');
  });
}
