/// The app's state on an in-memory database at a fixed time, with a few
/// weeks of believable history, for the weekly review's widget tests and
/// screenshots.
library;

import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/prep_types.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/progress.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/domain/week_review.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/review/review_controller.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/water/water_controller.dart';
import 'package:ojastrack/state/app_state.dart';

/// A clock stopped at [at], so "today" and the time of day are known.
class FixedClock extends OjasClock {
  FixedClock(this.at) {
    resetPreview();
  }

  DateTime at;

  @override
  DateTime get now => at;

  /// Moves to [t] and tells everything listening.
  void set(DateTime t) {
    at = t;
    resetPreview();
  }
}

Future<void> _until(Listenable l, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  l.addListener(check);
  await done.future.timeout(const Duration(seconds: 10));
  l.removeListener(check);
}

/// Everything the review needs, at [now].
class ReviewRig {
  ReviewRig._(this.clock);

  final FixedClock clock;
  late final AppState app;
  late final WaterController water;
  late final MealController meals;
  late final TrainingController training;
  late final PrepController prep;
  late final TodayController today;
  late final ReviewController reviews;

  OjasDatabase get db => app.db;

  /// Opens the rig with a profile, and with [weeks] weeks of history before
  /// [now] when [history] is on.
  static Future<ReviewRig> open(DateTime now, {bool history = true, int weeks = 5}) async {
    final r = ReviewRig._(FixedClock(now));
    r.app = AppState(OjasDatabase(NativeDatabase.memory()));
    final db = r.app.db;
    r.water = WaterController(db, r.clock);
    r.meals = MealController(db, r.clock);
    r.training = TrainingController(db, r.clock);
    r.prep = PrepController(db, r.clock);
    r.today = TodayController(db, r.clock, r.water, r.meals, r.training, r.prep);
    r.reviews = ReviewController(db, r.clock);
    await _until(r.app, () => r.app.loaded);
    await r.app.createProfile(ProfilesCompanion.insert(
      name: 'Raj',
      weightKg: 72,
      heightCm: const Value(175),
      birthYear: const Value(1997),
      sex: const Value(Sex.male),
      goal: Goal.buildMuscle,
      activityLevel: ActivityLevel.moderate,
      createdAt: Value(DateTime(now.year, now.month, now.day - weeks * 7)),
    ));
    await _until(r.app, () => r.app.profile != null);
    await _until(r.today, () => r.today.loaded && r.water.loaded && r.meals.loaded && r.training.loaded && r.prep.loaded);
    await _until(r.reviews, () => r.reviews.loaded);
    if (history) await r._seed(weeks);
    return r;
  }

  DateTime get todayDay => dayOf(clock.now);

  DateTime daysAgo(int n) => DateTime(todayDay.year, todayDay.month, todayDay.day - n);

