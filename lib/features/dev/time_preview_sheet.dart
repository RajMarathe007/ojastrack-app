import '../../domain/progress.dart' show Area, weekStart;
import '../../domain/week_review.dart' show WeekReview;
import '../figures/figures_gallery_screen.dart';
import '../health/health_screen.dart';
import '../review/review_cards.dart' show ReviewHistoryScreen;
import '../review/review_controller.dart';
import '../review/review_flow_screen.dart' show openWeekReview;
import '../voice/voice_sheet.dart' show showVoiceSheet;
import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../domain/interview_types.dart';
import '../../domain/interviews.dart';
import '../../domain/nutrition.dart';
import '../../domain/prep.dart';
import '../../domain/prep_library.dart';
import '../../domain/prep_types.dart';
import '../../domain/profile_enums.dart';
import '../../domain/schedule.dart';
import '../../domain/schedule_types.dart';
import '../../domain/settings.dart';
import '../../domain/training.dart';
import '../../domain/training_types.dart';
import '../../state/app_state.dart';
import '../alerts/alerts_screen.dart';
import '../alerts/reminder_sheet.dart';
import '../backup/backup_screen.dart';
import '../body/body_repository.dart';
import '../body/body_screen.dart';
import '../body/weigh_in_sheet.dart';
import '../interviews/interviews_controller.dart';
import '../interviews/interviews_screen.dart';
import '../interviews/mock_interview_screen.dart';
import '../masters/masters_screen.dart';
import '../meals/meal_sheets.dart';
import '../meals/targets_sheet.dart';
import '../plan/activity_editor.dart';
import '../prep/focus_screen.dart';
import '../prep/prep_controller.dart';
import '../prep/notes_reader.dart';
import '../prep/prep_log_sheets.dart';
import '../prep/revision_screen.dart';
import '../prep/prep_sheets.dart';
import '../prep/track_screen.dart';
import '../profile/profile_settings_screen.dart';
import '../sync/sync_screen.dart';
import '../today/data/today_controller.dart';
import '../today/data/today_models.dart';
import '../today/widgets/item_sheet.dart';
import '../train/session_screen.dart';
import '../train/train_sheets.dart';
import '../train/workout_editor.dart';
import '../water/water_sheets.dart';

import '../../core/format.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/time/ojas_clock.dart';
import '../../core/widgets/bits.dart';
import '../../core/widgets/glass_card.dart';
import 'emoji_gallery_screen.dart';

/// The time-preview tool is for development only; release builds hide it.
const kShowTimePreview = !kReleaseMode;

/// Debug builds can open a screen scrolled down: `?scroll=900`.
double devInitialScroll() =>
    kShowTimePreview ? double.tryParse(Uri.base.queryParameters['scroll'] ?? '') ?? 0 : 0;

