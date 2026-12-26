import 'package:drift/drift.dart';

import '../domain/nutrition.dart';
import '../domain/schedule_types.dart';
import '../domain/settings.dart';
import '../domain/training.dart';
import 'db/database.dart';
import 'masters_repository.dart';

class ProfileRepository {
  ProfileRepository(this._db);

  final OjasDatabase _db;

  /// The single local profile, or null before onboarding.
  Stream<ProfileRow?> watch() => (_db.select(_db.profiles)
        ..where((p) => p.deletedAt.isNull())
        ..orderBy([(p) => OrderingTerm.asc(p.createdAt)])
        ..limit(1))
      .watchSingleOrNull();

  Future<void> create(ProfilesCompanion profile) => _db.into(_db.profiles).insert(profile);

  Future<void> update(String id, ProfilesCompanion changes) =>
      (_db.update(_db.profiles)..where((p) => p.id.equals(id)))
          .write(changes.copyWith(updatedAt: Value(DateTime.now())));
}

class SettingsRepository {
  SettingsRepository(this._db);

  final OjasDatabase _db;

  Stream<KSettings> watch() => _db.select(_db.appSettings).watch().map(
        (rows) => KSettings.fromMap({for (final r in rows) r.key: r.value}),
      );

  Future<void> set(String key, String value) => _db.into(_db.appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: key, value: value, updatedAt: Value(DateTime.now())),
      );

  /// Saves several settings in one write, so they change together.
  Future<void> setAll(Map<String, String> values) => _db.batch((b) {
        final now = DateTime.now();
        b.insertAllOnConflictUpdate(_db.appSettings, [
          for (final MapEntry(:key, :value) in values.entries)
            AppSettingsCompanion.insert(key: key, value: value, updatedAt: Value(now)),
        ]);
      });
}

class ScheduleRepository {
  ScheduleRepository(this._db);

  final OjasDatabase _db;

  /// Every saved activity that is not deleted, active or paused.
  Stream<List<ActivityRow>> watchActivities() => (_db.select(_db.activities)
        ..where((a) => a.deletedAt.isNull())
        ..orderBy([(a) => OrderingTerm.asc(a.startMin), (a) => OrderingTerm.asc(a.title)]))
      .watch();

  /// Outcomes on days from [fromDay] ("yyyy-mm-dd") onwards.
  Stream<List<OccurrenceRow>> watchOccurrences(String fromDay) => (_db.select(_db.occurrences)
        ..where((o) => o.deletedAt.isNull() & o.day.isBiggerOrEqualValue(fromDay)))
      .watch();

  Future<String> add(ActivitiesCompanion activity) async {
    final row = await _db.into(_db.activities).insertReturning(activity);
    return row.id;
  }

  Future<void> addAll(List<ActivitiesCompanion> activities) =>
      _db.batch((b) => b.insertAll(_db.activities, activities));

  /// Adds [activities], their ids set, all together or not at all. Those
  /// whose ids are in [skip] start after [day] ("yyyy-mm-dd"): that day
  /// shows them as moved, as when their time there has already passed.
  Future<void> addAllSkipping(
    List<ActivitiesCompanion> activities, {
    required String day,
    Set<String> skip = const {},
  }) =>
      _db.batch((b) {
        b.insertAll(_db.activities, activities);
        b.insertAll(_db.occurrences, [
          for (final id in skip) OccurrencesCompanion.insert(activityId: id, day: day, status: OccurrenceStatus.moved),
        ]);
      });

  /// Deletes the activities [ids] and what was recorded for them, at one
  /// time: how adding them in one go is taken back.
  Future<void> deleteAll(List<String> ids) {
    final at = DateTime.now();
    return _db.transaction(() async {
      await (_db.update(_db.activities)..where((a) => a.id.isIn(ids) & a.deletedAt.isNull()))
          .write(ActivitiesCompanion(deletedAt: Value(at), updatedAt: Value(at)));
      await (_db.update(_db.occurrences)..where((o) => o.activityId.isIn(ids) & o.deletedAt.isNull()))
          .write(OccurrencesCompanion(deletedAt: Value(at), updatedAt: Value(at)));
    });
  }

  Future<void> update(String id, ActivitiesCompanion changes) =>
      (_db.update(_db.activities)..where((a) => a.id.equals(id)))
          .write(changes.copyWith(updatedAt: Value(DateTime.now())));

