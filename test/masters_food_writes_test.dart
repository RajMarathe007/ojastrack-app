import 'package:drift/drift.dart'
    show BooleanExpressionOperators, InvalidDataException, OrderingTerm, Value, driftRuntimeOptions;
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
import 'package:ojastrack/features/masters/meal_editor.dart' show mealNameMaxLength;
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/meals/my_meal_picker.dart' show mealTimes, mealTimesChoices;

import 'support/interviews_rig.dart' show until;
import 'support/masters_rig.dart' show builtInFoodChanges;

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

    // Saving it again under the same name (in any case) finds it and leaves
    // it as it is, as logging it with its star on does...
    const more = MealValues(slot: 'Breakfast', description: 'protein  OATS', proteinG: 34, kcal: 420);
    expect(await meals.save(more), id);
    final kept = await mealRow(id);
    expect([kept.proteinG, kept.kcal], [30, 400]);
    // ...unless it is to take the new numbers, as when you turn its star on.
    expect(await meals.save(more, update: true), id);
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
      await meals.save(const MealValues(slot: 'Lunch', description: 'Kimchi eggs', proteinG: 50), update: true),
      mealId,
    );
    expect((await mealRow(mealId)).proteinG, 17);
  });

  /// Saves one of your meals called [name], made of [parts]; returns its id.
  Future<String> mealOf(String name, List<MealPartDraft> parts) {
    final book = masters.foodBook;
    return masters.saveMeal(
      meal: mealTotals(totalOf(parts, book)).copyWith(description: Value(name)),
      parts: [for (final p in parts) p.toCompanion(book)],
    );
  }

  test('any number of a meal with a long name makes a log the database keeps', () async {
    final logs = MealRepository(db);
    final written = <String>[];
    for (final name in ['Protein oats ${'x' * 187}', '🥣' * 100, 'Rice and dal ${'🥣' * 93}x']) {
      expect(name.length, mealNameMaxLength, reason: name);
      final row = await mealRow(await mealOf(name, const []));
      for (final times in mealTimesChoices) {
        final v = mealTimes(row, times, slot: 'Lunch');
        expect(v.description.length, lessThanOrEqualTo(mealNameMaxLength), reason: '$times × $name');
        expect(v.description, times == 1 ? name : endsWith('…'), reason: '$times × $name');
        written.add(v.description);
        await logs.add('2026-12-24', DateTime(2026, 12, 24, 13), v);
      }
    }
    // Cut between letters, never inside one, so each is kept as it was.
    expect(written.where((d) => d.contains(RegExp(r'[\ud800-\udbff](?![\udc00-\udfff])'))), isEmpty);
    expect((await db.select(db.mealLogs).get()).map((l) => l.description), unorderedEquals(written));
  });

  test('clearing a food\'s piece keeps the weight of the parts counted in pieces', () async {
    final roti = masters.foodBook.byId(builtinId('roti'))!;
    final lunch = await mealOf('Lunch plate', [MealPartDraft.of(roti, amount: 2)]);
    final dinner = await mealOf('Dinner plate', [MealPartDraft.of(roti, amount: 3)]);
    expect((await partRows(lunch)).single.grams, 80);

    await masters.saveFood(roti, FoodDraft.of(roti)..pieceG = null);
    // 2 rotis were 80 g, one serving; 3 were 120 g.
    final two = (await partRows(lunch)).single;
    expect([two.amount, two.unit, two.grams], [1, PartUnit.serving, 80]);
    expect(two.protein, closeTo(6.4, 1e-9));
    expect((await mealRow(lunch)).proteinG, 6);
    final three = (await partRows(dinner)).single;
    expect([three.amount, three.unit, three.grams], [120, PartUnit.g, 120]);
    expect(three.protein, closeTo(9.6, 1e-9));
    expect((await mealRow(dinner)).proteinG, 10);
  });

  /// Two of your foods called "Protein shake", as two phones can each add
  /// one while offline: the older came from the other phone, with a meal
  /// made of it; the one added here is newer, so it is the one kept.
  Future<({String older, FoodEntry kept, String meal})> twoShakes() async {
    final t = DateTime(2020, 1, 1, 9);
    await db.into(db.foodItems).insert(FoodItemsCompanion.insert(
          id: const Value('phone-a'),
          name: 'Protein shake',
          protein: 20,
          createdAt: Value(t),
          updatedAt: Value(t),
        ));
    final kept = await addFood(FoodDraft(name: 'Protein shake', protein: 30, servingG: 300));
    await until(masters, () => masters.foods.length == 2);
    final meal = await masters.saveMeal(
      meal: const SavedMealsCompanion(description: Value('Shake and eggs'), proteinG: Value(33)),
      parts: [
        const SavedMealPartsCompanion(
          foodId: Value('phone-a'),
          foodName: Value('Protein shake'),
          amount: Value(1),
          unit: Value(PartUnit.serving),
          grams: Value(100),
          protein: Value(20),
        ),
        MealPartDraft.of(masters.foodBook.byId(builtinId('egg'))!, amount: 2).toCompanion(masters.foodBook),
      ],
    );
    return (older: 'phone-a', kept: kept, meal: meal);
  }

  test('two of your foods with one name are one; deleting it takes the other with it', () async {
    final s = await twoShakes();
    expect(masters.foodBook.yoursCount, 1);
    expect(masters.foodBook.byId(s.older), same(masters.foodBook.byId(s.kept.id)));

    await masters.deleteOwnFood(s.kept.id);
    await until(masters, () => masters.foods.isEmpty);
    expect(masters.foodBook.named('Protein shake'), isNull);
    expect((await masters.repo.foodRow(s.older))!.deletedAt, isNotNull);
    // The meal made of the older one is made of the kept one, with its values.
    final shake = (await partRows(s.meal)).first;
    expect(shake.foodId, s.kept.id);
    expect(shake.grams, 300);
    expect(shake.protein, closeTo(90, 1e-9));
    expect((await mealRow(s.meal)).proteinG, (90 + 12.6).round());

    // Undo brings back one food, and no older one with it.
    await masters.restoreFood(s.kept.id);
    await until(masters, () => masters.foods.isNotEmpty);
    expect(masters.foodBook.yoursCount, 1);
    expect(masters.foodBook.named('Protein shake')!.id, s.kept.id);
    expect(masters.foodBook.sameNameIds(s.kept.id), isEmpty);
  });

  test('renaming one of two foods with one name leaves no older one behind', () async {
    final s = await twoShakes();
    await masters.saveFood(s.kept, FoodDraft.of(s.kept)..name = 'Whey shake');
    await until(masters, () => masters.foodBook.named('Whey shake') != null);
    expect(masters.foodBook.named('Protein shake'), isNull);
    expect(masters.foodBook.yoursCount, 1);
    final shake = (await partRows(s.meal)).first;
    expect([shake.foodId, shake.foodName], [s.kept.id, 'Whey shake']);
    expect(shake.protein, closeTo(90, 1e-9));
  });

  test('a copy of a food is named "(copy)", cut to fit a food\'s name', () async {
    expect(copyFoodName(' Protein shake '), 'Protein shake (copy)');
    const long = 'Homemade paneer tikka wrap with mint chutney and onion rings';
    expect(long.length, foodNameMaxLength);
    final copy = copyFoodName(long);
    expect(copy, 'Homemade paneer tikka wrap with mint chutney and onio (copy)');
    expect(copy.length, foodNameMaxLength);
    // Cut between letters, never inside one.
    expect(copyFoodName('🥟' * 30), '${'🥟' * 26} (copy)'); // 60 as the database counts them
    // A name of its own, so the copy can be saved as it is.
    await addFood(FoodDraft(name: long, protein: 12));
    expect(FoodDraft(name: copy, protein: 12).problems(masters.foodBook), isEmpty);
  });

  test('other names are counted as they are kept, so what the editor lets through is kept', () async {
    final book = masters.foodBook;
    // 40 names with commas between: 199 letters as typed, but each comma is
    // kept with a space after it, 238 in all.
    final many = [for (var i = 0; i < 40; i++) 'n${'$i'.padLeft(3, '0')}'].join(',');
    expect(many.length, 199);
    final tooLong = FoodDraft(name: 'Trail mix', aliases: many, protein: 15);
    expect(tooLong.problems(book), {FoodField.aliases: 'At most 200 letters in all'});
    // What the check keeps from happening: the database refuses them.
    await expectLater(masters.saveFood(null, tooLong), throwsA(isA<InvalidDataException>()));
    // 101 emoji are 202 as the database counts them.
    expect(FoodDraft(name: 'Trail mix', aliases: '🥜' * 101, protein: 15).problems(book).keys, [FoodField.aliases]);
    // 200 are let through, and kept.
    final most = FoodDraft(name: 'Trail mix', aliases: '${'gorp, ' * 32}scroggin', protein: 15);
    expect(commaText(commaList(most.aliases))!.length, foodAliasesMaxLength);
    expect(most.problems(book), isEmpty);
    final saved = await addFood(most);
    expect(saved.aliases, hasLength(33));
  });

  test('a built-in food saved with any one value changed shows as changed; hidden alone does not', () async {
    for (final e in FoodBook.builtIn.entries) {
      final b = e.builtin!, id = builtinId(b.name);
      Future<FoodEntry> stored() async => FoodBook.of([(await masters.repo.foodRow(id))!]).byId(id)!;
      for (final (field, change) in builtInFoodChanges(b)) {
        await masters.changeBuiltinFood(b, change(FoodDraft.of(e)).toCompanion(builtin: b));
        expect((await stored()).isEdited, isTrue, reason: '${b.name}: $field');
      }
      await masters.saveFood(e, FoodDraft.of(e)..hidden = true);
      final hidden = await stored();
      expect([hidden.hidden, hidden.isEdited], [true, false], reason: b.name);
    }
  });
}
