import 'package:drift/drift.dart' hide Column, isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/masters_repository.dart';
import 'package:ojastrack/data/rows.dart';
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/training_types.dart';
import 'package:ojastrack/features/masters/masters_controller.dart';

/// A part of one of your meals: [grams] of [food].
SavedMealPartsCompanion mealPart(String food, double grams, double protein, {String? id}) => SavedMealPartsCompanion(
      id: id == null ? const Value.absent() : Value(id),
      foodName: Value(food),
      amount: Value(grams),
      unit: const Value(PartUnit.g),
      grams: Value(grams),
      protein: Value(protein),
    );

/// An item of a routine, at [start] minutes after midnight.
RoutineItemsCompanion item(String title, int start, {String? id}) => RoutineItemsCompanion(
      id: id == null ? const Value.absent() : Value(id),
      title: Value(title),
      category: const Value(KCategory.routine),
      icon: const Value('walk'),
      startMin: Value(start),
      minutes: const Value(30),
    );

/// Unix seconds, as rows hold times.
int sec(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// Waits until [test] holds, while the database's streams deliver.
Future<void> until(bool Function() test) async {
  for (var i = 0; i < 200 && !test(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(test(), isTrue);
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  group('names and ids', () {
    test('names are compared in lower case with single spaces', () {
      expect(normalizeName('  Paneer   Tikka '), 'paneer tikka');
      expect(normalizeName('BACK\tSquat'), 'back squat');
    });

    test('your change to a built-in item has the same id on every phone', () {
      expect(builtinId('Paneer'), 'builtin:paneer');
      expect(builtinId(' back  SQUAT'), builtinId('Back squat'));
      expect(isBuiltinId('builtin:paneer'), isTrue);
      expect(isBuiltinId('0b6f6a52-4a1d-4c5e-9d0e-6f3a2b1c9d8e'), isFalse);
      expect(builtinKeyOf('builtin:back squat'), 'back squat');
      expect(builtinKeyOf('0b6f6a52'), isNull);
    });

    test('lists of words are split and joined at commas', () {
      expect(commaList(' chapati, phulka ,, roti '), ['chapati', 'phulka', 'roti']);
      expect(commaList(null), isEmpty);
      expect(commaText(['steel bottle', ' ', 'flask ']), 'steel bottle, flask');
      expect(commaText(const []), isNull);
      expect(PartUnit.all, ['piece', 'serving', 'g', 'ml']);
    });
  });

  group('MastersRepository', () {
    late OjasDatabase db;
    late MastersRepository repo;
    late DateTime now;

    setUp(() {
      db = OjasDatabase(NativeDatabase.memory());
      now = DateTime(2026, 12, 24, 9);
      repo = MastersRepository(db, now: () => now);
    });
    tearDown(() => db.close());

    /// created_at, updated_at and deleted_at of a row, in Unix seconds.
    Future<(int, int, int?)> stamps(String table, String id) async {
      final codec = RowCodec(db);
      final row = (await codec.readOne(codec.tableNamed(table)!, id))!;
      return (row['created_at'] as int, row['updated_at'] as int, row['deleted_at'] as int?);
    }

    test('every write stamps updatedAt, and a delete is soft and undone by restoring', () async {
      var at = DateTime(2000);
      final kinds = <String, ({
        Future<String> Function() add,
        Future<void> Function(String id) edit,
        Future<void> Function(String id) delete,
        Future<void> Function(String id) restore,
        Future<int> Function() live,
      })>{
        'foods': (
          add: () => repo.addFood(FoodItemsCompanion.insert(name: 'Sattu', protein: 20)),
          edit: (id) => repo.updateFood(id, const FoodItemsCompanion(protein: Value(21))),
          delete: repo.deleteFood,
          restore: repo.restoreFood,
          live: () async => (await repo.watchFoods().first).length,
        ),
        'saved_meals': (
          add: () => repo.saveMeal(meal: SavedMealsCompanion.insert(description: 'Poha', proteinG: 9), parts: const []),
          edit: (id) => repo.updateSavedMeal(id, const SavedMealsCompanion(picture: Value('poha'))),
          delete: (id) async {
            at = await repo.deleteSavedMeal(id);
          },
          restore: (id) => repo.restoreSavedMeal(id, at),
          live: () async => (await db.select(db.savedMeals).get()).where((s) => s.deletedAt == null).length,
        ),
        'custom_exercises': (
          add: () => repo.addExercise(CustomExercisesCompanion.insert(
                name: 'Landmine press',
                kind: const Value(ExerciseKind.weighted),
                muscle: const Value(Muscle.shoulders),
              )),
          edit: (id) => repo.updateExercise(id, const CustomExercisesCompanion(sets: Value(4))),
          delete: repo.deleteExercise,
          restore: repo.restoreExercise,
          live: () async => (await repo.watchExercises().first).length,
        ),
        'activity_types': (
          add: () => repo.addActivityType(
                ActivityTypesCompanion.insert(name: 'Yoga class', category: KCategory.workout, icon: 'yoga', minutes: 60),
              ),
          edit: (id) => repo.updateActivityType(id, const ActivityTypesCompanion(minutes: Value(45))),
          delete: repo.deleteActivityType,
          restore: repo.restoreActivityType,
          live: () async => (await repo.watchActivityTypes().first).length,
        ),
        'routines': (
          add: () => repo.saveRoutine(routine: RoutinesCompanion.insert(name: 'Weekday'), items: const []),
          edit: (id) => repo.updateRoutine(id, const RoutinesCompanion(days: Value(DayMask.weekdays))),
          delete: (id) async {
            at = await repo.deleteRoutine(id);
          },
          restore: (id) => repo.restoreRoutine(id, at),
          live: () async => (await repo.watchRoutines().first).length,
        ),
        'water_presets': (
          add: () => repo.addWaterPreset(WaterPresetsCompanion.insert(name: 'Steel bottle', ml: 900)),
          edit: (id) => repo.updateWaterPreset(id, const WaterPresetsCompanion(ml: Value(950))),
          delete: repo.deleteWaterPreset,
          restore: repo.restoreWaterPreset,
          live: () async => (await repo.watchWaterPresets().first).length,
        ),
      };
      for (final MapEntry(key: table, value: k) in kinds.entries) {
        final made = now = DateTime(2026, 12, 24, 9);
        final id = await k.add();
        expect(await stamps(table, id), (sec(made), sec(made), null), reason: '$table: added');
        now = made.add(const Duration(minutes: 1));
        await k.edit(id);
        expect(await stamps(table, id), (sec(made), sec(now), null), reason: '$table: edited');
        now = made.add(const Duration(minutes: 2));
        await k.delete(id);
        expect(await stamps(table, id), (sec(made), sec(now), sec(now)), reason: '$table: deleted');
        expect(await k.live(), 0, reason: '$table: lists leave it out');
        now = made.add(const Duration(minutes: 3));
        await k.restore(id);
        expect(await stamps(table, id), (sec(made), sec(now), null), reason: '$table: restored');
        expect(await k.live(), 1, reason: '$table: back in the list');
      }
    });

    test('your change to a built-in food is one row, saved whole, and saving it after a reset brings it back', () async {
      final first = now;
      final id = await repo.saveBuiltinFood('Paneer', FoodItemsCompanion.insert(name: 'Paneer', protein: 18, hidden: const Value(true)));
      expect(id, 'builtin:paneer');

      now = first.add(const Duration(minutes: 5));
      final again = await repo.saveBuiltinFood(
        ' paneer',
        FoodItemsCompanion.insert(name: 'Paneer', protein: 19, aliases: const Value('cottage cheese')),
      );
      expect(again, id);
      var row = await db.select(db.foodItems).getSingle();
      expect((row.protein, row.aliases, row.hidden), (19.0, 'cottage cheese', false), reason: 'the new values, whole');
      expect((row.createdAt, row.updatedAt), (first, now));

      now = first.add(const Duration(minutes: 10));
      await repo.resetBuiltinFood('Paneer');
      expect(await repo.watchFoods().first, isEmpty);
      expect((await db.select(db.foodItems).getSingle()).deletedAt, now);

      // Changing it again after the reset: the same row comes back, with no clash on its id.
      now = first.add(const Duration(minutes: 15));
      await repo.saveBuiltinFood('Paneer', const FoodItemsCompanion(protein: Value(20)));
      row = await db.select(db.foodItems).getSingle();
      expect((row.name, row.protein, row.aliases, row.deletedAt), ('Paneer', 20.0, null, null));
      expect((row.createdAt, row.updatedAt), (first, now));
      expect((await repo.watchFoods().first).single.id, id);

      // Undo of a reset brings the change back as it was.
      await repo.resetBuiltinFood('PANEER');
      await repo.restoreFood(id);
      expect((await repo.watchFoods().first).single.protein, 20);
    });

    test('exercises, activity types and water sizes keep built-in changes the same way', () async {
      final kinds = <String, (String, Future<String> Function(), Future<void> Function())>{
        'custom_exercises': (
          'Back squat',
          () => repo.saveBuiltinExercise('Back squat', const CustomExercisesCompanion(sets: Value(5), hidden: Value(true))),
          () => repo.resetBuiltinExercise('back squat'),
        ),
        'activity_types': (
          'Morning walk',
          () => repo.saveBuiltinActivityType(
                'Morning walk',
                ActivityTypesCompanion.insert(name: 'Morning walk', category: KCategory.routine, icon: 'walk', minutes: 40),
              ),
          () => repo.resetBuiltinActivityType('Morning walk'),
        ),
        'water_presets': (
          'Glass',
          () => repo.saveBuiltinWaterPreset('Glass', WaterPresetsCompanion.insert(name: 'Glass', ml: 300)),
          () => repo.resetBuiltinWaterPreset('glass'),
        ),
      };
      final codec = RowCodec(db);
      for (final MapEntry(key: table, value: (name, save, reset)) in kinds.entries) {
        final id = await save();
        expect(id, builtinId(name), reason: table);
        await reset();
        expect(await save(), id, reason: '$table: saved again after a reset');
        final rows = await codec.read(codec.tableNamed(table)!);
        expect(rows, hasLength(1), reason: table);
        expect((rows.single['id'], rows.single['name'], rows.single['deleted_at']), (id, name, null), reason: table);
      }
    });

    test('a meal is saved with its parts, and deleted and brought back with them', () async {
      final id = await repo.saveMeal(
        meal: SavedMealsCompanion.insert(description: 'Chilla plate', proteinG: 23),
        parts: [mealPart('Moong dal chilla', 120, 11.4), mealPart('Curd', 100, 3.5), mealPart('Paneer', 50, 9)],
      );
      var parts = await repo.watchMealParts().first;
      expect([for (final p in parts) (p.foodName, p.position, p.savedMealId)], [
        ('Moong dal chilla', 0, id),
        ('Curd', 1, id),
        ('Paneer', 2, id),
      ]);

      // Saved again: parts are kept by id in the new order, and the one left out is deleted.
      now = now.add(const Duration(minutes: 1));
      final (curd, paneer) = (parts[1], parts[2]);
      await repo.saveMeal(
        id: id,
        meal: const SavedMealsCompanion(proteinG: Value(14)),
        parts: [mealPart('Paneer', 50, 9, id: paneer.id), mealPart('Curd', 150, 5.2, id: curd.id)],
      );
      parts = await repo.watchMealParts().first;
      expect([for (final p in parts) (p.id, p.position, p.grams)], [(paneer.id, 0, 50.0), (curd.id, 1, 150.0)]);
      final dropped = await (db.select(db.savedMealParts)..where((p) => p.foodName.equals('Moong dal chilla'))).getSingle();
      expect(dropped.deletedAt, now);
      expect((await db.select(db.savedMeals).getSingle()).proteinG, 14);

      // The meal goes with its parts at one time, even when the clock is mid-second.
      now = DateTime(2026, 12, 24, 9, 30, 15, 640);
      final at = await repo.deleteSavedMeal(id);
      expect(at, DateTime(2026, 12, 24, 9, 30, 15));
      expect(await repo.watchMealParts().first, isEmpty);
      expect((await db.select(db.savedMeals).getSingle()).deletedAt, at);
      final all = await db.select(db.savedMealParts).get();
      expect({for (final p in all) p.foodName: p.deletedAt}, {'Moong dal chilla': dropped.deletedAt, 'Curd': at, 'Paneer': at});

      // Undo brings back what went with it, not the part dropped before.
      now = now.add(const Duration(minutes: 1));
      await repo.restoreSavedMeal(id, now.subtract(const Duration(minutes: 1)));
      expect([for (final p in await repo.watchMealParts().first) p.foodName], ['Paneer', 'Curd']);
      expect((await db.select(db.savedMeals).getSingle()).deletedAt, isNull);
    });

    test('a routine is saved with its items, and deleted and brought back with them', () async {
      final id = await repo.saveRoutine(
        routine: RoutinesCompanion.insert(name: 'Weekday', days: const Value(DayMask.weekdays)),
        items: [item('Morning walk', 7 * 60), item('Deep work', 10 * 60), item('Read', 21 * 60)],
      );
      var items = await repo.watchRoutineItems().first;
      expect([for (final i in items) (i.title, i.position, i.routineId)], [
        ('Morning walk', 0, id),
        ('Deep work', 1, id),
        ('Read', 2, id),
      ]);

      now = now.add(const Duration(minutes: 1));
      await repo.saveRoutine(id: id, routine: const RoutinesCompanion(), items: [item('Morning walk', 6 * 60 + 30, id: items[0].id)]);
      items = await repo.watchRoutineItems().first;
      expect([for (final i in items) (i.title, i.startMin)], [('Morning walk', 6 * 60 + 30)]);

      now = now.add(const Duration(minutes: 1));
      final at = await repo.deleteRoutine(id);
      expect(await repo.watchRoutines().first, isEmpty);
      expect(await repo.watchRoutineItems().first, isEmpty);
      await repo.restoreRoutine(id, at);
      expect((await repo.watchRoutines().first).single.days, DayMask.weekdays);
      expect([for (final i in await repo.watchRoutineItems().first) i.title], ['Morning walk']);
      expect(await db.select(db.routineItems).get(), hasLength(3), reason: 'the two left out stay deleted');
    });

    test('one water size at a time is the one-tap amount', () async {
      final bottle = await repo.addWaterPreset(WaterPresetsCompanion.insert(name: 'Steel bottle', ml: 900));
      await repo.addWaterPreset(WaterPresetsCompanion.insert(name: 'Flask', ml: 600, oneTap: const Value(true)));
      final glass = await repo.saveBuiltinWaterPreset('Glass', WaterPresetsCompanion.insert(name: 'Glass', ml: 250));
      Future<List<String>> oneTap() async => [for (final w in await repo.watchWaterPresets().first) if (w.oneTap) w.name];

      await repo.useForOneTap(bottle);
      expect(await oneTap(), ['Steel bottle']);
      await repo.useForOneTap(glass);
      expect(await oneTap(), ['Glass']);
      await repo.useForOneTap(null);
      expect(await oneTap(), isEmpty);
    });

    test('several changes in one go, such as new positions after a move', () async {
      final a = await repo.addWaterPreset(WaterPresetsCompanion.insert(name: 'Mug', ml: 350));
      final b = await repo.addWaterPreset(WaterPresetsCompanion.insert(name: 'Flask', ml: 600, position: const Value(1)));
      now = now.add(const Duration(minutes: 1));
      await repo.updateWaterPresets({a: const WaterPresetsCompanion(position: Value(1)), b: const WaterPresetsCompanion(position: Value(0))});
      expect([for (final w in await repo.watchWaterPresets().first) w.name], ['Flask', 'Mug']);
      expect((await stamps('water_presets', a)).$2, sec(now));

      final yoga = await repo.addActivityType(
        ActivityTypesCompanion.insert(name: 'Yoga class', category: KCategory.workout, icon: 'yoga', minutes: 60, position: const Value(1)),
      );
      await repo.addActivityType(ActivityTypesCompanion.insert(name: 'Swim', category: KCategory.workout, icon: 'run', minutes: 45));
      await repo.updateActivityTypes({yoga: const ActivityTypesCompanion(position: Value(-1))});
      expect([for (final t in await repo.watchActivityTypes().first) t.name], ['Yoga class', 'Swim']);

      final week = await repo.saveRoutine(routine: RoutinesCompanion.insert(name: 'Weekday'), items: const []);
      await repo.saveRoutine(routine: RoutinesCompanion.insert(name: 'Weekend', position: const Value(-1)), items: const []);
      await repo.updateRoutines({week: const RoutinesCompanion(position: Value(-2))});
      expect([for (final r in await repo.watchRoutines().first) r.name], ['Weekday', 'Weekend']);
    });

    test('work done in one transaction happens all together or not at all', () async {
      await expectLater(
        repo.transaction(() async {
          await repo.addFood(FoodItemsCompanion.insert(name: 'Sattu', protein: 20));
          throw StateError('stop');
        }),
        throwsStateError,
      );
      expect(await db.select(db.foodItems).get(), isEmpty);
    });
  });

  group('MastersController', () {
    test('holds every list, with parts and items by their meal and routine, and follows changes', () async {
      final db = OjasDatabase(NativeDatabase.memory());
      final masters = MastersController(db);
      addTearDown(() async {
        masters.dispose();
        await db.close();
      });
      await until(() => masters.loaded);
      expect(masters.foods, isEmpty);

      final meal = await masters.saveMeal(
        meal: SavedMealsCompanion.insert(description: 'Chilla plate', proteinG: 15),
        parts: [mealPart('Moong dal chilla', 120, 11.4), mealPart('Curd', 100, 3.5)],
      );
      final routine = await masters.saveRoutine(
        routine: RoutinesCompanion.insert(name: 'Weekday'),
        items: [item('Morning walk', 7 * 60), item('Deep work', 10 * 60)],
      );
      final sattu = await masters.addFood(FoodItemsCompanion.insert(name: 'Sattu', protein: 20));
      final paneer = await masters.saveBuiltinFood('Paneer', FoodItemsCompanion.insert(name: 'Paneer', protein: 19));
      final press = await masters.addExercise(CustomExercisesCompanion.insert(name: 'Landmine press'));
      final yoga = await masters.addActivityType(
        ActivityTypesCompanion.insert(name: 'Yoga class', category: KCategory.workout, icon: 'yoga', minutes: 60),
      );
      final bottle = await masters.addWaterPreset(WaterPresetsCompanion.insert(name: 'Steel bottle', ml: 900));
      await until(() =>
          masters.foods.length == 2 &&
          masters.partsOf(meal).length == 2 &&
          masters.itemsOf(routine).length == 2 &&
          masters.exercises.isNotEmpty &&
          masters.activityTypes.isNotEmpty &&
          masters.routines.isNotEmpty &&
          masters.waterPresets.isNotEmpty);

      expect([for (final f in masters.foods) f.name], ['Paneer', 'Sattu']);
      expect(masters.foodById(sattu)!.protein, 20);
      expect(masters.foodById(builtinId('paneer'))!.id, paneer);
      expect([for (final p in masters.partsOf(meal)) p.foodName], ['Moong dal chilla', 'Curd']);
      expect([for (final i in masters.itemsOf(routine)) i.title], ['Morning walk', 'Deep work']);
      expect(masters.partsOf('another meal'), isEmpty);
      expect(masters.mealParts.keys, [meal]);
      expect(masters.routineItems.keys, [routine]);
      expect(masters.exerciseById(press)!.name, 'Landmine press');
      expect(masters.activityTypeById(yoga)!.minutes, 60);
      expect(masters.routineById(routine)!.name, 'Weekday');
      expect(masters.waterPresetById(bottle)!.ml, 900);
      expect(masters.foodById(null), isNull);

      var heard = 0;
      masters.addListener(() => heard++);
      final at = await masters.deleteSavedMeal(meal);
      await until(() => masters.partsOf(meal).isEmpty);
      expect(heard, greaterThan(0));
      await masters.restoreSavedMeal(meal, at);
      await until(() => masters.partsOf(meal).length == 2);

      await masters.resetBuiltinFood('Paneer');
      await until(() => masters.foodById(paneer) == null);
      await masters.restoreFood(paneer);
      await until(() => masters.foodById(paneer) != null);
    });

    testWidgets('screens find it through MastersScope, and nothing outside one', (tester) async {
      late OjasDatabase db;
      late MastersController masters;
      await tester.runAsync(() async {
        db = OjasDatabase(NativeDatabase.memory());
        masters = MastersController(db);
        await until(() => masters.loaded);
      });
      MastersController? read, watched, outside;
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Column(children: [
          MastersScope(
            controller: masters,
            child: Builder(builder: (context) {
              read = MastersScope.of(context);
              watched = MastersScope.watch(context);
              return const SizedBox();
            }),
          ),
          Builder(builder: (context) {
            outside = MastersScope.maybeOf(context) ?? MastersScope.maybeWatch(context);
            return const SizedBox();
          }),
        ]),
      ));
      expect(read, same(masters));
      expect(watched, same(masters));
      expect(outside, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        masters.dispose();
        await db.close();
      });
    });
  });
}
