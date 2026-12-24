import 'package:drift/drift.dart' show BooleanExpressionOperators, OrderingTerm, Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/domain/food_book.dart';
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/domain/nutrition.dart';
import 'package:ojastrack/features/masters/food_writes.dart';
import 'package:ojastrack/features/masters/masters_controller.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';

import 'support/interviews_rig.dart' show until;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late OjasDatabase db;
  late MastersController masters;

  setUp(() async {
    db = OjasDatabase(NativeDatabase.memory());
    masters = MastersController(db);
    await until(masters, () => masters.loaded);
  });

  tearDown(() async {
    masters.dispose();
    await db.close();
  });

  Future<SavedMealRow> mealRow(String id) => (db.select(db.savedMeals)..where((s) => s.id.equals(id))).getSingle();

  Future<List<SavedMealPartRow>> partRows(String id) => (db.select(db.savedMealParts)
        ..where((p) => p.savedMealId.equals(id) & p.deletedAt.isNull())
        ..orderBy([(p) => OrderingTerm.asc(p.position)]))
      .get();

  Future<FoodEntry> addFood(FoodDraft draft) async {
    final id = await masters.saveFood(null, draft);
    await until(masters, () => masters.foodBook.byId(id) != null);
    return masters.foodBook.byId(id)!;
  }

  /// "Kimchi eggs": 200 g of your kimchi and 2 eggs.
  Future<(String, FoodEntry)> kimchiEggs() async {
    final kimchi = await addFood(FoodDraft(name: 'Kimchi', protein: 2, carbs: 4, fat: 1, kcal: 30));
    final book = masters.foodBook;
    final parts = [
      MealPartDraft.of(kimchi, amount: 200, unit: PartUnit.g),
      MealPartDraft.of(book.byId(builtinId('egg'))!, amount: 2),
    ];
    final id = await masters.saveMeal(
      meal: mealTotals(totalOf(parts, book)).copyWith(description: const Value('Kimchi eggs'), slot: const Value('Lunch')),
      parts: [for (final p in parts) p.toCompanion(book)],
    );
    return (id, kimchi);
  }

  test('a meal made of foods adds up its parts', () async {
    final (id, _) = await kimchiEggs();
    final meal = await mealRow(id);
    // 200 g kimchi: 4 g protein, 8 carbs, 2 fat, 60 kcal; 2 eggs (100 g): 12.6, 0.7, 9.5, 143.
    expect([meal.proteinG, meal.carbsG, meal.fatG, meal.kcal], [17, 9, 12, 203]);
    final parts = await partRows(id);
    expect(parts.map((p) => p.foodName), ['Kimchi', 'egg']);
    expect(parts.map((p) => p.unit), [PartUnit.g, PartUnit.piece]);
    expect(parts.last.grams, 100);
    expect(parts.last.foodId, builtinId('egg'));
  });

  test('changing a food works its meals out again; a meal already logged stays', () async {
    final (id, kimchi) = await kimchiEggs();
    final logs = MealRepository(db);
    final logId = await logs.add(
      '2026-12-01',
      DateTime(2026, 12, 1, 13),
      const MealValues(slot: 'Lunch', description: 'Kimchi eggs', proteinG: 17, carbsG: 9, fatG: 12, kcal: 203),
    );

    // Your own food: 3 g protein in 100 g, calories now unknown.
    await masters.saveFood(kimchi, FoodDraft.of(kimchi)
      ..protein = 3
      ..kcal = null);
    var meal = await mealRow(id);
    expect(meal.proteinG, 19); // 6 + 12.6
    expect(meal.kcal, isNull); // the kimchi's calories are unknown now
    expect((await partRows(id)).first.protein, closeTo(6, 1e-9));

    // A built-in food you change: eggs with 14 g in 100 g.
    final egg = masters.foodBook.byId(builtinId('egg'))!;
    await masters.saveFood(egg, FoodDraft.of(egg)..protein = 14);
    meal = await mealRow(id);
    expect(meal.proteinG, 20); // 6 + 14

    // Reset, and Undo.
    await masters.resetFood(egg.builtin!);
    expect((await mealRow(id)).proteinG, 19);
    await masters.undoResetFood(egg.builtin!);
    expect((await mealRow(id)).proteinG, 20);

    // Renaming your food renames its part too.
    await until(masters, () => masters.foodBook.byId(kimchi.id)!.food.per100.protein == 3);
    final now = masters.foodBook.byId(kimchi.id)!;
    await masters.saveFood(now, FoodDraft.of(now)..name = 'Napa kimchi');
    expect((await partRows(id)).first.foodName, 'Napa kimchi');

    final log = await (db.select(db.mealLogs)..where((m) => m.id.equals(logId))).getSingle();
    expect([log.description, log.proteinG, log.carbsG, log.fatG, log.kcal], ['Kimchi eggs', 17, 9, 12, 203]);
  });

  test('a built-in food saved just as the app has it stays built in', () async {
    final paneer = masters.foodBook.byId(builtinId('paneer'))!;
    await masters.saveFood(paneer, FoodDraft.of(paneer));
    expect(await masters.repo.foodRow(builtinId('paneer')), isNull);
    // Hidden, then shown again: the row goes back to being reset.
    await masters.saveFood(paneer, FoodDraft.of(paneer)..hidden = true);
    await until(masters, () => masters.foodBook.byId(builtinId('paneer'))!.hidden);
    final hidden = masters.foodBook.byId(builtinId('paneer'))!;
    expect(hidden.isEdited, isFalse);
    await masters.saveFood(hidden, FoodDraft.of(hidden)..hidden = false);
    expect((await masters.repo.foodRow(builtinId('paneer')))!.deletedAt, isNotNull);
  });

  test('a part whose food is gone keeps its values, in step with its amount', () async {
    final (id, kimchi) = await kimchiEggs();
    await masters.deleteFood(kimchi.id);
    await until(masters, () => masters.foodBook.byId(kimchi.id) == null);
    final draft = MealPartDraft.ofRow((await partRows(id)).first)..amount = 400;
    final (grams, n) = draft.worked(masters.foodBook);
    expect(grams, 400);
    expect(n.protein, closeTo(8, 1e-9));
    expect(n.kcal, closeTo(120, 1e-9));
    expect(draft.toCompanion(masters.foodBook).foodName.value, 'Kimchi');
  });

  test('a saved meal takes new numbers and a new name; older logs keep theirs', () async {
    final clock = OjasClock();
    final meals = MealController(db, clock);
    addTearDown(() {
      meals.dispose();
      clock.dispose();
    });
    await until(meals, () => meals.loaded);
    const oats = MealValues(slot: 'Breakfast', description: 'Protein oats', proteinG: 30, kcal: 400);
    final id = await meals.save(oats);
    await until(meals, () => meals.saved.length == 1);
    final logId = await meals.add(oats);

    // Saving it again under the same name (in any case) updates it.
    expect(
      await meals.save(const MealValues(slot: 'Breakfast', description: 'protein  OATS', proteinG: 34, kcal: 420)),
      id,
    );
    await until(meals, () => meals.saved.single.proteinG == 34);
    expect(meals.saved.single.kcal, 420);
    expect(meals.saved.single.description, 'Protein oats');

    // Renamed in its editor.
    await masters.saveMeal(
      id: id,
      meal: const SavedMealsCompanion(description: Value('Oats bowl'), proteinG: Value(34), kcal: Value(420)),
      parts: const [],
    );
    await until(meals, () => meals.saved.single.description == 'Oats bowl');
    expect(meals.saved, hasLength(1));
    final log = await (db.select(db.mealLogs)..where((m) => m.id.equals(logId))).getSingle();
    expect([log.description, log.proteinG], ['Protein oats', 30]);

    // A meal made of foods keeps the numbers its foods give.
    final (mealId, _) = await kimchiEggs();
    await until(meals, () => meals.saved.length == 2);
    expect(
      await meals.save(const MealValues(slot: 'Lunch', description: 'Kimchi eggs', proteinG: 50)),
      mealId,
    );
    expect((await mealRow(mealId)).proteinG, 17);
  });
}
