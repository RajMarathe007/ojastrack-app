import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/domain/progress.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/domain/week_review.dart';

/// Monday 14 December 2026.
final monday = DateTime(2026, 12, 14);

/// Day [i] of the reviewed week (0 = Monday; negative is the week before).
DayRecord day(
  int i, {
  int score = 70,
  int planned = 10,
  int done = 9,
  List<String> missed = const [],
  int waterMl = 3000,
  int proteinG = 0,
  bool meals = false,
  bool proteinTracked = false,
  bool workoutPlanned = false,
  bool trained = false,
  int studyMin = 0,
  bool studyPlanned = false,
  bool isToday = false,
}) =>
    DayRecord(
      day: DateTime(monday.year, monday.month, monday.day + i),
      score: score,
      planned: planned,
      done: done,
      missedTitles: missed,
      waterMl: waterMl,
      waterTargetMl: 3000,
      proteinG: proteinG,
      proteinTargetG: 120,
      mealsLogged: meals,
      proteinTracked: proteinTracked,
      workoutPlanned: workoutPlanned,
      trained: trained,
      studyMin: studyMin,
      studyTargetMin: 90,
      studyPlanned: studyPlanned,
      isToday: isToday,
    );

void main() {
  group('the week in numbers', () {
    test('averages, best day, totals and each area against the week before', () {
      final scores = [60, 72, 88, 64, 90, 70, 75];
      final week = [
        for (var i = 0; i < 7; i++)
          day(
            i,
            score: scores[i],
            waterMl: i == 3 ? 2000 : 3200,
            meals: i.isEven,
            proteinTracked: true,
            proteinG: i.isEven ? 130 : 0,
            workoutPlanned: i == 0 || i == 2 || i == 4,
            trained: i == 0 || i == 4 || i == 5,
            studyMin: i < 5 ? 45 : 0,
            studyPlanned: i < 5,
          ),
      ];
      final before = [for (var i = -7; i < 0; i++) day(i, score: 60, waterMl: 1500, studyMin: 30, studyPlanned: true)];
      final s = WeekSummary.from(weekStart: monday, days: week, previous: before, focusMin: [120, 0, 90, 0, 0, 30, 0]);

      expect(s.averageScore, closeTo(519 / 7, 0.001));
      expect(s.previousAverage, 60);
      expect(s.scoreChange, 14);
      expect(s.best!.day, DateTime(2026, 12, 18)); // Friday, 90
      expect(s.strongDays, 2);
      expect(s.waterMl, 6 * 3200 + 2000);
      expect(s.waterAvgMl, ((6 * 3200 + 2000) / 7).round());
      expect(s.proteinAvgG, 130); // only days with meals logged
      expect(s.studyMin, 5 * 45);
      expect(s.previousStudyMin, 7 * 30);
      expect((s.workouts, s.workoutsPlanned), (3, 3)); // Saturday's was extra
      expect(s.focusMin, 240);

      final water = s.areas[Area.water]!;
      expect((water.hit, water.counted), (6, 7));
      expect(water.marks[3], DayMark.missed);
      expect((water.prevHit, water.prevCounted), (0, 7));
      expect(water.changePts, 86);
      expect(water.daysText, '6 of 7 days');

      // Workouts: Mon, Fri and Sat done (Sat unplanned), Wed planned and missed.
      final workout = s.areas[Area.workout]!;
      expect(workout.marks, [DayMark.hit, DayMark.none, DayMark.missed, DayMark.none, DayMark.hit, DayMark.hit, DayMark.none]);
      expect(workout.prevCounted, 0);
      expect(workout.changePts, isNull);

      // Study blocks on weekdays, half the target each day.
      expect(s.areas[Area.study]!.daysText, '0 of 5 days');
    });

    test('today shows in the totals and counts once met, but stays out of averages', () {
      final week = [
        for (var i = 0; i < 6; i++) day(i, score: 80, waterMl: 3000),
        day(6, score: 30, waterMl: 1200, isToday: true, studyMin: 50),
      ];
      final s = WeekSummary.from(weekStart: monday, days: week);
      expect(s.averageScore, 80);
      expect(s.best!.score, 80);
      expect(s.waterMl, 6 * 3000 + 1200);
      expect(s.studyMin, 50);
      expect(s.trackedDays, 7);
      expect(s.finishedDays, 6);

      final water = s.areas[Area.water]!;
      expect(water.marks.last, DayMark.open);
      expect((water.hit, water.counted), (6, 6));
      expect(water.soFarText, '6 of 6 days so far');

      // Met later today: it counts.
      final later = WeekSummary.from(weekStart: monday, days: [...week.take(6), day(6, waterMl: 3100, isToday: true)]);
      expect(later.areas[Area.water]!.marks.last, DayMark.hit);
      expect(later.areas[Area.water]!.daysText, '7 of 7 days');
    });

    test('days with nothing logged count as not tracked', () {
      DayRecord blank(int i) => day(i, score: 0, done: 0, waterMl: 0);
      expect(loggedAnything(blank(1)), isFalse);
      expect(loggedAnything(day(1, score: 0, done: 0, waterMl: 250)), isTrue);
      final s = WeekSummary.from(
        weekStart: monday,
        days: [day(0, score: 80), blank(1), blank(2), day(3, score: 60), blank(4), blank(5), blank(6)],
      );
      expect(s.trackedDays, 2);
      expect(s.averageScore, 70);
      expect(s.areas[Area.water]!.marks[1], DayMark.none);
      expect(s.areas[Area.activities]!.daysText, '2 of 2 days');
      // A week away from the app reads as empty, not as a week of misses.
      final away = WeekSummary.from(weekStart: monday, days: [for (var i = 0; i < 7; i++) blank(i)]);
      expect((away.isEmpty, away.highlight, away.watchOut), (true, null, null));
    });

    test('days before you started are left out', () {
      final s = WeekSummary.from(weekStart: monday, days: [null, null, null, day(3), day(4), day(5), day(6)]);
      expect(s.trackedDays, 4);
      expect(s.areas[Area.water]!.marks.take(3), everyElement(DayMark.none));
      expect(s.scoreChange, isNull); // nothing to compare with
      expect(WeekSummary.from(weekStart: monday, days: List.filled(7, null)).isEmpty, isTrue);
    });

    test('the longest streak still going, from all your history', () {
      final week = [for (var i = 0; i < 7; i++) day(i, studyMin: 90, studyPlanned: true)];
      final s = WeekSummary.from(
        weekStart: monday,
        days: week,
        streaks: {Area.water: const Streak(12, 12), Area.study: const Streak(7, 20), Area.protein: const Streak(0, 9)},
      );
      expect((s.streak!.area, s.streak!.days), (Area.water, 12));

      // Without history, the two weeks are counted.
      final fallback = WeekSummary.from(weekStart: monday, days: week, previous: [for (var i = -7; i < 0; i++) day(i)]);
      expect(fallback.streak!.days, 14);
    });
  });

  group('in plain words', () {
    test('a perfect area leads; the weakest is the one to watch', () {
      final week = [
        for (var i = 0; i < 7; i++)
          day(i, planned: 0, waterMl: 3100, workoutPlanned: i.isEven, trained: i == 0, score: i == 4 ? 85 : 65),
      ];
      final s = WeekSummary.from(weekStart: monday, days: week);
      expect(s.highlight!.kind, WeekLineKind.perfect);
      expect(s.highlight!.text, 'You met your water target every day.');
      expect(s.watchOut!.area, Area.workout);
      expect(s.watchOut!.text, 'You did 1 of 4 workouts.');
      expect(s.suggestedFocus, Area.workout);
      expect(s.changeIdeas, ['Plan workouts I can keep', 'Lay out my kit the night before', 'A short workout beats none']);
      expect(s.wentWellIdeas.first, 'Drank enough water');
      expect(s.wentWellIdeas, hasLength(3));
      expect(s.intentionIdea(Area.workout), 'Do all 4 planned workouts');
      expect(s.intentionIdea(Area.water), 'Drink 3 L every day');
      expect(s.intentionIdea(Area.protein), 'Reach 120 g of protein every day');
      expect(s.intentionIdea(null), 'One small thing to do a little better');
    });

    test('a big change on the week before shows up both ways', () {
      final week = [for (var i = 0; i < 7; i++) day(i, waterMl: i < 6 ? 3000 : 1000, planned: 10, done: i < 2 ? 9 : 5)];
      final before = [for (var i = -7; i < 0; i++) day(i, waterMl: i < -5 ? 3000 : 1000, planned: 10, done: 9)];
      final s = WeekSummary.from(weekStart: monday, days: week, previous: before);
      expect(s.areas[Area.water]!.changePts, 57);
      expect(s.highlight!.text, 'You met your water target on 6 of 7 days, up from 2 the week before.');
      // Activities: 7 of 7 the week before, 2 of 7 now. The drop outweighs the low rate.
      expect(s.watchOut!.kind, WeekLineKind.down);
      expect(s.watchOut!.area, Area.activities);
      expect(s.watchOut!.text, 'You kept to your plan on 2 of 7 days, down from 7 the week before.');
    });

    test('a weekend dip and an activity missed again and again', () {
      final week = [for (var i = 0; i < 7; i++) day(i, waterMl: i >= 5 ? 1500 : 3000)];
      expect(WeekSummary.from(weekStart: monday, days: week).watchOut!.text, 'Water slipped at the weekend.');
      expect(WeekSummary.from(weekStart: monday, days: week).changeIdeas.first, 'Keep weekends closer to weekdays');

      final missing = [for (var i = 0; i < 7; i++) day(i, missed: i < 4 ? ['Evening walk'] : const [])];
      final s = WeekSummary.from(weekStart: monday, days: missing);
      expect(s.mostMissed, ('Evening walk', 4));
      expect(s.watchOut!.text, 'You missed Evening walk on 4 days.');
      expect(s.changeIdeas.first, 'Find a better time for Evening walk');
    });

    test('a quiet week still says something kind, and an empty one nothing', () {
      final s = WeekSummary.from(weekStart: monday, days: [null, null, null, null, null, null, day(6, isToday: true)]);
      expect(s.highlight!.kind, WeekLineKind.steady);
      expect(s.highlight!.text, startsWith('You tracked 1 day.'));
      expect(s.watchOut, isNull);
      final empty = WeekSummary.from(weekStart: monday, days: List.filled(7, null));
      expect((empty.highlight, empty.watchOut, empty.suggestedFocus), (null, null, null));
      expect(empty.changeIdeas, ['Go to bed on time', 'Plan the week on Sunday', 'One small thing at a time']);
    });

    test('feelings, week names and saved reviews', () {
      expect([for (var r = 0; r <= 6; r++) feelWord(r)], [null, 'Rough', 'Meh', 'Okay', 'Good', 'Great', null]);
      expect(weekRange(monday), '14 – 20 Dec');
      expect(weekRange(DateTime(2026, 12, 28)), '28 Dec – 3 Jan');
      expect(areaNamed('water'), Area.water);
      expect(areaNamed('nope'), isNull);
      expect(WeekReview(weekStart: monday, intention: '  ').isBlank, isTrue);
      expect(WeekReview(weekStart: monday, rating: 3).isBlank, isFalse);
      expect(WeekReview(weekStart: monday).weekKey, '2026-12-14');
    });
  });

  group('when the review is due', () {
    final sunday = DateTime(2026, 12, 20);
    final thisWeek = {'2026-12-14'};

    test('from Sunday 5 PM until Monday night, while not done', () {
      expect(reviewDue(DateTime(2026, 12, 20, 16, 59), {}), isFalse);
      expect(reviewDue(DateTime(2026, 12, 20, 17), {}), isTrue);
      expect(reviewWeekAt(DateTime(2026, 12, 20, 17)), monday);
      expect(reviewDue(DateTime(2026, 12, 20, 23, 59), {}), isTrue);
      // Monday is for the week just gone.
      expect(reviewWeekAt(DateTime(2026, 12, 21)), monday);
      expect(reviewDue(DateTime(2026, 12, 21), {}), isTrue);
      expect(reviewDue(DateTime(2026, 12, 21, 23, 59), {}), isTrue);
      expect(reviewDue(DateTime(2026, 12, 22), {}), isFalse);
      expect(reviewDue(DateTime(2026, 12, 19, 20), {}), isFalse); // Saturday
      // Done: nothing due, Sunday or Monday.
      expect(reviewDue(DateTime(2026, 12, 20, 18), thisWeek), isFalse);
      expect(reviewDue(DateTime(2026, 12, 21, 9), thisWeek), isFalse);
      // Last week's review doesn't count for this one.
      expect(reviewDue(sunday.add(const Duration(hours: 18)), {'2026-12-07'}), isTrue);
    });

    test('the Sunday reminder rings once a week until the review is done', () {
      expect(nextReviewReminder(DateTime(2026, 12, 16, 10), {}), DateTime(2026, 12, 20, 19));
      expect(nextReviewReminder(DateTime(2026, 12, 20, 18, 59), {}), DateTime(2026, 12, 20, 19));
      expect(nextReviewReminder(DateTime(2026, 12, 20, 19), {}), DateTime(2026, 12, 27, 19));
      expect(nextReviewReminder(DateTime(2026, 12, 20, 18), thisWeek), DateTime(2026, 12, 27, 19));
      expect(nextReviewReminder(DateTime(2026, 12, 21, 8), {}), DateTime(2026, 12, 27, 19));
      expect(nextReviewReminder(DateTime(2026, 12, 16), {}, atMin: 20 * 60 + 30), DateTime(2026, 12, 20, 20, 30));
      // Across the new year.
      expect(nextReviewReminder(DateTime(2026, 12, 29), {}), DateTime(2027, 1, 3, 19));
    });

    test('the reminder is on at 7 PM until changed in settings', () {
      final none = ReviewPrefs.of(KSettings.defaults);
      expect((none.on, none.atMin), (true, 19 * 60));
      final set = ReviewPrefs.of(KSettings.fromMap({ReviewPrefs.keyOn: 'false', ReviewPrefs.keyAt: '1230'}));
      expect((set.on, set.atMin), (false, 20 * 60 + 30));
      expect(ReviewPrefs.of(KSettings.fromMap({ReviewPrefs.keyAt: '5000'})).atMin, 24 * 60 - 1);
      // Kept with the alert settings, so they sync like them.
      expect([ReviewPrefs.keyOn, ReviewPrefs.keyAt], everyElement(startsWith('alerts_')));
    });
  });
}
