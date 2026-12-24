import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../data/masters_repository.dart';
import '../../domain/activity_types.dart';
import '../../domain/exercise_book.dart';
import '../../domain/food_book.dart';
import '../../domain/water_sizes.dart';

/// Your masters, live from the database: your own foods, the parts of your
/// meals, exercises, activity types, routines with their items and water
/// sizes, together with your changes to the built-in ones (rows whose id
/// comes from builtinId in lib/domain/masters.dart). The built-in lists stay
/// in code, and each feature puts them together with these. Every change you
/// make to a master goes through here.
class MastersController extends ChangeNotifier {
  MastersController(OjasDatabase db, {MastersRepository? repository}) : repo = repository ?? MastersRepository(db) {
    _subs = [
      repo.watchFoods().listen((r) => _loadedWith(1, () {
            foods = r;
            _foodById = {for (final f in r) f.id: f};
            _foodBook = null;
          })),
      repo.watchMealParts().listen((r) => _loadedWith(2, () => _parts = _groupBy(r, (p) => p.savedMealId))),
      repo.watchExercises().listen((r) => _loadedWith(4, () {
            exercises = r;
            _exerciseById = {for (final e in r) e.id: e};
            _exerciseBook = null;
          })),
      repo.watchActivityTypes().listen((r) => _loadedWith(8, () {
            activityTypes = r;
            _typeById = {for (final t in r) t.id: t};
            _typeBook = null;
          })),
      repo.watchRoutines().listen((r) => _loadedWith(16, () {
            routines = r;
            _routineById = {for (final x in r) x.id: x};
          })),
      repo.watchRoutineItems().listen((r) => _loadedWith(32, () => _items = _groupBy(r, (i) => i.routineId))),
      repo.watchWaterPresets().listen((r) => _loadedWith(64, () {
            waterPresets = r;
            _presetById = {for (final w in r) w.id: w};
            _waterSizes = null;
          })),
    ];
  }

  final MastersRepository repo;
  late final List<StreamSubscription<Object?>> _subs;
  int _loaded = 0;

  /// Your foods and your changes to built-in ones, by name.
  List<FoodItemRow> foods = const [];

  /// Your exercises and your changes to built-in ones, by name.
  List<CustomExerciseRow> exercises = const [];

  /// Your activity types and your changes to built-in ones, in your order.
  List<ActivityTypeRow> activityTypes = const [];

  /// Your routines, in your order.
  List<RoutineRow> routines = const [];

  /// Your water sizes and your changes to built-in ones, in your order.
  List<WaterPresetRow> waterPresets = const [];

  Map<String, FoodItemRow> _foodById = const {};
  Map<String, CustomExerciseRow> _exerciseById = const {};
  Map<String, ActivityTypeRow> _typeById = const {};
  Map<String, RoutineRow> _routineById = const {};
  Map<String, WaterPresetRow> _presetById = const {};
  Map<String, List<SavedMealPartRow>> _parts = const {};
  Map<String, List<RoutineItemRow>> _items = const {};

  /// True once every list has been read.
  bool get loaded => _loaded == 127;

  void _loadedWith(int bit, void Function() apply) {
    apply();
    _loaded |= bit;
    notifyListeners();
  }

  static Map<String, List<T>> _groupBy<T>(List<T> rows, String Function(T row) key) {
    final out = <String, List<T>>{};
    for (final r in rows) {
      (out[key(r)] ??= []).add(r);
    }
    return out;
  }

  // ---- Reading ----

  FoodBook? _foodBook;

  /// Every food, the built-in ones with your changes and your own, as
  /// typed and spoken meals, pictures and the Foods screens read them. It
  /// is made again only after your foods change.
  FoodBook get foodBook => _foodBook ??= FoodBook.of(foods);

  ExerciseBook? _exerciseBook;

  /// Every exercise, the built-in ones with your changes and your own, as
  /// the picker, figures, muscle balance, workouts and voice read them. It
  /// is made again only after your exercises change.
  ExerciseBook get exerciseBook => _exerciseBook ??= ExerciseBook.of(exercises);

  ActivityTypeBook? _typeBook;

  /// Every activity type, the built-in ones with your changes and your own,
  /// as the activity editor, smart entry and Remind me read them. It is made
  /// again only after your types change.
  ActivityTypeBook get activityTypeBook => _typeBook ??= ActivityTypeBook.of(activityTypes);

