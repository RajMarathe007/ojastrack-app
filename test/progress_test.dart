import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/progress.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/progress/day_sheet.dart';
import 'package:ojastrack/features/progress/progress_charts.dart' show shortDay;
import 'package:ojastrack/features/progress/progress_data.dart';
import 'package:ojastrack/features/progress/progress_screen.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/water/water_controller.dart';
import 'package:ojastrack/state/app_state.dart';

Future<void> until(Listenable l, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  l.addListener(check);
  await done.future.timeout(const Duration(seconds: 5));
  l.removeListener(check);
}

/// Monday 2 March 2026.
final monday = DateTime(2026, 3, 2);

DayRecord day(
  int i, {
  int score = 70,
  int planned = 10,
  int done = 8,
  int waterMl = 3000,
  int proteinG = 0,
  bool meals = false,
  bool proteinTracked = false,
  bool workoutPlanned = false,
  bool trained = false,
  int studyMin = 0,
  bool studyPlanned = false,
  bool studyDone = false,
  bool isToday = false,
}) =>
    DayRecord(
      day: DateTime(monday.year, monday.month, monday.day + i),
      score: score,
      planned: planned,
      done: done,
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
      studyBlocksDone: studyDone,
      isToday: isToday,
    );

/// An app with a profile and the Today controllers, on an in-memory database.
class Harness {
  late AppState app;
  late OjasClock clock;
  late WaterController water;
  late MealController meals;
  late TrainingController training;
  late PrepController prep;
  late TodayController today;

  DateTime daysAgo(int n) {
    final t = today.day;
    return DateTime(t.year, t.month, t.day - n);
  }

  /// Breakfast and a walk since three days ago. Yesterday both were done
  /// with the water target met; two days ago only breakfast; three days ago
  /// nothing.
  Future<void> start() async {
    app = AppState(OjasDatabase(NativeDatabase.memory()));
    clock = OjasClock();
    water = WaterController(app.db, clock);
    meals = MealController(app.db, clock);
    training = TrainingController(app.db, clock);
    prep = PrepController(app.db, clock);
    today = TodayController(app.db, clock, water, meals, training, prep);
    await until(app, () => app.loaded);
    await app.createProfile(ProfilesCompanion.insert(
      name: 'Test',
      weightKg: 70,
      heightCm: const Value(170),
      goal: Goal.maintain,
      activityLevel: ActivityLevel.light,
    ));
    await until(app, () => app.profile != null);
    await until(today, () => today.loaded && water.loaded && meals.loaded && training.loaded && prep.loaded);

    final created = Value(daysAgo(3));
    ActivitiesCompanion daily(String title, int start) => ActivitiesCompanion.insert(
          title: title,
          category: KCategory.routine,
          startMin: start,
          durationMin: 30,
          repeat: RepeatKind.days,
          createdAt: created,
          updatedAt: created,
        );
    await today.schedule.addAll([daily('Breakfast', 480), daily('Walk', 1080)]);
    await until(today, () => today.activities.length == 2);
    final id = {for (final a in today.activities) a.title: a.id};
    Future<void> done(String title, int ago) =>
        today.schedule.setOutcome(id[title]!, dateKey(daysAgo(ago)), status: OccurrenceStatus.done);
    await done('Breakfast', 1);
    await done('Walk', 1);
    await done('Breakfast', 2);
    await until(today, () => today.occurrences.length == 3);
    await water.add(2500, day: daysAgo(1));
    await until(water, () => water.totalOn(daysAgo(1)) == 2500);
  }

  Future<void> stop() async {
    today.dispose();
    training.dispose();
    prep.dispose();
    meals.dispose();
    water.dispose();
    clock.dispose();
    await app.db.close();
  }
}

