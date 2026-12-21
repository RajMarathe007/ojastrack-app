import 'package:drift/drift.dart';

import '../domain/nutrition.dart';
import '../domain/schedule_types.dart';
import '../domain/settings.dart';
import '../domain/training.dart';
import 'db/database.dart';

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

  Future<void> unsave(String id) => (_db.update(_db.savedMeals)..where((s) => s.id.equals(id)))
      .write(SavedMealsCompanion(deletedAt: Value(DateTime.now()), updatedAt: Value(DateTime.now())));

  Future<void> resave(String id) => (_db.update(_db.savedMeals)..where((s) => s.id.equals(id)))
      .write(SavedMealsCompanion(deletedAt: const Value(null), updatedAt: Value(DateTime.now())));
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

  /// Soft-deletes a plan and its exercises.
  Future<void> deletePlan(String id) => _db.transaction(() async {
        final gone = WorkoutPlansCompanion(deletedAt: Value(_now), updatedAt: Value(_now));
        await (_db.update(_db.workoutPlans)..where((p) => p.id.equals(id))).write(gone);
        await (_db.update(_db.planExercises)..where((e) => e.planId.equals(id)))
            .write(PlanExercisesCompanion(deletedAt: Value(_now), updatedAt: Value(_now)));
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

/// Deletes everything on this device.
Future<void> eraseAllData(OjasDatabase db) => db.transaction(() async {
      for (final table in db.allTables.toList().reversed) {
        await db.delete(table).go();
      }
    });