  WaterSizeBook? _waterSizes;

  /// Every water size, the built-in ones with your changes and your own,
  /// with the one-tap size, as the water sheets, Quick add, voice, alerts
  /// and the widget read them. It is made again only after your sizes
  /// change.
  WaterSizeBook get waterSizes => _waterSizes ??= WaterSizeBook.of(waterPresets);

  /// A row by its id: one of yours, or your change to the built-in item
  /// whose id builtinId gives. Null when there is none.
  FoodItemRow? foodById(String? id) => id == null ? null : _foodById[id];

  CustomExerciseRow? exerciseById(String? id) => id == null ? null : _exerciseById[id];

  ActivityTypeRow? activityTypeById(String? id) => id == null ? null : _typeById[id];

  RoutineRow? routineById(String? id) => id == null ? null : _routineById[id];

  WaterPresetRow? waterPresetById(String? id) => id == null ? null : _presetById[id];

  /// The parts of one of your meals (a saved meal's id), in their order;
  /// empty for a meal of totals only.
  List<SavedMealPartRow> partsOf(String savedMealId) => _parts[savedMealId] ?? const [];

  /// Every meal's parts, by the saved meal's id. A part can outlive its meal
  /// (one removed without its parts), so look the meal up in its own list.
  Map<String, List<SavedMealPartRow>> get mealParts => _parts;

  /// A routine's items, in their order.
  List<RoutineItemRow> itemsOf(String routineId) => _items[routineId] ?? const [];

  /// Every routine's items, by the routine's id.
  Map<String, List<RoutineItemRow>> get routineItems => _items;

  // ---- Foods ----

  /// Adds a food of your own; returns its id.
  Future<String> addFood(FoodItemsCompanion food) => repo.addFood(food);

  Future<void> updateFood(String id, FoodItemsCompanion changes) => repo.updateFood(id, changes);

  /// Saves your change to the built-in food called [builtin] (the whole food
  /// as it should be); returns the row's id.
  Future<String> saveBuiltinFood(String builtin, FoodItemsCompanion values) => repo.saveBuiltinFood(builtin, values);

  /// Back to the built-in food as the app has it; [restoreFood] with
  /// builtinId(builtin) undoes it.
  Future<void> resetBuiltinFood(String builtin) => repo.resetBuiltinFood(builtin);

  /// Deletes the food row [id] alone. One of your foods goes through
  /// deleteOwnFood (food_writes.dart), which takes in your other foods by
  /// its name first.
  Future<void> deleteFood(String id) => repo.deleteFood(id);

  Future<void> restoreFood(String id) => repo.restoreFood(id);

  // ---- My meals ----

  /// Creates one of your meals ([id] null) or saves it, with [parts] as its
  /// parts in that order (parts with an id are kept, any other part it had
  /// is deleted); returns its id. To change the meal alone, such as its
  /// name, use [updateSavedMeal].
  Future<String> saveMeal({
    String? id,
    required SavedMealsCompanion meal,
    required List<SavedMealPartsCompanion> parts,
  }) =>
      repo.saveMeal(id: id, meal: meal, parts: parts);

  /// Saves changes to one of your meals alone, such as a new name.
  Future<void> updateSavedMeal(String id, SavedMealsCompanion changes) => repo.updateSavedMeal(id, changes);

  /// Deletes one of your meals with its parts; returns the time used, for
  /// [restoreSavedMeal].
  Future<DateTime> deleteSavedMeal(String id) => repo.deleteSavedMeal(id);

  Future<void> restoreSavedMeal(String id, DateTime at) => repo.restoreSavedMeal(id, at);

  // ---- Exercises ----

  /// Adds an exercise of your own; returns its id.
  Future<String> addExercise(CustomExercisesCompanion exercise) => repo.addExercise(exercise);

  Future<void> updateExercise(String id, CustomExercisesCompanion changes) => repo.updateExercise(id, changes);

  /// Saves your change to the built-in exercise called [builtin]; returns
  /// the row's id.
  Future<String> saveBuiltinExercise(String builtin, CustomExercisesCompanion values) =>
      repo.saveBuiltinExercise(builtin, values);