void main() {
  group('progress rules', () {
    test('score bins, ranges and dates', () {
      expect([0, 1, 39, 40, 59, 60, 79, 80, 100].map(scoreBin), [0, 1, 1, 2, 2, 3, 3, 4, 4]);
      expect(ProgressRange.month.weekly, isFalse);
      expect(ProgressRange.quarter.weekly, isTrue);
      expect(daysEnding(monday, 3), [DateTime(2026, 2, 28), DateTime(2026, 3, 1), monday]);
      expect(weekStart(DateTime(2026, 3, 8)), monday); // Sunday → its Monday
      expect(Area.workout.label, 'Workouts');
      expect(Area.workout.noun, 'workout');
    });

    test('an area counts only on days it applies, and hits by the Today rules', () {
      // Activities: 80% done is a hit; nothing planned leaves it out.
      expect(day(0, done: 8).hit(Area.activities), isTrue);
      expect(day(0, done: 7).hit(Area.activities), isFalse);
      expect(day(0, planned: 0, done: 0).counts(Area.activities), isFalse);
      expect(day(0, done: 8).amount(Area.activities), 80);

      expect(day(0, waterMl: 3000).hit(Area.water), isTrue);
      expect(day(0, waterMl: 2999).hit(Area.water), isFalse);

      // Protein counts once tracked, and needs meals logged to be met.
      expect(day(0).counts(Area.protein), isFalse);
      expect(day(0, proteinTracked: true).counts(Area.protein), isTrue);
      expect(day(0, proteinTracked: true, proteinG: 130).hit(Area.protein), isFalse);
      expect(day(0, proteinTracked: true, meals: true, proteinG: 120).hit(Area.protein), isTrue);

      // Study: planned blocks done, or the daily target reached without a block.
      expect(day(0).counts(Area.study), isFalse);
      expect(day(0, studyPlanned: true, studyDone: true).hit(Area.study), isTrue);
      expect(day(0, studyMin: 90).counts(Area.study), isTrue);
      expect(day(0, studyMin: 90).hit(Area.study), isTrue);
      expect(day(0, studyMin: 60).hit(Area.study), isFalse);

      // Workouts: rest days are left out, but a session on one still counts.
      expect(day(0).counts(Area.workout), isFalse);
      expect(day(0, trained: true).counts(Area.workout), isTrue);
      expect(day(0, workoutPlanned: true).hit(Area.workout), isFalse);
      expect(day(0, trained: true).amount(Area.workout), 1);
    });

    test('streaks skip days that do not apply, and today only adds once met', () {
      final days = [
        day(0, workoutPlanned: true, trained: true),
        day(1, workoutPlanned: true, trained: true),
        day(2), // rest day: skipped
        day(3, workoutPlanned: true, trained: true),
        day(4, workoutPlanned: true), // missed: the run ends at 3
        day(5, workoutPlanned: true, trained: true),
        day(6, workoutPlanned: true, trained: true),
        day(7, workoutPlanned: true, isToday: true), // not yet: doesn't break it
      ];
      final s = streakOf(days, Area.workout);
      expect((s.current, s.best), (2, 3));

      days.last = day(7, workoutPlanned: true, trained: true, isToday: true);
      final t = streakOf(days, Area.workout);
      expect((t.current, t.best), (3, 3));

      expect(streakOf(const [], Area.water).best, 0);
    });

    test('a summary leaves today out', () {
      final s = PeriodSummary([
        day(0, score: 90, waterMl: 3000),
        day(1, score: 60, waterMl: 1000, meals: true, proteinTracked: true, proteinG: 100),
        day(2, score: 85, waterMl: 3200, proteinTracked: true),
        day(3, score: 10, isToday: true),
      ]);
      expect(s.count, 3);
      expect(s.averageScore, closeTo(78.33, 0.01));
      expect(s.strongDays, 2);
      expect(s.best!.score, 90);
      expect(s.rate(Area.water), (2, 3));
      expect(s.fraction(Area.study), isNull);
      // Protein averages only the days with meals logged.
      expect(s.average(Area.protein), 100);
      expect(PeriodSummary(const []).averageScore, isNull);
    });

    test('insights put what stands out most first', () {
      final before = PeriodSummary([for (var i = 0; i < 7; i++) day(i, score: 50, waterMl: 1000)]);
      final now = PeriodSummary([for (var i = 7; i < 14; i++) day(i, score: 80, waterMl: 3000)]);
      final insights = insightsFor(now, before, {Area.workout: const Streak(6, 6)}, range: ProgressRange.week);
      expect(insights.map((i) => i.title), [
        'Day Score up 30',
        'Water is up',
        'Your longest workout streak yet',
        '7 strong days',
      ]);
      expect(insights[1].body, 'Target met on 100% of days, from 0% in the previous week.');
      expect(insights[1].area, Area.water);

      expect(insightsFor(now, before, const {}, range: ProgressRange.week, max: 1), hasLength(1));
      // Too little to compare: nothing to say.
      expect(insightsFor(PeriodSummary([day(0)]), PeriodSummary(const []), const {}, range: ProgressRange.week),
          isEmpty);
    });

    test('weekday averages and a weekday pattern over two weeks', () {
      // Mondays 95, every other day 60.
      final days = [for (var i = 0; i < 14; i++) day(i, score: i % 7 == 0 ? 95 : 60)];
      final byDay = weekdayScores(days);
      expect(byDay[DateTime.monday], 95);
      expect(byDay[DateTime.tuesday], 60);
      final insights = insightsFor(PeriodSummary(days), PeriodSummary(const []), const {}, range: ProgressRange.month);
      expect(insights.first.title, 'Mondays are your best days');
    });

    test('a past day is named by how long ago it was', () {
      final today = DateTime(2026, 3, 10, 18, 30);
      expect(daysAgo(DateTime(2026, 3, 9), today), 'Yesterday');
      expect(daysAgo(DateTime(2026, 3, 7), today), '3 days ago');
      expect(daysAgo(DateTime(2026, 3, 1), today), 'Last week');
      expect(daysAgo(DateTime(2026, 2, 10), today), '4 weeks ago');
      expect(daysAgo(DateTime(2025, 12, 1), today), '3 months ago');
    });
  });

  group('history', () {
    final h = Harness();
    setUp(h.start);
    tearDown(h.stop);

    test('past days are scored like Today, from the day the plan existed', () {
      final yesterday = h.today.dayOn(h.daysAgo(1),
          waterTargetMl: 2500, proteinTargetG: 90, studyTargetMin: 90, proteinTracked: false);
      expect(yesterday.items.map((v) => v.item.title), ['Breakfast', 'Walk']);
      expect(yesterday.doneCount, 2);
      expect(yesterday.score, 100); // activities and water both full

      final twoAgo = h.today.dayOn(h.daysAgo(2),
          waterTargetMl: 2500, proteinTargetG: 90, studyTargetMin: 90, proteinTracked: false);
      expect(twoAgo.doneCount, 1);
      expect(twoAgo.score, 25); // half the activities, no water

      // Before the activities were created there was nothing to miss.
      final before = h.today.dayOn(h.daysAgo(4),
          waterTargetMl: 2500, proteinTargetG: 90, studyTargetMin: 90, proteinTracked: false);
      expect(before.total, 0);
    });

    test('ProgressData starts with your first data and keeps records until it changes', () async {
      final data = ProgressData(h.app, h.today, h.clock);
      expect(data.startDay, h.daysAgo(3));
      expect(data.daysTracked, 4);
      expect(data.recordOn(h.daysAgo(4)), isNull);
      expect(data.recordOn(h.daysAgo(3))!.score, 0);
      expect(data.recordOn(h.today.day)!.isToday, isTrue);

      final y = data.recordOn(h.daysAgo(1))!;
      expect((y.score, y.planned, y.done, y.hit(Area.water)), (100, 2, 2, true));
      expect(identical(data.recordOn(h.daysAgo(1)), y), isTrue); // cached

      final (now, before) = data.summaries(ProgressRange.week);
      expect(now.count, 3);
      expect(now.averageScore, closeTo(125 / 3, 0.01));
      expect(before.isEmpty, isTrue);
      expect(data.finished(7).nonNulls, hasLength(3));
      expect(data.streaks()[Area.water]!.current, 1);
      expect(data.streaks()[Area.activities]!.best, 1);

      // New data drops the cache: two days ago now meets the water target.
      await h.water.add(2500, day: h.daysAgo(2));
      await until(h.water, () => h.water.totalOn(h.daysAgo(2)) == 2500);
      expect(data.recordOn(h.daysAgo(2))!.score, 75);
      expect(identical(data.recordOn(h.daysAgo(1)), y), isFalse);
    });
  });

  group('screen', () {
    setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

    testWidgets('Progress shows the score, switches range and opens a day', (tester) async {
      tester.view.physicalSize = const Size(1236, 2676); // Galaxy S24 Ultra at 3x
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final h = Harness();
      await tester.runAsync(h.start);
      await tester.pumpWidget(ClockScope(
        clock: h.clock,
        child: AppScope(
          state: h.app,
          child: TodayScope(
            controller: h.today,
            child: MaterialApp(
              theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
              home: const Scaffold(body: ProgressScreen()),
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(seconds: 2)); // entrance animations
      expect(tester.takeException(), isNull);

      expect(find.text('Progress'), findsOneWidget);
      expect(find.textContaining('4 days tracked'), findsOneWidget);
      expect(find.text('DAY SCORE · LAST 30 DAYS'), findsOneWidget);
      expect(find.text('42'), findsOneWidget); // (0 + 25 + 100) / 3

      await tester.tap(find.text('Week'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('DAY SCORE · LAST WEEK'), findsOneWidget);

      // Every range lays out, a year included.
      for (final r in ['3 months', 'Year', 'Month']) {
        await tester.tap(find.text(r));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull, reason: r);
      }

      // Yesterday, from the recent days list.
      final row = find.text(shortDay(h.daysAgo(1)));
      await tester.scrollUntilVisible(row, 400, scrollable: find.byType(Scrollable).first);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('RECENT DAYS'), findsOneWidget);
      await tester.tap(row);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('2 of 2 done'), findsOneWidget);
      expect(find.text('100'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(h.stop);
    });
  });
}