  /// A plan of walks, meals, deep work, the gym and study, and [weeks] weeks
  /// of mostly good days: water, meals, workouts and study logged, with a
  /// few misses (the evening walk most of all) and weaker weekends.
  Future<void> _seed(int weeks) async {
    final first = daysAgo(weeks * 7);
    ActivitiesCompanion act(String title, KCategory c, int start, int dur, {int mask = DayMask.everyDay, String? icon}) =>
        ActivitiesCompanion.insert(
          title: title,
          category: c,
          startMin: start,
          durationMin: dur,
          repeat: RepeatKind.days,
          daysMask: Value(mask),
          iconKey: Value(icon),
          createdAt: Value(first),
          updatedAt: Value(first),
        );
    await today.schedule.addAll([
      act('Morning walk', KCategory.routine, 6 * 60 + 30, 30),
      act('Breakfast', KCategory.meal, 8 * 60, 20),
      act('Deep work', KCategory.focus, 10 * 60, 120, mask: DayMask.weekdays, icon: 'focus'),
      act('Lunch', KCategory.meal, 13 * 60, 30),
      act('Gym', KCategory.workout, 18 * 60, 60, mask: DayMask.bit(1) | DayMask.bit(3) | DayMask.bit(5)),
      act('Evening walk', KCategory.routine, 19 * 60 + 30, 30),
      act('Dinner', KCategory.meal, 20 * 60 + 15, 30),
      act('Study · Go', KCategory.focus, 21 * 60, 75, mask: DayMask.weekdays, icon: 'study'),
      act('Read 20 pages', KCategory.focus, 22 * 60, 30, mask: DayMask.weekends, icon: 'read'),
    ]);
    await _until(today, () => today.activities.length == 9);

    final nowMin = clock.now.hour * 60 + clock.now.minute;
    const sips = [500, 250, 350, 250, 500, 300, 250, 400];
    final outcomeRows = <OccurrencesCompanion>[];
    final waterRows = <WaterLogsCompanion>[];
    final mealRows = <MealLogsCompanion>[];
    final focusRows = <FocusSessionsCompanion>[];
    final sessionRows = <WorkoutSessionsCompanion>[];

    for (var ago = weeks * 7; ago >= 0; ago--) {
      final d = daysAgo(ago);
      final key = dateKey(d);
      final isToday = ago == 0;
      final weekend = d.weekday >= DateTime.saturday;
      final weekIndex = ago ~/ 7; // 0 = this week

      // Outcomes: most things done; the evening walk often missed; this
      // week's weekend softer; today only what has ended.
      var gym = false;
      for (final p in today.planOn(d)) {
        final a = p.activity;
        if (isToday && p.endMin > nowMin) continue;
        final missed = switch (a.title) {
          'Evening walk' => d.weekday == DateTime.tuesday || d.weekday == DateTime.thursday || (weekend && weekIndex == 0),
          'Gym' => d.weekday == DateTime.wednesday && weekIndex.isEven,
          'Study · Go' => d.weekday == DateTime.friday,
          'Deep work' => d.weekday == DateTime.monday && weekIndex == 1,
          'Read 20 pages' => d.weekday == DateTime.sunday && weekIndex > 0,
          _ => false,
        };
        if (a.title == 'Gym' && !missed) gym = true;
        outcomeRows.add(OccurrencesCompanion.insert(
          activityId: a.id,
          day: key,
          status: missed ? OccurrenceStatus.missed : OccurrenceStatus.done,
          completedAt: Value(missed ? null : d.add(Duration(minutes: p.endMin))),
        ));
      }

      // Water: on target most days, short on a couple, and on this week's
      // weekend; older weeks a little weaker, so this week shows progress.
      // Gym days need more (the training-day bonus).
      final trainingMin = today
          .planOn(d)
          .where((p) => p.activity.category == KCategory.workout)
          .fold(0, (n, p) => n + p.activity.durationMin);
      final factor = switch (d.weekday) {
        DateTime.tuesday when weekIndex > 0 => 0.7,
        DateTime.saturday || DateTime.sunday when weekIndex == 0 => 0.8,
        DateTime.thursday when weekIndex >= 2 => 0.75,
        _ => 1.08,
      };
      final goal = (app.targets(workoutMinutes: trainingMin)!.waterMl * factor).round();
      var total = 0, j = ago;
      for (var m = 7 * 60; total < goal && m < 22 * 60; m += 60) {
        if (isToday && m > nowMin) break;
        final ml = sips[j++ % sips.length];
        waterRows.add(WaterLogsCompanion.insert(day: key, loggedAt: d.add(Duration(minutes: m)), ml: ml));
        total += ml;
      }

      // Meals: three a day; protein short on some days.
      final short = d.weekday == DateTime.wednesday || (weekend && weekIndex == 0) || (d.weekday == DateTime.monday && weekIndex >= 1);
      final meals = [
        ('Breakfast', 8 * 60 + 10, 'Eggs and toast', short ? 22 : 38),
        ('Lunch', 13 * 60 + 5, 'Chicken rice bowl', short ? 30 : 48),
        ('Dinner', 20 * 60 + 20, 'Paneer and dal', short ? 28 : 52 + (ago % 3) * 4),
      ];
      for (final (slot, m, what, g) in meals) {
        if (isToday && m > nowMin) continue;
        mealRows.add(MealLogsCompanion.insert(
          day: key,
          loggedAt: d.add(Duration(minutes: m)),
          slot: slot,
          description: what,
          proteinG: g,
        ));
      }

      // Study: the weekday block, longer some days.
      if (!weekend && d.weekday != DateTime.friday && !(isToday && nowMin < 22 * 60 + 20)) {
        final minutes = 75 + (ago % 4) * 10;
        final end = d.add(const Duration(hours: 22, minutes: 20));
        focusRows.add(FocusSessionsCompanion.insert(
          day: key,
          mode: FocusMode.learn,
          startedAt: end.subtract(Duration(minutes: minutes)),
          endedAt: Value(end),
          plannedMin: minutes,
        ));
      }

      // Workouts: the planned gym days, and a Saturday run now and then.
      final run = d.weekday == DateTime.saturday && weekIndex.isOdd;
      if ((gym || run) && !(isToday && nowMin < 19 * 60)) {
        final start = d.add(Duration(hours: run ? 7 : 18));
        sessionRows.add(WorkoutSessionsCompanion.insert(
          day: key,
          title: run ? 'Easy run' : 'Push day',
          startedAt: start,
          endedAt: Value(start.add(const Duration(minutes: 55))),
        ));
      }
    }
    await db.batch((b) {
      b.insertAll(db.occurrences, outcomeRows);
      b.insertAll(db.waterLogs, waterRows);
      b.insertAll(db.mealLogs, mealRows);
      b.insertAll(db.focusSessions, focusRows);
      b.insertAll(db.workoutSessions, sessionRows);
    });
    await _until(today, () => today.occurrences.length == outcomeRows.length);
    await _until(water, () => water.logs.length == waterRows.length);
    await _until(meals, () => meals.logs.length == mealRows.length);
    await _until(prep, () => prep.focus.length == focusRows.length);
    await _until(training, () => training.sessions.length == sessionRows.length);
  }

