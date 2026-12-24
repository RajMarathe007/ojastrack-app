import 'package:drift/drift.dart';

import '../domain/body_types.dart' show PhotoKind;
import '../domain/masters.dart';
import 'db/database.dart';

/// Your masters in the local database: foods, the parts of your meals,
/// exercises, activity types, routines with their items, and water sizes.
///
/// The built-in items stay in the app's code. Your change to one is kept in
/// a row whose id comes from [builtinId], the same on every phone, so the
/// newest change wins in sync; resetting it deletes that row, and saving it
/// again brings the row back. Every write stamps updatedAt, deleting is soft
/// so that sync can pass it on, and a meal's parts and a routine's items go
/// and come back with it, found by the time they were deleted at.
class MastersRepository {
  /// [now] stamps updatedAt and deletedAt; tests can pin it.
  MastersRepository(this._db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final OjasDatabase _db;
  final DateTime Function() _now;

  /// Now, to the second, as the database keeps times, so the time of a
  /// delete finds exactly the rows deleted with it.
  DateTime _stamp() => _toSecond(_now());

  static DateTime _toSecond(DateTime t) => DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch ~/ 1000 * 1000);

  /// Runs [work] in one transaction: all of its writes happen, or none.
  Future<T> transaction<T>(Future<T> Function() work) => _db.transaction(work);

  /// When the row [id] of [table] was first made, or null if there is none.
  Future<DateTime?> _createdAt(TableInfo<Table, dynamic> table, String id) async => (await _db
          .customSelect(
            'SELECT created_at FROM "${table.actualTableName}" WHERE id = ?',
            variables: [Variable.withString(id)],
            readsFrom: {table},
          )
          .getSingleOrNull())
      ?.read<DateTime>('created_at');

  // ---- Foods ----

  /// Your foods and your changes to built-in ones, not deleted, by name.
  Stream<List<FoodItemRow>> watchFoods() => (_db.select(_db.foodItems)
        ..where((f) => f.deletedAt.isNull())
        ..orderBy([(f) => OrderingTerm.asc(f.name.collate(Collate.noCase)), (f) => OrderingTerm.asc(f.createdAt)]))
      .watch();

  /// The food row [id] as it is now, deleted or not; null when there is none.
  Future<FoodItemRow?> foodRow(String id) =>
      (_db.select(_db.foodItems)..where((f) => f.id.equals(id))).getSingleOrNull();

  /// Adds a food of your own; returns its id.
  Future<String> addFood(FoodItemsCompanion food) async {
    final at = _stamp();
    return (await _db.into(_db.foodItems).insertReturning(food.copyWith(createdAt: Value(at), updatedAt: Value(at)))).id;
  }

  Future<void> updateFood(String id, FoodItemsCompanion changes) =>
      (_db.update(_db.foodItems)..where((f) => f.id.equals(id))).write(changes.copyWith(updatedAt: Value(_stamp())));

  /// Saves your change to the built-in food called [builtin]: [values] are
  /// the whole food as it should be (its name is [builtin] unless given),
  /// and replace any earlier change, even one that was reset. Returns the
  /// row's id.
  Future<String> saveBuiltinFood(String builtin, FoodItemsCompanion values) => _db.transaction(() async {
        final id = builtinId(builtin), at = _stamp();
        await _db.into(_db.foodItems).insert(
              values.copyWith(
                id: Value(id),
                name: values.name.present ? values.name : Value(builtin),
                createdAt: Value(await _createdAt(_db.foodItems, id) ?? at),
                updatedAt: Value(at),
                deletedAt: const Value(null),
              ),
              mode: InsertMode.insertOrReplace,
            );
        return id;
      });

  /// Back to the built-in food as the app has it: your change is deleted.
  Future<void> resetBuiltinFood(String builtin) => deleteFood(builtinId(builtin));

  Future<void> deleteFood(String id) => updateFood(id, FoodItemsCompanion(deletedAt: Value(_stamp())));

  Future<void> restoreFood(String id) => updateFood(id, const FoodItemsCompanion(deletedAt: Value(null)));

  // ---- My meals ----

  /// The parts of your meals, not deleted, in their order.
  Stream<List<SavedMealPartRow>> watchMealParts() => (_db.select(_db.savedMealParts)
        ..where((p) => p.deletedAt.isNull())
        ..orderBy([(p) => OrderingTerm.asc(p.position), (p) => OrderingTerm.asc(p.createdAt)]))
      .watch();