  /// Soft delete, so a future sync can tell other devices.
  Future<void> delete(String id) => update(id, ActivitiesCompanion(deletedAt: Value(DateTime.now())));

  /// Records what happened to [activityId] on [day], replacing any earlier outcome.
  Future<void> setOutcome(
    String activityId,
    String day, {
    required OccurrenceStatus status,
    int? startMin,
    String? movedToDay,
  }) async {
    final now = DateTime.now();
    final existing = await (_db.select(_db.occurrences)
          ..where((o) => o.activityId.equals(activityId) & o.day.equals(day)))
        .getSingleOrNull();
    final values = OccurrencesCompanion(
      status: Value(status),
      startMin: Value(startMin),
      movedToDay: Value(movedToDay),
      completedAt: Value(status == OccurrenceStatus.done ? now : null),
      deletedAt: const Value(null),
      updatedAt: Value(now),
    );
    if (existing == null) {
      await _db.into(_db.occurrences).insert(values.copyWith(
            activityId: Value(activityId),
            day: Value(day),
          ));
    } else {
      await (_db.update(_db.occurrences)..where((o) => o.id.equals(existing.id))).write(values);
    }
  }

  /// Back to "as planned" for that day.
  Future<void> clearOutcome(String activityId, String day) =>
      (_db.update(_db.occurrences)..where((o) => o.activityId.equals(activityId) & o.day.equals(day)))
          .write(OccurrencesCompanion(deletedAt: Value(DateTime.now()), updatedAt: Value(DateTime.now())));

  /// Moves one day's [activity] to [toDay] at [startMin]: that day shows it as
  /// moved, and a one-time copy appears on the new day.
  Future<void> moveToDay(ActivityRow activity, String fromDay, String toDay, int startMin) =>
      _db.transaction(() async {
        await setOutcome(activity.id, fromDay, status: OccurrenceStatus.moved, movedToDay: toDay);
        await add(ActivitiesCompanion.insert(
          title: activity.title,
          category: activity.category,
          iconKey: Value(activity.iconKey),
          note: Value(activity.note),
          startMin: startMin,
          durationMin: activity.durationMin,
          repeat: RepeatKind.once,
          onceDay: Value(toDay),
        ));
      });
}

class WaterRepository {
  WaterRepository(this._db);

  final OjasDatabase _db;

  /// Logs on days from [fromDay] ("yyyy-mm-dd") onwards, oldest first.
  Stream<List<WaterLogRow>> watchSince(String fromDay) => (_db.select(_db.waterLogs)
        ..where((w) => w.deletedAt.isNull() & w.day.isBiggerOrEqualValue(fromDay))
        ..orderBy([(w) => OrderingTerm.asc(w.loggedAt)]))
      .watch();

  Future<String> add(String day, int ml, DateTime at) async {
    final row = await _db.into(_db.waterLogs).insertReturning(
          WaterLogsCompanion.insert(day: day, loggedAt: at, ml: ml),
        );
    return row.id;
  }

  Future<void> update(String id, {required int ml, required DateTime at}) =>
      (_db.update(_db.waterLogs)..where((w) => w.id.equals(id))).write(WaterLogsCompanion(
        ml: Value(ml),
        loggedAt: Value(at),
        updatedAt: Value(DateTime.now()),
      ));

  Future<void> remove(String id) => (_db.update(_db.waterLogs)..where((w) => w.id.equals(id)))
      .write(WaterLogsCompanion(deletedAt: Value(DateTime.now()), updatedAt: Value(DateTime.now())));

  Future<void> restore(String id) => (_db.update(_db.waterLogs)..where((w) => w.id.equals(id)))
      .write(WaterLogsCompanion(deletedAt: const Value(null), updatedAt: Value(DateTime.now())));
}

class MealRepository {
  MealRepository(this._db);

  final OjasDatabase _db;

  /// Meals on days from [fromDay] ("yyyy-mm-dd") onwards, oldest first.
  Stream<List<MealLogRow>> watchSince(String fromDay) => (_db.select(_db.mealLogs)
        ..where((m) => m.deletedAt.isNull() & m.day.isBiggerOrEqualValue(fromDay))
        ..orderBy([(m) => OrderingTerm.asc(m.loggedAt)]))
      .watch();