/// Debug-only URL parameters for the Chrome preview:
/// `?time=18:20` preview a time, `?demo=1` create a sample profile with a
/// routine and some history (`?demo=empty`: profile only),
/// `?pack=aurora` pick a theme, `?open=settings`
/// open Profile & Settings, `?open=new` open the activity editor,
/// `?open=item` open today's first missed item, `?open=meal` the meal sheet,
/// `?open=targets` the protein calculator, `?open=workout` today's workout
/// (with `&done=3` ticking off its first three sets), `?open=summary` the
/// last workout's summary, `?open=editor` the first workout plan,
/// `?open=split` the training splits, `?open=track` the first study track,
/// `?open=lesson` its current lesson, `?open=library` the track library,
/// `?open=setup` the Go roadmap setup, `?open=import` the roadmap import,
/// `?open=start` the focus sheet, `?open=focus` a focus block (started
/// now), `?open=log` the study time log, `?open=revise` today's revision,
/// `?open=notes` the notes reader (`&find=slice` searching, `&quiz=1` in
/// quiz mode), `?open=importnotes` the notes
/// import, `?open=practice` / `?open=score` their logs, `?open=body` the
/// weight trend, `?open=weighin` the weigh-in sheet, `?open=backup` backup
/// and export, `?open=sync` cloud sync, `?open=interviews` the applications,
/// `?open=mock` a mock interview, `?open=whatsnew` the news sheet,
/// `?open=quote` the opening quote (it stays until tapped),
/// `?open=health` Samsung Health, `?open=emoji` the picture gallery,
/// `?open=figures` every exercise's figure, `?open=review` the week's
/// review, `?open=reviews` the past reviews, `?open=voice` voice logging,
/// `?open=masters` Masters (foods, your meals and more).
/// Onboarding also reads `?step=3`; the home screen reads `?tab=plan`,
/// Fuel reads `?view=meals`, and Progress reads `?range=year` and
/// `?open=day` (yesterday's day sheet).
void applyDevUrlParams(
  AppState app,
  OjasClock clock,
  GlobalKey<NavigatorState> navigator,
  TodayController today, {
  required PrepController prep,
  InterviewsController? interviews,
  ReviewController? reviews,
}) {
  if (!kShowTimePreview) return;
  final q = Uri.base.queryParameters;
  final time = q['time']?.split(':');
  if (time != null && time.length == 2) {
    final h = int.tryParse(time[0]), m = int.tryParse(time[1]);
    if (h != null && m != null) clock.previewAt((h * 60 + m).clamp(0, 1439));
  }

  var done = false;
  Future<void> onLoaded() async {
    if (done || !app.loaded || !today.loaded) return;
    done = true;
    app.removeListener(onLoaded);
    today.removeListener(onLoaded);
    if (q['demo'] != null) await _seedDemo(app, today, clock.now, withRoutine: q['demo'] != 'empty');
    if (q['demo'] != null && q['demo'] != 'empty') await _seedPrep(prep, today, clock.now);
    if (q['demo'] != null && q['demo'] != 'empty' && interviews != null) await _seedInterviews(interviews, clock.now);
    if (q['demo'] != null && q['demo'] != 'empty' && reviews != null) await _seedReview(reviews, clock.now);
    final pack = ThemePack.values.where((p) => p.name == q['pack']).firstOrNull;
    if (pack != null) await app.setThemePack(pack);
    final open = q['open'];
    if (open != null) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (open == 'settings') navigator.currentState?.push(ProfileSettingsScreen.route());
      if (open == 'alerts') navigator.currentState?.push(AlertsScreen.route());
      if (open == 'body') navigator.currentState?.push(BodyScreen.route());
      if (open == 'sync') navigator.currentState?.push(SyncScreen.route());
      if (open == 'interviews') navigator.currentState?.push(InterviewsScreen.route());
      if (open == 'mock') navigator.currentState?.push(MockInterviewScreen.route());
      if (open == 'backup') navigator.currentState?.push(BackupScreen.route());
      if (open == 'health') navigator.currentState?.push(HealthScreen.route());
      if (open == 'emoji') navigator.currentState?.push(EmojiGalleryScreen.route());
      if (open == 'figures') navigator.currentState?.push(FiguresGalleryScreen.route());
      if (open == 'reviews') navigator.currentState?.push(ReviewHistoryScreen.route());
      if (open == 'masters') navigator.currentState?.push(MastersScreen.route());
      final ctx = navigator.currentState?.overlay?.context;
      if (open == 'new' && ctx != null && ctx.mounted) showActivityEditor(ctx);
      if (open == 'review' && ctx != null && ctx.mounted) openWeekReview(ctx);
      if (open == 'voice' && ctx != null && ctx.mounted) showVoiceSheet(ctx, listenNow: false);
      if (open == 'remind' && ctx != null && ctx.mounted) showReminderSheet(ctx);
      if (open == 'water' && ctx != null && ctx.mounted) showWaterEntrySheet(ctx);
      if (open == 'weighin' && ctx != null && ctx.mounted) showWeighInSheet(ctx);
      if (open == 'meal' && ctx != null && ctx.mounted) showMealEntrySheet(ctx);
      if (open == 'targets' && ctx != null && ctx.mounted) showNutritionTargetsSheet(ctx);
      if (open == 'split' && ctx != null && ctx.mounted) showSplitPicker(ctx);
      if (open == 'library' && ctx != null && ctx.mounted) showTrackLibrary(ctx);
      if (open == 'setup' && ctx != null && ctx.mounted) showTrackSetup(ctx, goBackendTrack);
      if (open == 'import' && ctx != null && ctx.mounted) showRoadmapImport(ctx);
      final track = prep.currentTrack ?? prep.tracks.firstOrNull;
      if (open == 'track' && track != null) navigator.currentState?.push(TrackScreen.route(track.id));
      final lesson = prep.nextUp;
      if (open == 'lesson' && lesson != null && ctx != null && ctx.mounted) showLessonSheet(ctx, lesson.id);
      if (open == 'start' && ctx != null && ctx.mounted) showFocusStart(ctx, lesson: lesson);
      if (open == 'log' && ctx != null && ctx.mounted) showLogStudySheet(ctx);
      if (open == 'revise' && ctx != null && ctx.mounted) openRevision(ctx);
      if (open == 'importnotes' && track != null && ctx != null && ctx.mounted) showNotesImport(ctx, track.id);
      if (open == 'practice' && ctx != null && ctx.mounted) showPracticeSheet(ctx);
      if (open == 'score' && ctx != null && ctx.mounted) showScoreSheet(ctx);
      final withCards = [for (final t in prep.tracks) ...prep.itemsOf(t.id)].where((l) => prep.cardsOf(l.id).isNotEmpty).firstOrNull;
      if (q['quiz'] != null) await app.setReaderHideAnswers(q['quiz'] == '1');
      if (open == 'notes' && withCards != null) {
        navigator.currentState?.push(NotesReaderScreen.route(withCards.trackId, lessonId: withCards.id, search: q['find']));
      }
      if (open == 'focus') {
        await prep.startFocus(lesson: lesson, mode: suggestedMode(lesson, prep.todayKey));
        await waitForLive(prep);
        navigator.currentState?.push(FocusScreen.route());
      }
      final training = today.training;
      if (open == 'editor' && ctx != null && ctx.mounted && training.plans.isNotEmpty) {
        openWorkoutEditor(ctx, plan: training.plans.first);
      }
      if (open == 'summary' && training.finished.isNotEmpty) {
        navigator.currentState?.push(WorkoutSummaryScreen.route(training.finished.first.id));
      }
      if (open == 'workout') {
        final item = today.snapshot(clock.now).workout;
        final id = await today.startWorkout(activityId: item?.item.id);
        final n = int.tryParse(q['done'] ?? '') ?? 0;
        if (n > 0) {
          // An empty workout has no sets to tick.
          await _until(training, () => training.setsOf(id).isNotEmpty)
              .timeout(const Duration(seconds: 3), onTimeout: () {});
          for (final s in [for (final e in training.exercisesIn(id)) ...e.sets].take(n)) {
            await training.toggleSet(s);
          }
        }
        navigator.currentState?.push(SessionScreen.route(id));
      }
      if (open == 'item' && ctx != null && ctx.mounted) {
        // The first missed item, or else the first item of the day.
        final items = today.snapshot(clock.now).items;
        final view = items.where((v) => v.status == ItemStatus.missed).firstOrNull ?? items.firstOrNull;
        if (view != null) showItemSheet(ctx, view);
      }
    }
  }

  app.addListener(onLoaded);
  today.addListener(onLoaded);
}