  /// Creates one of your meals ([id] null) or saves changes to it, and makes
  /// [parts] its parts, in that order: parts with an id are kept, the others
  /// added, and any other part it had is deleted, all at one time. With no
  /// parts it is a meal of totals only. Returns the meal's id.
  Future<String> saveMeal({
    String? id,
    required SavedMealsCompanion meal,
    required List<SavedMealPartsCompanion> parts,
  }) =>
      _db.transaction(() async {
        final at = _stamp();
        final String mealId;
        if (id == null) {
          mealId = (await _db
                  .into(_db.savedMeals)
                  .insertReturning(meal.copyWith(createdAt: Value(at), updatedAt: Value(at))))
              .id;
        } else {
          mealId = id;
          await (_db.update(_db.savedMeals)..where((s) => s.id.equals(id))).write(meal.copyWith(updatedAt: Value(at)));
        }
        final keep = {for (final p in parts) if (p.id.present) p.id.value};
        await (_db.update(_db.savedMealParts)
              ..where((p) => p.savedMealId.equals(mealId) & p.deletedAt.isNull() & p.id.isNotIn(keep)))
            .write(SavedMealPartsCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        for (final (i, p) in parts.indexed) {
          final values = p.copyWith(
            savedMealId: Value(mealId),
            position: Value(i),
            deletedAt: const Value(null),
            updatedAt: Value(at),
          );
          if (p.id.present) {
            await (_db.update(_db.savedMealParts)..where((x) => x.id.equals(p.id.value))).write(values);
          } else {
            await _db.into(_db.savedMealParts).insert(values.copyWith(createdAt: Value(at)));
          }
        }
        return mealId;
      });

  /// The parts, in their order, of each of your meals that has a part made
  /// of the food [foodId] (one of yours, or a built-in one by its
  /// builtinId), by the meal's id. Deleted meals and parts are left out.
  Future<Map<String, List<SavedMealPartRow>>> mealsWithFood(String foodId) async {
    final using = await (_db.select(_db.savedMealParts)..where((p) => p.foodId.equals(foodId) & p.deletedAt.isNull()))
        .get();
    final ids = {for (final p in using) p.savedMealId};
    if (ids.isEmpty) return const {};
    final live = {
      for (final s in await (_db.select(_db.savedMeals)..where((s) => s.id.isIn(ids) & s.deletedAt.isNull())).get())
        s.id,
    };
    if (live.isEmpty) return const {};
    final out = <String, List<SavedMealPartRow>>{};
    for (final p in await (_db.select(_db.savedMealParts)
          ..where((p) => p.savedMealId.isIn(live) & p.deletedAt.isNull())
          ..orderBy([(p) => OrderingTerm.asc(p.position), (p) => OrderingTerm.asc(p.createdAt)]))
        .get()) {
      (out[p.savedMealId] ??= []).add(p);
    }
    return out;
  }

  /// Writes new values into parts of the meal [mealId] ([parts], by the
  /// part's id) and new totals into the meal itself, all stamped together.
  Future<void> rewriteMeal(String mealId, SavedMealsCompanion totals, Map<String, SavedMealPartsCompanion> parts) =>
      _db.transaction(() async {
        final at = _stamp();
        for (final e in parts.entries) {
          await (_db.update(_db.savedMealParts)..where((p) => p.id.equals(e.key)))
              .write(e.value.copyWith(updatedAt: Value(at)));
        }
        await (_db.update(_db.savedMeals)..where((s) => s.id.equals(mealId))).write(totals.copyWith(updatedAt: Value(at)));
      });

  /// Saves changes to one of your meals, such as a new name or picture.
  Future<void> updateSavedMeal(String id, SavedMealsCompanion changes) =>
      (_db.update(_db.savedMeals)..where((s) => s.id.equals(id))).write(changes.copyWith(updatedAt: Value(_stamp())));

  /// Soft-deletes one of your meals and its parts; returns the time used,
  /// for [restoreSavedMeal].
  Future<DateTime> deleteSavedMeal(String id) => _db.transaction(() async {
        final at = _stamp();
        await (_db.update(_db.savedMealParts)..where((p) => p.savedMealId.equals(id) & p.deletedAt.isNull()))
            .write(SavedMealPartsCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        await (_db.update(_db.savedMeals)..where((s) => s.id.equals(id)))
            .write(SavedMealsCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        return at;
      });

  /// Brings back one of your meals and the parts deleted with it at [at].
  /// Parts it lost before then stay deleted.
  Future<void> restoreSavedMeal(String id, DateTime at) => _db.transaction(() async {
        final now = _stamp();
        await (_db.update(_db.savedMealParts)
              ..where((p) => p.savedMealId.equals(id) & p.deletedAt.equals(_toSecond(at))))
            .write(SavedMealPartsCompanion(deletedAt: const Value(null), updatedAt: Value(now)));
        await (_db.update(_db.savedMeals)..where((s) => s.id.equals(id)))
            .write(SavedMealsCompanion(deletedAt: const Value(null), updatedAt: Value(now)));
      });

  // ---- Exercises ----

  /// Your exercises and your changes to built-in ones, not deleted, by name.
  Stream<List<CustomExerciseRow>> watchExercises() => (_db.select(_db.customExercises)
        ..where((e) => e.deletedAt.isNull())
        ..orderBy([(e) => OrderingTerm.asc(e.name.collate(Collate.noCase)), (e) => OrderingTerm.asc(e.createdAt)]))
      .watch();

  /// Adds an exercise of your own; returns its id.
  Future<String> addExercise(CustomExercisesCompanion exercise) async {
    final at = _stamp();
    return (await _db
            .into(_db.customExercises)
            .insertReturning(exercise.copyWith(createdAt: Value(at), updatedAt: Value(at))))
        .id;
  }

  Future<void> updateExercise(String id, CustomExercisesCompanion changes) =>
      (_db.update(_db.customExercises)..where((e) => e.id.equals(id))).write(changes.copyWith(updatedAt: Value(_stamp())));

  /// Saves your change to the built-in exercise called [builtin], as
  /// [saveBuiltinFood] does for a food. Returns the row's id.
  Future<String> saveBuiltinExercise(String builtin, CustomExercisesCompanion values) => _db.transaction(() async {
        final id = builtinId(builtin), at = _stamp();
        await _db.into(_db.customExercises).insert(
              values.copyWith(
                id: Value(id),
                name: values.name.present ? values.name : Value(builtin),
                createdAt: Value(await _createdAt(_db.customExercises, id) ?? at),
                updatedAt: Value(at),
                deletedAt: const Value(null),
              ),
              mode: InsertMode.insertOrReplace,
            );
        return id;
      });

  Future<void> resetBuiltinExercise(String builtin) => deleteExercise(builtinId(builtin));

  Future<void> deleteExercise(String id) => updateExercise(id, CustomExercisesCompanion(deletedAt: Value(_stamp())));

  Future<void> restoreExercise(String id) => updateExercise(id, const CustomExercisesCompanion(deletedAt: Value(null)));

  /// How many exercises in your workouts and how many logged sets are
  /// called [name], without case or extra spaces (as history files them).
  /// Deleted ones are not counted.
  Future<({int plans, int sets})> exerciseNameUses(String name) async {
    final key = normalizeName(name);
    final pe = _db.planExercises, sl = _db.setLogs;
    final plans = pe.id.count(), sets = sl.id.count();
    var planUses = 0, setUses = 0;
    for (final r in await (_db.selectOnly(pe)
          ..addColumns([pe.name, plans])
          ..where(pe.deletedAt.isNull())
          ..groupBy([pe.name]))
        .get()) {
      if (normalizeName(r.read(pe.name)!) == key) planUses += r.read(plans) ?? 0;
    }
    for (final r in await (_db.selectOnly(sl)
          ..addColumns([sl.exercise, sets])
          ..where(sl.deletedAt.isNull())
          ..groupBy([sl.exercise]))
        .get()) {
      if (normalizeName(r.read(sl.exercise)!) == key) setUses += r.read(sets) ?? 0;
    }
    return (plans: planUses, sets: setUses);
  }

  /// Renames your exercise [id] from [from] to [to] everywhere, in one go:
  /// its own row (with [values], the rest of what you changed), the
  /// exercises in your workouts and the sets you logged that are [from]
  /// without case or extra spaces, deleted ones too, your photos of it, and
  /// workouts without a plan that are named after it, as one logged by voice
  /// is ("Hack squat", "Hack squat · 5 km").
  Future<void> renameExercise(
    String id, {
    required String from,
    required String to,
    CustomExercisesCompanion values = const CustomExercisesCompanion(),
  }) =>
      _db.transaction(() async {
        final at = _stamp(), name = to.trim();
        final oldKey = normalizeName(from), newKey = normalizeName(name);
        await (_db.update(_db.customExercises)..where((e) => e.id.equals(id)))
            .write(values.copyWith(name: Value(name), updatedAt: Value(at)));
        final pe = _db.planExercises, sl = _db.setLogs;
        final planNames = {
          for (final r in await (_db.selectOnly(pe, distinct: true)..addColumns([pe.name])).get())
            if (normalizeName(r.read(pe.name)!) == oldKey) r.read(pe.name)!,
        };
        if (planNames.isNotEmpty) {
          await (_db.update(pe)..where((e) => e.name.isIn(planNames)))
              .write(PlanExercisesCompanion(name: Value(name), updatedAt: Value(at)));
        }
        final setNames = {
          for (final r in await (_db.selectOnly(sl, distinct: true)..addColumns([sl.exercise])).get())
            if (normalizeName(r.read(sl.exercise)!) == oldKey) r.read(sl.exercise)!,
        };
        if (setNames.isNotEmpty) {
          await (_db.update(sl)..where((s) => s.exercise.isIn(setNames)))
              .write(SetLogsCompanion(exercise: Value(name), updatedAt: Value(at)));
        }
        if (newKey != oldKey) {
          await (_db.update(_db.photos)
                ..where((p) => p.kind.equalsValue(PhotoKind.exercise) & p.refId.equals(oldKey)))
              .write(PhotosCompanion(refId: Value(newKey), updatedAt: Value(at)));
        }
        // A workout from a plan carries the plan's name, so it stays.
        final ws = _db.workoutSessions;
        for (final r in await (_db.selectOnly(ws)
              ..addColumns([ws.id, ws.title])
              ..where(ws.planId.isNull()))
            .get()) {
          final title = r.read(ws.title)!;
          final next = _retitled(title, from: from, to: name);
          if (next == null || next.isEmpty || next == title) continue;
          await (_db.update(ws)..where((s) => s.id.equals(r.read(ws.id)!)))
              .write(WorkoutSessionsCompanion(title: Value(next), updatedAt: Value(at)));
        }
      });

  /// A workout's [title] with the exercise [from] it is named after given
  /// as [to], cut to the 40 letters a title holds; null when it isn't named
  /// after [from]. A workout logged by voice is called "Hack squat" or
  /// "Hack squat · 5 km", cut short when the name is long.
  static String? _retitled(String title, {required String from, required String to}) {
    String fit(String s) => (s.length > 40 ? s.substring(0, 40) : s).replaceFirst(RegExp(r'[ ·]+$'), '');
    bool same(String a, String b) => a.toLowerCase() == b.toLowerCase();
    final f = from.trim(), named = '$f · ';
    if (normalizeName(title) == normalizeName(f)) return fit(to);
    if (title.length > named.length && same(title.substring(0, named.length), named)) {
      return fit('$to${title.substring(f.length)}');
    }
    // Cut at 40 letters partway through the name, or just after it.
    if (title.length == 40 && named.length >= 40 && same(title, named.substring(0, 40))) return fit(to);
    return null;
  }

  // ---- Activity types ----

  /// Your activity types and your changes to built-in ones, not deleted, in
  /// your order.
  Stream<List<ActivityTypeRow>> watchActivityTypes() => (_db.select(_db.activityTypes)
        ..where((t) => t.deletedAt.isNull())
        ..orderBy([(t) => OrderingTerm.asc(t.position), (t) => OrderingTerm.asc(t.createdAt)]))
      .watch();

  /// Adds an activity type of your own; returns its id.
  Future<String> addActivityType(ActivityTypesCompanion type) async {
    final at = _stamp();
    return (await _db
            .into(_db.activityTypes)
            .insertReturning(type.copyWith(createdAt: Value(at), updatedAt: Value(at))))
        .id;
  }

  Future<void> updateActivityType(String id, ActivityTypesCompanion changes) =>
      (_db.update(_db.activityTypes)..where((t) => t.id.equals(id))).write(changes.copyWith(updatedAt: Value(_stamp())));

  /// Several changes in one go, such as new positions after a move.
  Future<void> updateActivityTypes(Map<String, ActivityTypesCompanion> changes) {
    final at = _stamp();
    return _db.batch((b) {
      for (final e in changes.entries) {
        b.update(_db.activityTypes, e.value.copyWith(updatedAt: Value(at)), where: (t) => t.id.equals(e.key));
      }
    });
  }

  /// Saves your change to the built-in activity type called [builtin], as
  /// [saveBuiltinFood] does for a food. Returns the row's id.
  Future<String> saveBuiltinActivityType(String builtin, ActivityTypesCompanion values) => _db.transaction(() async {
        final id = builtinId(builtin), at = _stamp();
        await _db.into(_db.activityTypes).insert(
              values.copyWith(
                id: Value(id),
                name: values.name.present ? values.name : Value(builtin),
                createdAt: Value(await _createdAt(_db.activityTypes, id) ?? at),
                updatedAt: Value(at),
                deletedAt: const Value(null),
              ),
              mode: InsertMode.insertOrReplace,
            );
        return id;
      });

  Future<void> resetBuiltinActivityType(String builtin) => deleteActivityType(builtinId(builtin));

  Future<void> deleteActivityType(String id) => updateActivityType(id, ActivityTypesCompanion(deletedAt: Value(_stamp())));

  Future<void> restoreActivityType(String id) =>
      updateActivityType(id, const ActivityTypesCompanion(deletedAt: Value(null)));

  // ---- Routines ----

  /// Your routines, not deleted, in your order.
  Stream<List<RoutineRow>> watchRoutines() => (_db.select(_db.routines)
        ..where((r) => r.deletedAt.isNull())
        ..orderBy([(r) => OrderingTerm.asc(r.position), (r) => OrderingTerm.asc(r.createdAt)]))
      .watch();

  /// The items of your routines, not deleted, in their order.
  Stream<List<RoutineItemRow>> watchRoutineItems() => (_db.select(_db.routineItems)
        ..where((i) => i.deletedAt.isNull())
        ..orderBy([(i) => OrderingTerm.asc(i.position), (i) => OrderingTerm.asc(i.startMin)]))
      .watch();

  /// Creates a routine ([id] null) or saves changes to it, and makes [items]
  /// its items, in that order, the way [saveMeal] does with a meal's parts.
  /// Returns the routine's id.
  Future<String> saveRoutine({
    String? id,
    required RoutinesCompanion routine,
    required List<RoutineItemsCompanion> items,
  }) =>
      _db.transaction(() async {
        final at = _stamp();
        final String routineId;
        if (id == null) {
          routineId = (await _db
                  .into(_db.routines)
                  .insertReturning(routine.copyWith(createdAt: Value(at), updatedAt: Value(at))))
              .id;
        } else {
          routineId = id;
          await (_db.update(_db.routines)..where((r) => r.id.equals(id))).write(routine.copyWith(updatedAt: Value(at)));
        }
        final keep = {for (final i in items) if (i.id.present) i.id.value};
        await (_db.update(_db.routineItems)
              ..where((i) => i.routineId.equals(routineId) & i.deletedAt.isNull() & i.id.isNotIn(keep)))
            .write(RoutineItemsCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        for (final (n, item) in items.indexed) {
          final values = item.copyWith(
            routineId: Value(routineId),
            position: Value(n),
            deletedAt: const Value(null),
            updatedAt: Value(at),
          );
          if (item.id.present) {
            await (_db.update(_db.routineItems)..where((x) => x.id.equals(item.id.value))).write(values);
          } else {
            await _db.into(_db.routineItems).insert(values.copyWith(createdAt: Value(at)));
          }
        }
        return routineId;
      });

  /// Saves changes to a routine alone, such as its name or days.
  Future<void> updateRoutine(String id, RoutinesCompanion changes) =>
      (_db.update(_db.routines)..where((r) => r.id.equals(id))).write(changes.copyWith(updatedAt: Value(_stamp())));

  /// Several changes in one go, such as new positions after a move.
  Future<void> updateRoutines(Map<String, RoutinesCompanion> changes) {
    final at = _stamp();
    return _db.batch((b) {
      for (final e in changes.entries) {
        b.update(_db.routines, e.value.copyWith(updatedAt: Value(at)), where: (r) => r.id.equals(e.key));
      }
    });
  }

  /// Soft-deletes a routine and its items; returns the time used, for
  /// [restoreRoutine].
  Future<DateTime> deleteRoutine(String id) => _db.transaction(() async {
        final at = _stamp();
        await (_db.update(_db.routineItems)..where((i) => i.routineId.equals(id) & i.deletedAt.isNull()))
            .write(RoutineItemsCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        await (_db.update(_db.routines)..where((r) => r.id.equals(id)))
            .write(RoutinesCompanion(deletedAt: Value(at), updatedAt: Value(at)));
        return at;
      });

  /// Brings back a routine and the items deleted with it at [at].
  Future<void> restoreRoutine(String id, DateTime at) => _db.transaction(() async {
        final now = _stamp();
        await (_db.update(_db.routineItems)..where((i) => i.routineId.equals(id) & i.deletedAt.equals(_toSecond(at))))
            .write(RoutineItemsCompanion(deletedAt: const Value(null), updatedAt: Value(now)));
        await (_db.update(_db.routines)..where((r) => r.id.equals(id)))
            .write(RoutinesCompanion(deletedAt: const Value(null), updatedAt: Value(now)));
      });

  // ---- Water sizes ----

  /// Your water sizes and your changes to built-in ones, not deleted, in
  /// your order.
  Stream<List<WaterPresetRow>> watchWaterPresets() => (_db.select(_db.waterPresets)
        ..where((w) => w.deletedAt.isNull())
        ..orderBy([(w) => OrderingTerm.asc(w.position), (w) => OrderingTerm.asc(w.ml)]))
      .watch();

  /// Adds a water size of your own; returns its id.
  Future<String> addWaterPreset(WaterPresetsCompanion preset) async {
    final at = _stamp();
    return (await _db
            .into(_db.waterPresets)
            .insertReturning(preset.copyWith(createdAt: Value(at), updatedAt: Value(at))))
        .id;
  }

  Future<void> updateWaterPreset(String id, WaterPresetsCompanion changes) =>
      (_db.update(_db.waterPresets)..where((w) => w.id.equals(id))).write(changes.copyWith(updatedAt: Value(_stamp())));

  /// Several changes in one go, such as new positions after a move.
  Future<void> updateWaterPresets(Map<String, WaterPresetsCompanion> changes) {
    final at = _stamp();
    return _db.batch((b) {
      for (final e in changes.entries) {
        b.update(_db.waterPresets, e.value.copyWith(updatedAt: Value(at)), where: (w) => w.id.equals(e.key));
      }
    });
  }

  /// Saves your change to the built-in water size called [builtin], as
  /// [saveBuiltinFood] does for a food. Returns the row's id.
  Future<String> saveBuiltinWaterPreset(String builtin, WaterPresetsCompanion values) => _db.transaction(() async {
        final id = builtinId(builtin), at = _stamp();
        await _db.into(_db.waterPresets).insert(
              values.copyWith(
                id: Value(id),
                name: values.name.present ? values.name : Value(builtin),
                createdAt: Value(await _createdAt(_db.waterPresets, id) ?? at),
                updatedAt: Value(at),
                deletedAt: const Value(null),
              ),
              mode: InsertMode.insertOrReplace,
            );
        return id;
      });

  Future<void> resetBuiltinWaterPreset(String builtin) => deleteWaterPreset(builtinId(builtin));

  Future<void> deleteWaterPreset(String id) => updateWaterPreset(id, WaterPresetsCompanion(deletedAt: Value(_stamp())));

  Future<void> restoreWaterPreset(String id) =>
      updateWaterPreset(id, const WaterPresetsCompanion(deletedAt: Value(null)));

  /// Makes the water size [id] the one-tap amount and turns it off for the
  /// others, in one go; null turns it off for all of them, which leaves the
  /// built-in glass.
  Future<void> useForOneTap(String? id) => _db.transaction(() async {
        final at = _stamp();
        final others = _db.update(_db.waterPresets)..where((w) => w.oneTap.equals(true));
        if (id != null) others.where((w) => w.id.isNotValue(id));
        await others.write(WaterPresetsCompanion(oneTap: const Value(false), updatedAt: Value(at)));
        if (id != null) {
          await (_db.update(_db.waterPresets)..where((w) => w.id.equals(id)))
              .write(WaterPresetsCompanion(oneTap: const Value(true), updatedAt: Value(at)));
        }
      });
}