  /// Saves finished reviews for the [count] weeks before the week of
  /// [before], newest first, with ratings, focus areas and intentions.
  Future<void> seedReviews(DateTime before, {int count = 4}) async {
    const notes = [
      (4, Area.protein, 'Reach 140 g of protein every day', 'Gym three times, water most days', 'Plan dinners with more protein'),
      (3, Area.water, 'Drink 3 L every day', 'Kept up my study', 'Start drinking earlier in the day'),
      (5, null, 'Lights out by 10:30 PM', 'Strong week all round', 'Nothing much, keep it going'),
      (2, Area.workout, 'Do all 3 planned workouts', 'Rested when I needed to', 'Lay out my kit the night before'),
    ];
    final monday = weekStart(before);
    for (var i = 0; i < count; i++) {
      final (rating, focus, intention, well, change) = notes[i % notes.length];
      final week = DateTime(monday.year, monday.month, monday.day - 7 * (i + 1));
      await reviews.repo.upsert(WeekReview(
        weekStart: week,
        rating: rating,
        wentWell: well,
        toChange: change,
        focus: focus,
        intention: intention,
        doneAt: DateTime(week.year, week.month, week.day + 6, 19, 40),
      ));
    }
    await _until(reviews, () => reviews.history.length >= count);
  }

  /// [home] with the app's scopes and theme around it, in the look of the
  /// clock's time of day, with text [textScale] times its usual size.
  /// Without [withReviews] the [ReviewScope] is left out, as in screens'
  /// tests that don't know about reviews.
  Widget wrap(Widget home, {ThemePack pack = ThemePack.livingSky, double textScale = 1, bool withReviews = true}) {
    final material = MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ojasTheme(pack, clock.phase.value),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home,
    );
    return ClockScope(
      clock: clock,
      child: AppScope(
        state: app,
        child: TodayScope(
          controller: today,
          child: withReviews ? ReviewScope(controller: reviews, child: material) : material,
        ),
      ),
    );
  }

  Future<void> close() async {
    reviews.dispose();
    today.dispose();
    prep.dispose();
    training.dispose();
    meals.dispose();
    water.dispose();
    clock.dispose();
    await app.db.close();
  }
}