/// A sample profile, plus the starter routine and ten days of history
/// unless [withRoutine] is false (`?demo=empty`).
/// Ten weeks of morning weigh-ins, slowly going down, with daily noise and
/// a few skipped days, so the trend and the Body screen have a story.
Future<void> _seedWeighIns(AppState app, DateTime now) async {
  final body = BodyRepository(app.db);
  if ((await body.all()).isNotEmpty) return;
  for (var i = 70; i >= 1; i--) {
    if (i % 6 == 3 || i % 11 == 5) continue;
    final at = DateTime(now.year, now.month, now.day - i, 7, 10 + i % 20);
    final noise = 0.35 * math.sin(i * 1.7) + 0.2 * math.cos(i * 0.9);
    final kg = 75.8 - (70 - i) * 0.045 + noise;
    await body.add(at: at, weightKg: double.parse(kg.toStringAsFixed(1)), waistCm: i % 7 == 0 ? 86 - (70 - i) * 0.04 : null);
  }
}

Future<void> _seedDemo(AppState app, TodayController today, DateTime now, {bool withRoutine = true}) async {
  if (app.needsOnboarding) {
    await app.createProfile(ProfilesCompanion.insert(
      name: 'Raj',
      weightKg: 72,
      heightCm: const Value(175),
      birthYear: Value(now.year - 29),
      sex: const Value(Sex.male),
      goal: Goal.buildMuscle,
      activityLevel: ActivityLevel.moderate,
    ));
  }
  await _seedWeighIns(app, now);
  if (!withRoutine || today.hasActivities) return;
  final created = DateTime(now.year, now.month, now.day - 10);
  await today.schedule.addAll([
    for (final a in starterRoutine(wakeMin: 390, sleepMin: 1350, activity: ActivityLevel.moderate))
      a.copyWith(createdAt: Value(created), updatedAt: Value(created)),
  ]);
  await _until(today, () => today.hasActivities);

  // Five good days in a row, then a weaker one before that.
  for (var i = 1; i <= 9; i++) {
    final day = DateTime(now.year, now.month, now.day - i);
    final plan = today.planOn(day);
    final skip = i == 6 ? plan.length ~/ 2 : (i.isEven ? 1 : 0);
    for (final p in plan.skip(skip)) {
      await today.schedule.setOutcome(p.activity.id, dateKey(day), status: OccurrenceStatus.done);
    }
  }
  // Today: everything that has ended is done, except one item left to miss.
  final nowMin = now.hour * 60 + now.minute;
  final past = today.planOn(now).where((p) => p.endMin <= nowMin).toList();
  for (final (i, p) in past.indexed) {
    if (i == 1) continue;
    await today.schedule.setOutcome(p.activity.id, today.todayKey, status: OccurrenceStatus.done);
  }
  // Water: today so far, and three weeks of mostly good days.
  const drinks = [500, 250, 250, 350, 500, 250, 250, 500, 350, 250];
  final water = today.water;
  var i = 0;
  for (var m = 400; m <= nowMin; m += 105) {
    await water.add(drinks[i++ % drinks.length], minute: m);
  }
  const pattern = [1.05, 0.9, 1.1, 1.0, 0.75, 1.15, 0.6, 1.0, 0.95, 1.05, 0.5, 1.0, 1.1, 0.85, 1.0, 0.7, 1.05, 0.9, 1.0, 0.8];
  for (var d = 1; d <= pattern.length; d++) {
    final day = DateTime(now.year, now.month, now.day - d);
    final goal = (2500 * pattern[d - 1]).round();
    var total = 0, j = d;
    for (var m = 400; total < goal && m < 1300; m += 95) {
      final ml = drinks[j++ % drinks.length];
      await water.add(ml, day: day, minute: m);
      total += ml;
    }
  }
  await _seedMeals(today, now);
  await _seedTraining(today, now);
}