  Stream<List<SavedMealRow>> watchSaved() => (_db.select(_db.savedMeals)
        ..where((s) => s.deletedAt.isNull())
        ..orderBy([(s) => OrderingTerm.asc(s.description)]))
      .watch();

  Future<String> add(String day, DateTime at, MealValues v) async {
    final row = await _db.into(_db.mealLogs).insertReturning(MealLogsCompanion.insert(
          day: day,
          loggedAt: at,
          slot: v.slot,
          description: v.description,
          proteinG: v.proteinG,
          carbsG: Value(v.carbsG),
          fatG: Value(v.fatG),
          kcal: Value(v.kcal),
        ));
    return row.id;
  }

  Future<void> update(String id, String day, DateTime at, MealValues v) =>
      (_db.update(_db.mealLogs)..where((m) => m.id.equals(id))).write(MealLogsCompanion(
        day: Value(day),
        loggedAt: Value(at),
        slot: Value(v.slot),
        description: Value(v.description),
        proteinG: Value(v.proteinG),
        carbsG: Value(v.carbsG),
        fatG: Value(v.fatG),
        kcal: Value(v.kcal),
        updatedAt: Value(DateTime.now()),
      ));

  Future<void> remove(String id) => (_db.update(_db.mealLogs)..where((m) => m.id.equals(id)))
      .write(MealLogsCompanion(deletedAt: Value(DateTime.now()), updatedAt: Value(DateTime.now())));

  Future<void> restore(String id) => (_db.update(_db.mealLogs)..where((m) => m.id.equals(id)))
      .write(MealLogsCompanion(deletedAt: const Value(null), updatedAt: Value(DateTime.now())));

  Future<String> save(MealValues v) async {
    final row = await _db.into(_db.savedMeals).insertReturning(SavedMealsCompanion.insert(
          description: v.description,
          slot: Value(v.slot),
          proteinG: v.proteinG,
          carbsG: Value(v.carbsG),
          fatG: Value(v.fatG),
          kcal: Value(v.kcal),
        ));
    return row.id;
  }

  /// New numbers for the saved meal [id]; its name and usual slot stay.
  Future<void> updateSavedNumbers(String id, MealValues v) =>
      (_db.update(_db.savedMeals)..where((s) => s.id.equals(id))).write(SavedMealsCompanion(
        proteinG: Value(v.proteinG),
        carbsG: Value(v.carbsG),
        fatG: Value(v.fatG),
        kcal: Value(v.kcal),
        updatedAt: Value(DateTime.now()),
      ));

  /// Whether the saved meal [id] is made of foods, so its numbers come
  /// from them (Masters › My meals).
  Future<bool> isMadeOfFoods(String id) async => (await (_db.select(_db.savedMealParts)
            ..where((p) => p.savedMealId.equals(id) & p.deletedAt.isNull())
            ..limit(1))
          .get())
      .isNotEmpty;

  /// Deletes the saved meal [id] the way Masters does, so a meal made of
  /// foods goes with its parts.
  Future<void> unsave(String id) => MastersRepository(_db).deleteSavedMeal(id);

  /// Brings back the saved meal [id] with the parts deleted with it. Parts
  /// it lost before then stay deleted.
  Future<void> resave(String id) async {
    final at = (await (_db.select(_db.savedMeals)..where((s) => s.id.equals(id))).getSingleOrNull())?.deletedAt;
    if (at != null) await MastersRepository(_db).restoreSavedMeal(id, at);
  }
}

/// Workout plans with their exercises, and the sessions and sets you log.
class TrainingRepository {
  TrainingRepository(this._db);

  final OjasDatabase _db;

  Stream<List<WorkoutPlanRow>> watchPlans() => (_db.select(_db.workoutPlans)
        ..where((p) => p.deletedAt.isNull())
        ..orderBy([(p) => OrderingTerm.asc(p.position), (p) => OrderingTerm.asc(p.createdAt)]))
      .watch();

  Stream<List<PlanExerciseRow>> watchPlanExercises() => (_db.select(_db.planExercises)
        ..where((e) => e.deletedAt.isNull())
        ..orderBy([(e) => OrderingTerm.asc(e.position)]))
      .watch();

