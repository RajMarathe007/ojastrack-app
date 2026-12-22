/// Data for the backup tests: something in every table, photos included,
/// helpers to compare two databases table by table, and a clock that stays
/// put.
library;

import 'package:drift/drift.dart';
import 'package:image/image.dart' as img;
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/photo_store.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/data/rows.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/domain/interview_types.dart';
import 'package:ojastrack/domain/prep_types.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/training_types.dart';

/// A clock that stays where a test puts it.
class TestClock extends OjasClock {
  TestClock(this.at);

  /// What [now] says.
  DateTime at;

  @override
  DateTime get now => at;
}

/// A small generated picture, kept through [PhotoStore] like a real one.
Future<String> addTestPhoto(OjasDatabase db, {int shade = 120, DateTime? at}) async {
  final picture = img.Image(width: 64, height: 48);
  img.fill(picture, color: img.ColorRgb8(shade, 90, 200));
  final prepared = await preparePhoto(img.encodeJpg(picture));
  return PhotoStore(db).add(prepared, kind: PhotoKind.progress, pose: BodyPose.front, at: at ?? DateTime(2026, 12, 21, 7));
}

/// Fills every table with at least one row, a soft-deleted one among them,
/// and returns the photo's id.
Future<String> fillEverything(OjasDatabase db) async {
  await db.into(db.profiles).insert(ProfilesCompanion.insert(
        name: 'Asha',
        weightKg: 68.5,
        heightCm: const Value(171),
        birthYear: const Value(1996),
        sex: const Value(Sex.female),
        goal: Goal.buildMuscle,
        activityLevel: ActivityLevel.moderate,
      ));
  final settings = SettingsRepository(db);
  await settings.set('theme_pack', 'aurora');
  await settings.set('steps_goal', '9000');
  await settings.set('lock_on', 'true');
  await settings.set('sync_token', 'phone-a');
  await settings.set('backup_auto', 'false');
  await settings.set('health_connected', 'true');
  await settings.set('alerts_asked', 'true');

  final walk = await db.into(db.activities).insertReturning(ActivitiesCompanion.insert(
        title: 'Morning walk',
        category: KCategory.routine,
        startMin: 7 * 60,
        durationMin: 30,
        repeat: RepeatKind.days,
        daysMask: const Value(DayMask.weekdays),
        note: const Value('Around the lake, then stretch'),
      ));
  await db.into(db.occurrences).insert(OccurrencesCompanion.insert(
        activityId: walk.id,
        day: '2026-12-21',
        status: OccurrenceStatus.done,
        completedAt: Value(DateTime(2026, 12, 21, 7, 32)),
      ));

  await db.into(db.waterLogs).insert(WaterLogsCompanion.insert(day: '2026-12-21', loggedAt: DateTime(2026, 12, 21, 9), ml: 300));
  await db.into(db.waterLogs).insert(WaterLogsCompanion.insert(
        day: '2026-12-21',
        loggedAt: DateTime(2026, 12, 21, 11),
        ml: 250,
        deletedAt: Value(DateTime(2026, 12, 21, 11, 5)),
      ));
  await db.into(db.mealLogs).insert(MealLogsCompanion.insert(
        day: '2026-12-21',
        loggedAt: DateTime(2026, 12, 21, 13, 10),
        slot: 'Lunch',
        description: 'Dal, rice and "paneer", extra salad',
        proteinG: 32,
        kcal: const Value(640),
      ));
  await db.into(db.savedMeals).insert(SavedMealsCompanion.insert(description: 'Protein shake', proteinG: 24));

  final plan = await db.into(db.workoutPlans).insertReturning(WorkoutPlansCompanion.insert(name: 'Push day'));
  await db.into(db.planExercises).insert(PlanExercisesCompanion.insert(
        planId: plan.id,
        position: 0,
        name: 'Bench press',
        kind: ExerciseKind.weighted,
        sets: 3,
        restSec: 90,
        reps: const Value(8),
        weightKg: const Value(40),
      ));
  final session = await db.into(db.workoutSessions).insertReturning(WorkoutSessionsCompanion.insert(
        day: '2026-12-21',
        title: 'Push day',
        startedAt: DateTime(2026, 12, 21, 18),
        endedAt: Value(DateTime(2026, 12, 21, 18, 50)),
        planId: Value(plan.id),
        feel: const Value(4),
      ));
  await db.into(db.setLogs).insert(SetLogsCompanion.insert(
        sessionId: session.id,
        exercise: 'Bench press',
        kind: ExerciseKind.weighted,
        position: 0,
        setIndex: 1,
        restSec: 90,
        reps: const Value(8),
        weightKg: const Value(42.5),
        done: const Value(true),
        doneAt: Value(DateTime(2026, 12, 21, 18, 6)),
      ));

  final track = await db.into(db.prepTracks).insertReturning(
        PrepTracksCompanion.insert(name: 'Go backend', status: TrackStatus.active),
      );
  final module = await db.into(db.prepModules).insertReturning(
        PrepModulesCompanion.insert(trackId: track.id, position: 0, title: 'Basics'),
      );
  final lesson = await db.into(db.prepLessons).insertReturning(PrepLessonsCompanion.insert(
        moduleId: module.id,
        trackId: track.id,
        position: 0,
        title: 'Variables',
        kind: LessonKind.lesson,
        ticks: const Value(Ticks.learned | Ticks.practised),
        notes: const Value('# Variables\n\nvar, := and zero values.'),
      ));
  await db.into(db.prepCards).insert(PrepCardsCompanion.insert(
        lessonId: lesson.id,
        position: 0,
        question: 'var or :=?',
        answer: ':= only inside functions.',
        lastResult: const Value(Recall.gotIt),
      ));
  await db.into(db.focusSessions).insert(FocusSessionsCompanion.insert(
        day: '2026-12-21',
        mode: FocusMode.learn,
        startedAt: DateTime(2026, 12, 21, 20),
        endedAt: Value(DateTime(2026, 12, 21, 20, 50)),
        plannedMin: 50,
        trackId: Value(track.id),
      ));
  await db.into(db.practiceLogs).insert(PracticeLogsCompanion.insert(
        day: '2026-12-21',
        loggedAt: DateTime(2026, 12, 21, 21),
        title: 'Two sum',
        difficulty: const Value(Difficulty.easy),
      ));
  await db.into(db.prepScores).insert(PrepScoresCompanion.insert(
        day: '2026-12-21',
        kind: ScoreKind.quiz,
        title: 'Basics quiz',
        score: 8,
        maxScore: 10,
      ));

  await db.into(db.bodyLogs).insert(
        BodyLogsCompanion.insert(day: '2026-12-21', loggedAt: DateTime(2026, 12, 21, 7), weightKg: 68.2),
      );
  final photo = await addTestPhoto(db);
  await db.into(db.healthDays).insert(HealthDaysCompanion.insert(
        day: '2026-12-21',
        readAt: DateTime(2026, 12, 21, 8),
        steps: const Value(7400),
        sleepMin: const Value(430),
      ));
  final job = await db.into(db.jobApplications).insertReturning(
        JobApplicationsCompanion.insert(company: 'Acme', role: 'Backend engineer', stage: AppStage.interviewing),
      );
  await db.into(db.interviewRounds).insert(InterviewRoundsCompanion.insert(
        applicationId: job.id,
        kind: RoundKind.systemDesign,
        result: RoundResult.upcoming,
        at: Value(DateTime(2026, 12, 28, 15)),
      ));
  await db.into(db.weeklyReviews).insert(WeeklyReviewsCompanion.insert(
        weekStart: '2026-12-14',
        score: const Value(78),
        wentWell: const Value('Slept on time'),
      ));
  return photo;
}

/// Every table's rows as [RowCodec] reads them, by table name; settings by
/// key (a restore keeps the phone's own first), and without the phone's own
/// unless [withDeviceSettings].
Future<Map<String, List<Map<String, Object?>>>> snapshot(OjasDatabase db, {bool withDeviceSettings = true}) async {
  final rows = RowCodec(db);
  final out = <String, List<Map<String, Object?>>>{};
  for (final t in rows.backupTables) {
    final list = await rows.read(t);
    out[t.actualTableName] = t.actualTableName != 'app_settings'
        ? list
        : ([
            for (final r in list)
              if (withDeviceSettings || !_deviceKey(r['key'] as String)) r,
          ]..sort((a, b) => (a['key'] as String).compareTo(b['key'] as String)));
  }
  return out;
}

bool _deviceKey(String key) =>
    key == 'alerts_asked' || ['lock_', 'sync_', 'backup_', 'health_'].any(key.startsWith);