/// The Go roadmap, a little way into Module 2, with DSA up next, an
/// evening study block and two weeks of study time.
/// A few made-up applications: one with a technical round tomorrow morning,
/// so Today and Prep show what an interview looks like.
/// Last week's review, done, so Today shows its focus and Progress its card.
Future<void> _seedReview(ReviewController rv, DateTime now) async {
  await _until(rv, () => rv.loaded);
  if (rv.reviews.isNotEmpty) return;
  final monday = weekStart(now);
  await rv.save(
    WeekReview(
      weekStart: DateTime(monday.year, monday.month, monday.day - 7),
      rating: 4,
      wentWell: 'Water most days, and the morning study block held.',
      toChange: 'Wind down by 10:30 so mornings stay easy.',
      focus: Area.protein,
      intention: 'Protein at breakfast every day.',
    ),
    finish: true,
  );
}

Future<void> _seedInterviews(InterviewsController iv, DateTime now) async {
  await _until(iv, () => iv.loaded);
  if (iv.applications.isNotEmpty) return;
  String day(int offset) => dateKey(DateTime(now.year, now.month, now.day + offset));
  final northwind = await iv.addApplication(ApplicationDraft(
    company: 'Northwind Labs',
    role: 'Backend Engineer (Go)',
    stage: AppStage.applied,
    appliedDay: day(-12),
    source: 'Referral',
    location: 'Remote',
  ));
  await iv.addApplication(ApplicationDraft(
    company: 'Bluefin Systems',
    role: 'Platform Engineer',
    appliedDay: day(-5),
    source: 'Careers page',
  ));
  await iv.addApplication(const ApplicationDraft(company: 'Acme Cloud', role: 'SDE II', stage: AppStage.wishlist));
  await _until(iv, () => iv.applicationById(northwind) != null);
  final app = iv.applicationById(northwind)!;
  await iv.addRound(app, RoundDraft(
    kind: RoundKind.phone,
    at: DateTime(now.year, now.month, now.day - 6, 16),
    durationMin: 30,
    result: RoundResult.passed,
  ));
  await iv.addRound(app, RoundDraft(
    kind: RoundKind.technical,
    at: DateTime(now.year, now.month, now.day + 1, 11),
    topics: 'Goroutines, channels, context, REST API design',
    withWhom: 'Two engineers',
  ));
}