  Future<void> resetBuiltinExercise(String builtin) => repo.resetBuiltinExercise(builtin);

  Future<void> deleteExercise(String id) => repo.deleteExercise(id);

  Future<void> restoreExercise(String id) => repo.restoreExercise(id);

  // ---- Activity types ----

  /// Adds an activity type of your own; returns its id.
  Future<String> addActivityType(ActivityTypesCompanion type) => repo.addActivityType(type);

  Future<void> updateActivityType(String id, ActivityTypesCompanion changes) => repo.updateActivityType(id, changes);

  /// Several changes in one go, such as new positions after a move.
  Future<void> updateActivityTypes(Map<String, ActivityTypesCompanion> changes) => repo.updateActivityTypes(changes);

  /// Saves your change to the built-in activity type called [builtin];
  /// returns the row's id.
  Future<String> saveBuiltinActivityType(String builtin, ActivityTypesCompanion values) =>
      repo.saveBuiltinActivityType(builtin, values);

  Future<void> resetBuiltinActivityType(String builtin) => repo.resetBuiltinActivityType(builtin);

  Future<void> deleteActivityType(String id) => repo.deleteActivityType(id);

  Future<void> restoreActivityType(String id) => repo.restoreActivityType(id);

  // ---- Routines ----

  /// Creates a routine ([id] null) or saves it, with [items] as its items in
  /// that order (items with an id are kept, any other item it had is
  /// deleted); returns its id. To change the routine alone, use
  /// [updateRoutine].
  Future<String> saveRoutine({
    String? id,
    required RoutinesCompanion routine,
    required List<RoutineItemsCompanion> items,
  }) =>
      repo.saveRoutine(id: id, routine: routine, items: items);

  /// Saves changes to a routine alone, such as its name or days.
  Future<void> updateRoutine(String id, RoutinesCompanion changes) => repo.updateRoutine(id, changes);

  /// Several changes in one go, such as new positions after a move.
  Future<void> updateRoutines(Map<String, RoutinesCompanion> changes) => repo.updateRoutines(changes);

  /// Deletes a routine with its items; returns the time used, for
  /// [restoreRoutine].
  Future<DateTime> deleteRoutine(String id) => repo.deleteRoutine(id);

  Future<void> restoreRoutine(String id, DateTime at) => repo.restoreRoutine(id, at);

  // ---- Water sizes ----

  /// Adds a water size of your own; returns its id.
  Future<String> addWaterPreset(WaterPresetsCompanion preset) => repo.addWaterPreset(preset);

  Future<void> updateWaterPreset(String id, WaterPresetsCompanion changes) => repo.updateWaterPreset(id, changes);

  /// Several changes in one go, such as new positions after a move.
  Future<void> updateWaterPresets(Map<String, WaterPresetsCompanion> changes) => repo.updateWaterPresets(changes);

  /// Saves your change to the built-in water size called [builtin]; returns
  /// the row's id.
  Future<String> saveBuiltinWaterPreset(String builtin, WaterPresetsCompanion values) =>
      repo.saveBuiltinWaterPreset(builtin, values);

  Future<void> resetBuiltinWaterPreset(String builtin) => repo.resetBuiltinWaterPreset(builtin);

  Future<void> deleteWaterPreset(String id) => repo.deleteWaterPreset(id);

  Future<void> restoreWaterPreset(String id) => repo.restoreWaterPreset(id);

  /// Makes the water size [id] the one-tap amount, and no other; null
  /// leaves the built-in glass.
  Future<void> useForOneTap(String? id) => repo.useForOneTap(id);

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

/// Puts the [MastersController] where every screen and sheet can find it.
class MastersScope extends InheritedNotifier<MastersController> {
  const MastersScope({super.key, required MastersController controller, required super.child})
      : super(notifier: controller);

  /// Read without rebuilding on changes; listen explicitly.
  static MastersController of(BuildContext context) => maybeOf(context)!;

  /// Like [of], for screens that may be shown without Masters around them.
  static MastersController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MastersScope>()?.notifier;

  /// Read and rebuild whenever your masters change.
  static MastersController watch(BuildContext context) => maybeWatch(context)!;

  /// Like [watch], for screens that may be shown without Masters around them.
  static MastersController? maybeWatch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MastersScope>()?.notifier;
}