  /// Sessions from [fromDay] ("yyyy-mm-dd") onwards, oldest first.
  Stream<List<SessionRow>> watchSessions(String fromDay) => (_db.select(_db.workoutSessions)
        ..where((s) => s.deletedAt.isNull() & s.day.isBiggerOrEqualValue(fromDay))
        ..orderBy([(s) => OrderingTerm.asc(s.startedAt)]))
      .watch();

  /// Every set you have logged (records compare against all of them).
  Stream<List<SetLogRow>> watchSets() => (_db.select(_db.setLogs)
        ..where((s) => s.deletedAt.isNull())
        ..orderBy([(s) => OrderingTerm.asc(s.position), (s) => OrderingTerm.asc(s.setIndex)]))
      .watch();

  DateTime get _now => DateTime.now();

  /// [t] to the second, as the database keeps times, so the time of a
  /// delete finds exactly the rows deleted with it.
  static DateTime _toSecond(DateTime t) => DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch ~/ 1000 * 1000);

  /// Runs [work] in one transaction: all of its writes happen, or none.
  Future<T> transaction<T>(Future<T> Function() work) => _db.transaction(work);

  /// Creates or updates a plan and replaces its exercises with [exercises]
  /// (kept ones by id, removed ones soft-deleted). Returns the plan id.
  Future<String> savePlan({
    String? id,
    required String name,
    required String? activityId,
    String? iconKey,
    int? position,
    required List<ExerciseDraft> exercises,
  }) =>
      _db.transaction(() async {
        final now = _now;
        final String planId;
        if (id == null) {
          planId = (await _db.into(_db.workoutPlans).insertReturning(WorkoutPlansCompanion.insert(
            name: name,
            activityId: Value(activityId),
            iconKey: Value(iconKey),
            position: Value(position ?? 0),
          )))
              .id;
        } else {
          planId = id;
          await (_db.update(_db.workoutPlans)..where((p) => p.id.equals(id))).write(WorkoutPlansCompanion(
            name: Value(name),
            activityId: Value(activityId),
            iconKey: Value(iconKey),
            updatedAt: Value(now),
          ));
        }
        final keep = {for (final e in exercises) if (e.id != null) e.id!};
        await (_db.update(_db.planExercises)
              ..where((e) => e.planId.equals(planId) & e.deletedAt.isNull() & e.id.isNotIn(keep)))
            .write(PlanExercisesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
        for (final (i, e) in exercises.indexed) {
          final values = PlanExercisesCompanion(
            planId: Value(planId),
            position: Value(i),
            name: Value(e.name),
            kind: Value(e.kind),
            sets: Value(e.sets),
            reps: Value(e.reps),
            weightKg: Value(e.weightKg),
            seconds: Value(e.seconds),
            restSec: Value(e.restSec),
            updatedAt: Value(now),
          );
          if (e.id == null) {
            await _db.into(_db.planExercises).insert(values);
          } else {
            await (_db.update(_db.planExercises)..where((x) => x.id.equals(e.id!))).write(values);
          }
        }
        return planId;
      });

  /// Soft-deletes a plan, its exercises and, when given, its activity in
  /// your schedule, all at one time; returns that time for [restorePlan].
  /// Exercises it lost before keep the time they were deleted at.
  Future<DateTime> deletePlan(String id, {String? activityId}) => _db.transaction(() async {
        final at = _toSecond(_now);
        await (_db.update(_db.planExercises)..where((e) => e.planId.equals(id) & e.deletedAt.isNull()))
            .write(PlanExercisesCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        await (_db.update(_db.workoutPlans)..where((p) => p.id.equals(id)))
            .write(WorkoutPlansCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        if (activityId != null) {
          await (_db.update(_db.activities)..where((a) => a.id.equals(activityId) & a.deletedAt.isNull()))
              .write(ActivitiesCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        }
        return at;
      });

  /// Brings back a plan deleted at [at], and the exercises and activity
  /// deleted with it. What went before then stays deleted.
  Future<void> restorePlan(String id, DateTime at, {String? activityId}) => _db.transaction(() async {
        final when = _toSecond(at), now = _now;
        await (_db.update(_db.planExercises)..where((e) => e.planId.equals(id) & e.deletedAt.equals(when)))
            .write(PlanExercisesCompanion(deletedAt: const Value(null), updatedAt: Value(now)));
        await (_db.update(_db.workoutPlans)..where((p) => p.id.equals(id)))
            .write(WorkoutPlansCompanion(deletedAt: const Value(null), updatedAt: Value(now)));
        if (activityId != null) {
          await (_db.update(_db.activities)..where((a) => a.id.equals(activityId) & a.deletedAt.equals(when)))
              .write(ActivitiesCompanion(deletedAt: const Value(null), updatedAt: Value(now)));
        }
      });

  /// Writes new places in your list for plans, by id, stamped together.
  Future<void> setPlanPositions(Map<String, int> positions) => _db.transaction(() async {
        final now = _now;
        for (final e in positions.entries) {
          await (_db.update(_db.workoutPlans)..where((p) => p.id.equals(e.key)))
              .write(WorkoutPlansCompanion(position: Value(e.value), updatedAt: Value(now)));
        }
      });

  /// Starts a session with its sets laid out (not done yet).
  Future<String> startSession(WorkoutSessionsCompanion session, List<SetLogsCompanion> sets) =>
      _db.transaction(() async {
        final id = (await _db.into(_db.workoutSessions).insertReturning(session)).id;
        await _db.batch((b) => b.insertAll(_db.setLogs, [for (final s in sets) s.copyWith(sessionId: Value(id))]));
        return id;
      });

  Future<String> addSet(SetLogsCompanion set) async => (await _db.into(_db.setLogs).insertReturning(set)).id;

  Future<void> addSets(List<SetLogsCompanion> sets) => _db.batch((b) => b.insertAll(_db.setLogs, sets));

  Future<void> updateSet(String id, SetLogsCompanion changes) =>
      (_db.update(_db.setLogs)..where((s) => s.id.equals(id))).write(changes.copyWith(updatedAt: Value(_now)));

  Future<void> removeSets(List<String> ids) => (_db.update(_db.setLogs)..where((s) => s.id.isIn(ids)))
      .write(SetLogsCompanion(deletedAt: Value(_now), updatedAt: Value(_now)));

  Future<void> restoreSets(List<String> ids) => (_db.update(_db.setLogs)..where((s) => s.id.isIn(ids)))
      .write(SetLogsCompanion(deletedAt: const Value(null), updatedAt: Value(_now)));

  /// Ends a session; sets that were never done are dropped.
  Future<void> finishSession(String id, DateTime endedAt) => _db.transaction(() async {
        await (_db.update(_db.workoutSessions)..where((s) => s.id.equals(id)))
            .write(WorkoutSessionsCompanion(endedAt: Value(endedAt), updatedAt: Value(_now)));
        await (_db.update(_db.setLogs)
              ..where((s) => s.sessionId.equals(id) & s.done.equals(false) & s.deletedAt.isNull()))
            .write(SetLogsCompanion(deletedAt: Value(_now), updatedAt: Value(_now)));
      });

  Future<void> updateSession(String id, WorkoutSessionsCompanion changes) =>
      (_db.update(_db.workoutSessions)..where((s) => s.id.equals(id))).write(changes.copyWith(updatedAt: Value(_now)));

  /// Soft-deletes a session; its sets stay linked so [restoreSession] brings it all back.
  Future<void> removeSession(String id) =>
      updateSession(id, WorkoutSessionsCompanion(deletedAt: Value(_now)));

  Future<void> restoreSession(String id) =>
      updateSession(id, const WorkoutSessionsCompanion(deletedAt: Value(null)));
}

/// Study tracks with their modules, lessons and cards, focus time, practice
/// and scores (the Prep tab).
class PrepRepository {
  PrepRepository(this._db);

  final OjasDatabase _db;

  DateTime get _now => DateTime.now();

  Stream<List<PrepTrackRow>> watchTracks() => (_db.select(_db.prepTracks)
        ..where((t) => t.deletedAt.isNull())
        ..orderBy([(t) => OrderingTerm.asc(t.position), (t) => OrderingTerm.asc(t.createdAt)]))
      .watch();

  Stream<List<PrepModuleRow>> watchModules() => (_db.select(_db.prepModules)
        ..where((m) => m.deletedAt.isNull())
        ..orderBy([(m) => OrderingTerm.asc(m.position)]))
      .watch();

  Stream<List<PrepLessonRow>> watchLessons() => (_db.select(_db.prepLessons)
        ..where((l) => l.deletedAt.isNull())
        ..orderBy([(l) => OrderingTerm.asc(l.position)]))
      .watch();

  Stream<List<PrepCardRow>> watchCards() => (_db.select(_db.prepCards)
        ..where((c) => c.deletedAt.isNull())
        ..orderBy([(c) => OrderingTerm.asc(c.position)]))
      .watch();

  /// Focus time from [fromDay] ("yyyy-mm-dd") onwards, oldest first.
  Stream<List<FocusRow>> watchFocus(String fromDay) => (_db.select(_db.focusSessions)
        ..where((f) => f.deletedAt.isNull() & f.day.isBiggerOrEqualValue(fromDay))
        ..orderBy([(f) => OrderingTerm.asc(f.startedAt)]))
      .watch();

  Stream<List<PracticeRow>> watchPractice() => (_db.select(_db.practiceLogs)
        ..where((p) => p.deletedAt.isNull())
        ..orderBy([(p) => OrderingTerm.asc(p.loggedAt)]))
      .watch();

  Stream<List<PrepScoreRow>> watchScores() => (_db.select(_db.prepScores)
        ..where((s) => s.deletedAt.isNull())
        ..orderBy([(s) => OrderingTerm.asc(s.day), (s) => OrderingTerm.asc(s.createdAt)]))
      .watch();

  /// Creates a track with its modules and their items; returns the track id.
  Future<String> createTrack(PrepTracksCompanion track, List<(String, List<PrepLessonsCompanion>)> modules) =>
      _db.transaction(() async {
        final id = (await _db.into(_db.prepTracks).insertReturning(track)).id;
        for (final (i, (title, items)) in modules.indexed) {
          final moduleId = (await _db
                  .into(_db.prepModules)
                  .insertReturning(PrepModulesCompanion.insert(trackId: id, position: i, title: title)))
              .id;
          await _db.batch((b) => b.insertAll(_db.prepLessons, [
                for (final (j, item) in items.indexed)
                  item.copyWith(moduleId: Value(moduleId), trackId: Value(id), position: Value(j)),
              ]));
        }
        return id;
      });

  Future<void> updateTrack(String id, PrepTracksCompanion changes) =>
      (_db.update(_db.prepTracks)..where((t) => t.id.equals(id))).write(changes.copyWith(updatedAt: Value(_now)));

  /// Soft-deletes a track with everything in it; returns the time used, for
  /// [restoreTrack].
  Future<DateTime> deleteTrack(String id) => _db.transaction(() async {
        final at = _now;
        final lessonIds = _db.selectOnly(_db.prepLessons)
          ..addColumns([_db.prepLessons.id])
          ..where(_db.prepLessons.trackId.equals(id));
        await (_db.update(_db.prepCards)..where((c) => c.deletedAt.isNull() & c.lessonId.isInQuery(lessonIds)))
            .write(PrepCardsCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        await (_db.update(_db.prepLessons)..where((l) => l.deletedAt.isNull() & l.trackId.equals(id)))
            .write(PrepLessonsCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        await (_db.update(_db.prepModules)..where((m) => m.deletedAt.isNull() & m.trackId.equals(id)))
            .write(PrepModulesCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        await updateTrack(id, PrepTracksCompanion(deletedAt: Value(at)));
        return at;
      });

  /// Brings back a track and what was deleted with it at [at].
  Future<void> restoreTrack(String id, DateTime at) => _db.transaction(() async {
        final since = at.subtract(const Duration(seconds: 2));
        final lessonIds = _db.selectOnly(_db.prepLessons)
          ..addColumns([_db.prepLessons.id])
          ..where(_db.prepLessons.trackId.equals(id));
        await (_db.update(_db.prepCards)
              ..where((c) => c.deletedAt.isBiggerOrEqualValue(since) & c.lessonId.isInQuery(lessonIds)))
            .write(PrepCardsCompanion(deletedAt: const Value(null), updatedAt: Value(_now)));
        await (_db.update(_db.prepLessons)..where((l) => l.deletedAt.isBiggerOrEqualValue(since) & l.trackId.equals(id)))
            .write(PrepLessonsCompanion(deletedAt: const Value(null), updatedAt: Value(_now)));
        await (_db.update(_db.prepModules)..where((m) => m.deletedAt.isBiggerOrEqualValue(since) & m.trackId.equals(id)))
            .write(PrepModulesCompanion(deletedAt: const Value(null), updatedAt: Value(_now)));
        await updateTrack(id, const PrepTracksCompanion(deletedAt: Value(null)));
      });

  Future<String> addModule(PrepModulesCompanion module) async =>
      (await _db.into(_db.prepModules).insertReturning(module)).id;

  Future<void> updateModule(String id, PrepModulesCompanion changes) =>
      (_db.update(_db.prepModules)..where((m) => m.id.equals(id))).write(changes.copyWith(updatedAt: Value(_now)));

  /// Soft-deletes a module and its items.
  Future<void> deleteModule(String id) => _db.transaction(() async {
        final at = _now;
        await (_db.update(_db.prepLessons)..where((l) => l.deletedAt.isNull() & l.moduleId.equals(id)))
            .write(PrepLessonsCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        await updateModule(id, PrepModulesCompanion(deletedAt: Value(at)));
      });

  Future<String> addLesson(PrepLessonsCompanion lesson) async =>
      (await _db.into(_db.prepLessons).insertReturning(lesson)).id;

  Future<void> updateLesson(String id, PrepLessonsCompanion changes) =>
      (_db.update(_db.prepLessons)..where((l) => l.id.equals(id))).write(changes.copyWith(updatedAt: Value(_now)));

  Future<void> updateLessons(Map<String, PrepLessonsCompanion> changes) => _db.batch((b) {
        for (final e in changes.entries) {
          b.update(_db.prepLessons, e.value.copyWith(updatedAt: Value(_now)), where: (l) => l.id.equals(e.key));
        }
      });

  Future<void> deleteLesson(String id) => updateLesson(id, PrepLessonsCompanion(deletedAt: Value(_now)));

  Future<void> restoreLesson(String id) => updateLesson(id, const PrepLessonsCompanion(deletedAt: Value(null)));

  Future<void> addCards(List<PrepCardsCompanion> cards) => _db.batch((b) => b.insertAll(_db.prepCards, cards));

  Future<void> updateCard(String id, PrepCardsCompanion changes) =>
      (_db.update(_db.prepCards)..where((c) => c.id.equals(id))).write(changes.copyWith(updatedAt: Value(_now)));

  Future<void> updateCards(Map<String, PrepCardsCompanion> changes) => _db.batch((b) {
        for (final e in changes.entries) {
          b.update(_db.prepCards, e.value.copyWith(updatedAt: Value(_now)), where: (c) => c.id.equals(e.key));
        }
      });

  Future<String> addFocus(FocusSessionsCompanion focus) async =>
      (await _db.into(_db.focusSessions).insertReturning(focus)).id;

  Future<void> updateFocus(String id, FocusSessionsCompanion changes) =>
      (_db.update(_db.focusSessions)..where((f) => f.id.equals(id))).write(changes.copyWith(updatedAt: Value(_now)));

  Future<void> removeFocus(String id) => updateFocus(id, FocusSessionsCompanion(deletedAt: Value(_now)));

  Future<void> restoreFocus(String id) => updateFocus(id, const FocusSessionsCompanion(deletedAt: Value(null)));

  Future<String> addPractice(PracticeLogsCompanion p) async => (await _db.into(_db.practiceLogs).insertReturning(p)).id;

  Future<void> setPracticeDeleted(String id, bool deleted) => (_db.update(_db.practiceLogs)..where((p) => p.id.equals(id)))
      .write(PracticeLogsCompanion(deletedAt: Value(deleted ? _now : null), updatedAt: Value(_now)));

  Future<String> addScore(PrepScoresCompanion s) async => (await _db.into(_db.prepScores).insertReturning(s)).id;

  Future<void> setScoreDeleted(String id, bool deleted) => (_db.update(_db.prepScores)..where((s) => s.id.equals(id)))
      .write(PrepScoresCompanion(deletedAt: Value(deleted ? _now : null), updatedAt: Value(_now)));
}

/// Deletes everything on this device.
Future<void> eraseAllData(OjasDatabase db) => db.transaction(() async {
      for (final table in db.allTables.toList().reversed) {
        await db.delete(table).go();
      }
    });