Future<void> _seedPrep(PrepController prep, TodayController today, DateTime now) async {
  await _until(prep, () => prep.loaded);
  if (prep.tracks.isNotEmpty) return;
  final id = await prep.addTemplate(goBackendTrack, startAt: 15);
  await _until(prep, () => prep.currentLesson(id) != null);
  final current = prep.currentLesson(id)!;
  await prep.toggleTick(current, Ticks.learned);
  await prep.addTemplate(trackTemplates[1]);
  await _until(prep, () => prep.tracks.length == 2);

  if (!today.activities.any(isStudyActivity)) {
    await today.addActivity(ActivitiesCompanion.insert(
      title: 'Go study',
      category: KCategory.focus,
      iconKey: const Value('study'),
      startMin: 20 * 60 + 30,
      durationMin: 90,
      repeat: RepeatKind.days,
      daysMask: const Value(DayMask.everyDay),
    ));
  }
  const minutes = [95, 60, 120, 0, 80, 100, 45, 90, 70, 0, 110, 90, 60, 85];
  final d = dayOf(now);
  for (final (i, m) in minutes.indexed) {
    if (m > 0) await prep.logTime(day: DateTime(d.year, d.month, d.day - i - 1), minutes: m);
  }
  await prep.logTime(day: d, minutes: 35, lesson: current);

  // Sample notes with interview cards, and a few lessons due today.
  await prep.importNotes(id, _demoNotes);
  await _until(prep, () => prep.cardCount > 0);
  final due = {'Variables', 'Constants', 'Zero values', 'Arrays'};
  await prep.repo.updateLessons({
    for (final l in prep.itemsOf(id))
      if (due.contains(l.title)) l.id: PrepLessonsCompanion(nextReview: Value(dateKey(d))),
  });
  for (final (title, level) in const [('Two Sum', Difficulty.easy), ('Rotate array', Difficulty.medium), ('Merge intervals', Difficulty.medium)]) {
    await prep.addPractice(title: title, difficulty: level, link: 'https://example.com/${title.toLowerCase().replaceAll(' ', '-')}');
  }
  final m1 = prep.modulesOf(id).first;
  for (final (i, s) in const [62.0, 70.0, 68.0, 81.0].indexed) {
    await prep.addScore(
      kind: i == 3 ? ScoreKind.assessment : ScoreKind.quiz,
      title: i == 3 ? 'Module 1 assessment' : 'Basics quiz ${i + 1}',
      score: s,
      maxScore: 100,
      moduleId: m1.id,
    );
  }
}

/// Made-up notes in the usual shape: modules, lessons and interview questions.
const _demoNotes = '''
# MODULE 1 — GO BASICS

# LESSON 2 — Variables

Declared with var, or := inside functions. Types are fixed at compile time.

### Q1. What is the difference between var and :=?

var works at package level and lets you leave out the value; := declares and assigns inside functions only.

### Q2. Can you redeclare a variable with :=?

Only if at least one new variable is on the left, in the same scope.

# LESSON 3 — Constants

Constants are evaluated at compile time; iota counts up inside a const block.

**Q: What is iota?**
A counter that starts at 0 in each const block and goes up by one per line.

# LESSON 5 — Zero values

Every type has a zero value: 0, "", false, nil.

**Q: What is the zero value of a slice?**
nil, with length 0. You can append to it.

# MODULE 2 — COLLECTIONS

# LESSON 1 — Arrays

Arrays have a fixed length that is part of their type, and they are copied on assignment.

```go
a := [3]int{1, 2, 3}
b := a // a full copy
```

### Q1. Why are arrays rarely used directly?

Their size is part of the type and they copy by value; slices are more flexible.

### Q2. Is [3]int the same type as [4]int?

No. The length is part of the type, so they are different types.
''';

