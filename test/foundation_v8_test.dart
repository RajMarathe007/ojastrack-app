import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/masters_repository.dart';
import 'package:ojastrack/data/rows.dart';
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/training_types.dart';
import 'package:ojastrack/features/backup/export.dart';

/// The tables version 8 added (Masters), by their names in the database.
const mastersTables = [
  'foods',
  'saved_meal_parts',
  'custom_exercises',
  'activity_types',
  'routines',
  'routine_items',
  'water_presets',
];

Future<List<String>> columnsOf(OjasDatabase db, String table) async =>
    [for (final c in await db.customSelect('PRAGMA table_info($table)').get()) c.read<String>('name')];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test('a version 7 database gains the Masters tables and saved meal pictures, and keeps its data', () async {
    final dir = Directory.systemTemp.createTempSync('ojas');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/v7.db');
    var d = OjasDatabase(NativeDatabase(file));
    await d.into(d.savedMeals).insert(
          SavedMealsCompanion.insert(description: 'Protein shake', slot: const Value('Snack'), proteinG: 24, kcal: const Value(180)),
        );
    for (final t in mastersTables) {
      await d.customStatement('DROP TABLE $t');
    }
    // saved_meals as version 7 had it, without a picture.
    await d.customStatement('ALTER TABLE saved_meals DROP COLUMN picture');
    await d.customStatement('PRAGMA user_version = 7');
    await d.close();

    d = OjasDatabase(NativeDatabase(file)); // migrates 7 → 8
    addTearDown(d.close);
    final shake = await d.select(d.savedMeals).getSingle();
    expect((shake.description, shake.slot, shake.proteinG, shake.kcal, shake.picture), ('Protein shake', 'Snack', 24, 180, null));
    expect(await columnsOf(d, 'saved_meals'), contains('picture'));
    expect((await d.customSelect('PRAGMA user_version').getSingle()).data.values.first, 8);

    // The new tables are there, with nothing in them, and take rows.
    final codec = RowCodec(d);
    for (final t in mastersTables) {
      expect(await codec.count(codec.tableNamed(t)!), 0, reason: '$t starts empty');
    }
    await MastersRepository(d).updateSavedMeal(shake.id, const SavedMealsCompanion(picture: Value('shake')));
    expect((await d.select(d.savedMeals).getSingle()).picture, 'shake');
    final repo = MastersRepository(d);
    await repo.addFood(FoodItemsCompanion.insert(name: 'Sattu', protein: 20));
    await repo.saveMeal(
      id: shake.id,
      meal: const SavedMealsCompanion(),
      parts: [
        const SavedMealPartsCompanion(
          foodName: Value('Whey'),
          amount: Value(1),
          unit: Value(PartUnit.serving),
          grams: Value(30),
          protein: Value(24),
        ),
      ],
    );
    await repo.addExercise(CustomExercisesCompanion.insert(
      name: 'Landmine press',
      kind: const Value(ExerciseKind.weighted),
      muscle: const Value(Muscle.shoulders),
    ));
    await repo.addActivityType(ActivityTypesCompanion.insert(name: 'Yoga class', category: KCategory.workout, icon: 'yoga', minutes: 60));
    await repo.saveRoutine(
      routine: RoutinesCompanion.insert(name: 'Weekday'),
      items: [
        const RoutineItemsCompanion(
          title: Value('Morning walk'),
          category: Value(KCategory.routine),
          icon: Value('walk'),
          startMin: Value(7 * 60),
          minutes: Value(30),
        ),
      ],
    );
    await repo.addWaterPreset(WaterPresetsCompanion.insert(name: 'Steel bottle', ml: 900));
    for (final t in mastersTables) {
      expect(await codec.count(codec.tableNamed(t)!), 1, reason: t);
    }
  });

  test('a version 7 database whose saved meals already have a picture upgrades as well', () async {
    final dir = Directory.systemTemp.createTempSync('ojas');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/v7.db');
    var d = OjasDatabase(NativeDatabase(file));
    await d.into(d.savedMeals).insert(SavedMealsCompanion.insert(description: 'Poha', proteinG: 9, picture: const Value('poha')));
    for (final t in mastersTables) {
      await d.customStatement('DROP TABLE $t');
    }
    await d.customStatement('PRAGMA user_version = 7');
    await d.close();

    d = OjasDatabase(NativeDatabase(file));
    addTearDown(d.close);
    expect((await d.select(d.savedMeals).getSingle()).picture, 'poha');
    expect([for (final c in await columnsOf(d, 'saved_meals')) if (c == 'picture') c], hasLength(1));
    expect(await d.select(d.foodItems).get(), isEmpty);
  });

  test('a new phone has the Masters tables, with none of the built-in items as rows', () async {
    final db = OjasDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    expect(db.schemaVersion, 8);
    final codec = RowCodec(db);
    for (final t in mastersTables) {
      expect(await codec.count(codec.tableNamed(t)!), 0, reason: t);
    }
  });

  test('the Masters tables sync, back up and export, each after the table its rows belong to', () {
    final db = OjasDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final codec = RowCodec(db);
    final all = [for (final t in codec.allTables) t.actualTableName];
    final synced = {for (final t in codec.syncTables) t.actualTableName};
    final backedUp = {for (final t in codec.backupTables) t.actualTableName};
    final exported = {for (final t in DataExporter(db).tables) t.actualTableName};
    // The server takes any table whose name looks like this.
    final serverName = RegExp(r'^[a-z][a-z0-9_]{0,63}$');
    for (final t in mastersTables) {
      final table = codec.tableNamed(t)!;
      expect(synced, contains(t));
      expect(backedUp, contains(t));
      expect(exported, contains(t));
      expect(serverName.hasMatch(t), isTrue, reason: t);
      expect(codec.keyColumn(table), 'id');
      expect(codec.hasUpdatedAt(table), isTrue, reason: '$t: sync picks rows by updated_at');
      expect(table.$columns.any((c) => c.name == 'deleted_at'), isTrue, reason: '$t: deletes are soft');
      expect(table.uniqueKeys, isEmpty, reason: '$t: sync would drop one of two rows sharing a value');
    }
    expect(all.indexOf('saved_meals'), lessThan(all.indexOf('saved_meal_parts')));
    expect(all.indexOf('routines'), lessThan(all.indexOf('routine_items')));
    expect(db.foodItems.actualTableName, 'foods');
  });
}