/// A Push · Pull · Legs week in place of the starter workout, and three
/// weeks of sessions that get a little stronger every week.
Future<void> _seedTraining(TodayController today, DateTime now) async {
  final training = today.training;
  await _until(training, () => training.loaded);
  await training.applySplit(splitTemplates.firstWhere((t) => t.id == 'ppl3'), activities: today.activities);
  await _until(training, () => training.plans.length == 3 && training.exercisesOf(training.plans.last.id).length > 4);
  final created = DateTime(now.year, now.month, now.day - 22);
  for (final p in training.plans) {
    await today.schedule.update(p.activityId!, ActivitiesCompanion(createdAt: Value(created)));
  }
  const base = <String, double>{
    'Bench press': 55, 'Overhead press': 35, 'Incline dumbbell press': 18, 'Lateral raise': 8,
    'Triceps pushdown': 25, 'Deadlift': 90, 'Seated cable row': 45, 'Face pull': 15, 'Bicep curl': 10,
    'Back squat': 70, 'Romanian deadlift': 60, 'Leg press': 120, 'Leg curl': 35, 'Calf raise': 60,
  };
  final byDay = {1: 'Push day', 3: 'Pull day', 5: 'Leg day'};
  for (var d = 21; d >= 1; d--) {
    final day = DateTime(now.year, now.month, now.day - d);
    final plan = training.plans.where((p) => p.name == byDay[day.weekday]).firstOrNull;
    if (plan == null || d == 12) continue; // one missed Wednesday
    final week = (21 - d) ~/ 7; // 0, 1, 2: a little stronger each week
    final start = day.add(Duration(minutes: 18 * 60 + 5 + d % 4));
    final sets = <SetLogsCompanion>[];
    var at = start;
    for (final (i, e) in training.exercisesOf(plan.id).indexed) {
      final info = ExerciseDraft.forName(e.name);
      for (var n = 0; n < e.sets; n++) {
        at = at.add(Duration(seconds: 40 + e.restSec));
        final short = week == 2 && e.name == 'Overhead press' && n == 2; // one tough set
        sets.add(SetLogsCompanion.insert(
          sessionId: '',
          exercise: e.name,
          kind: e.kind,
          position: i,
          setIndex: n,
          reps: Value(switch (e.kind) {
            ExerciseKind.timed => null,
            ExerciseKind.bodyweight => (e.reps ?? 8) - 2 + week - (n == 2 && week < 2 ? 1 : 0),
            ExerciseKind.weighted => (e.reps ?? 8) - (short ? 2 : 0),
          }),
          weightKg: Value(e.kind == ExerciseKind.weighted ? (base[e.name] ?? 20) + week * info.stepKg : null),
          seconds: Value(e.kind == ExerciseKind.timed ? (e.seconds ?? 45) - 5 + week * 5 : null),
          restSec: e.restSec,
          done: const Value(true),
          doneAt: Value(at),
        ));
      }
    }
    await training.repo.startSession(
      WorkoutSessionsCompanion.insert(
        day: dateKey(day),
        planId: Value(plan.id),
        activityId: Value(plan.activityId),
        title: plan.name,
        startedAt: start,
        endedAt: Value(at.add(const Duration(minutes: 2))),
        feel: Value(3 + (d % 3)),
      ),
      sets,
    );
    await today.schedule.setOutcome(plan.activityId!, dateKey(day), status: OccurrenceStatus.done);
  }
}

/// Three weeks of typical meals (some days short of the protein target) and
/// a few saved meals.
Future<void> _seedMeals(TodayController today, DateTime now) async {
  MealValues meal(String slot, String text, int p, int c, int f, int kcal) =>
      MealValues(slot: slot, description: text, proteinG: p, carbsG: c, fatG: f, kcal: kcal);
  final menu = <(int, List<MealValues>)>[
    (450, [
      meal('Breakfast', 'Oats with milk and 1 scoop whey', 38, 45, 10, 420),
      meal('Breakfast', '3 eggs and 2 slices whole wheat toast', 26, 28, 15, 370),
      meal('Breakfast', '2 besan chilla with curd', 21, 50, 18, 430),
    ]),
    (790, [
      meal('Lunch', '2 roti, dal and paneer sabzi', 33, 75, 30, 690),
      meal('Lunch', '150g grilled chicken and rice', 51, 42, 6, 440),
      meal('Lunch', 'Rajma chawal with curd', 21, 75, 8, 470),
    ]),
    (1000, [
      meal('Snack', 'Greek yogurt + 10 almonds', 17, 8, 8, 180),
      meal('Snack', 'Roasted chana and buttermilk', 12, 30, 5, 220),
    ]),
    (1155, [meal('Post-workout', 'Whey shake', 24, 3, 2, 120)]),
    (1225, [
      meal('Dinner', 'Chicken curry with 2 roti', 37, 40, 22, 520),
      meal('Dinner', 'Paneer bhurji and 2 roti', 31, 38, 26, 510),
      meal('Dinner', 'Dal khichdi with curd', 17, 60, 10, 390),
    ]),
  ];
  final meals = today.meals;
  final nowMin = now.hour * 60 + now.minute;
  for (var d = 20; d >= 0; d--) {
    final day = DateTime(now.year, now.month, now.day - d);
    final training = const {1, 3, 5}.contains(day.weekday);
    for (final (i, (minute, options)) in menu.indexed) {
      if (d == 0 && minute > nowMin) break;
      if (options.first.slot == 'Post-workout' && !training) continue;
      if (d % 7 == 3 && i == 2) continue; // a skipped snack now and then
      await meals.add(options[(d + i) % options.length], day: day, minute: minute + (d * 7) % 20);
    }
  }
  for (final text in ['Oats with milk and 1 scoop whey', 'Whey shake', '150g grilled chicken and rice']) {
    final v = menu.expand((m) => m.$2).firstWhere((m) => m.description == text);
    await meals.save(v);
  }
}

/// Completes once [test] passes, checking whenever [l] notifies.
Future<void> _until(Listenable l, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  l.addListener(check);
  await done.future;
  l.removeListener(check);
}

void showTimePreviewSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.2),
      builder: (_) => const _TimePreviewSheet(),
    );

class _TimePreviewSheet extends StatefulWidget {
  const _TimePreviewSheet();

  @override
  State<_TimePreviewSheet> createState() => _TimePreviewSheetState();
}

class _TimePreviewSheetState extends State<_TimePreviewSheet> {
  static const _maxMinute = 1425.0; // 11:45 PM, so the slider steps by 15 min.
  static const _presets = [
    ('Dawn', 400),
    ('Morning', 615),
    ('Afternoon', 905),
    ('Dusk', 1085),
    ('Night', 1335),
  ];

  late double _minute;

  @override
  void initState() {
    super.initState();
    final now = ClockScope.of(context).now;
    _minute = (now.hour * 60 + now.minute).toDouble().clamp(0, _maxMinute);
  }

  void _set(int minute) {
    setState(() => _minute = minute.toDouble());
    ClockScope.of(context).previewAt(minute);
  }

  @override
  Widget build(BuildContext context) {
    final k = context.k;
    final m = _minute.round();
    final clock = ClockScope.of(context);
    final real = DateTime.now();
    final phase = clock.phaseAt(DateTime(real.year, real.month, real.day, m ~/ 60, m % 60));
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + MediaQuery.paddingOf(context).bottom),
      child: GlassCard(
        radius: 28,
        blur: 28,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SheetHandle(),
            const SizedBox(height: 14),
            Text('Preview time of day',
                style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text('See how OjasTrack adapts through the day. Debug builds only.',
                style: context.text.bodySmall?.copyWith(color: k.inkMuted)),
            const SizedBox(height: 18),
            Row(
              children: [
                Icon(phase.icon, color: k.glow),
                const SizedBox(width: 8),
                Text(phase.label, style: context.text.titleMedium),
                const Spacer(),
                Text(fmtMinutes(m), style: numberStyle(context, 26)),
              ],
            ),
            Slider(
              value: _minute,
              max: _maxMinute,
              divisions: 95,
              onChanged: (v) => _set(v.round()),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, minute) in _presets)
                  PillButton(label: label, color: k.glow, onTap: () => _set(minute)),
                PillButton(
                  label: 'Back to live',
                  icon: Icons.restart_alt_rounded,
                  color: k.glow,
                  filled: true,
                  onTap: () {
                    ClockScope.of(context).resetPreview();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
