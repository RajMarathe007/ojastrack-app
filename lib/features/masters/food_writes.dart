/// Saving foods and your meals so that each of your meals made of foods
/// keeps totals that match its foods as they are now. Meals you logged are
/// copies, so none of this changes a day already logged.
library;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart' show StringCharacters;

import '../../data/db/database.dart';
import '../../domain/food_book.dart';
import '../../domain/food_estimate.dart';
import '../../domain/masters.dart';
import 'masters_controller.dart';

/// The numbers of one of your meals as the saved meal keeps them: the sum
/// of its parts, rounded.
SavedMealsCompanion mealTotals(Nutrients n) => SavedMealsCompanion(
      proteinG: Value(n.protein.round()),
      carbsG: Value(n.carbs?.round()),
      fatG: Value(n.fat?.round()),
      kcal: Value(n.kcal?.round()),
    );

/// What a part of one of your meals gave when it was last worked out.
Nutrients partNutrients(SavedMealPartRow p) => Nutrients(p.protein, carbs: p.carbs, fat: p.fat, kcal: p.kcal);

/// [name] cut to fit a part's copy of its food's name.
String partFoodName(String name) {
  final t = name.trim();
  return t.length <= 60 ? t : t.substring(0, 60).trim();
}

/// The longest a food's name can be.
const foodNameMaxLength = 60;

/// The longest its other names can be, all together.
const foodAliasesMaxLength = 200;

/// The longest a serving's or a piece's word can be ("bowl", "roti").
const foodWordMaxLength = 20;

/// The most a serving or a piece can weigh, in grams or ml.
const foodSizeMax = 5000.0;

/// How far protein, carbs and fat together may go past what the food
/// weighs, in grams per 100, as labels round each of them.
const _labelRounding = 2.0;

/// "Protein shake (copy)" for Protein shake, cut at a whole letter to fit
/// a food's name.
String copyFoodName(String name) {
  const tail = ' (copy)';
  final n = name.trim();
  if (n.length + tail.length <= foodNameMaxLength) return '$n$tail';
  final kept = StringBuffer();
  for (final c in n.characters) {
    if (kept.length + c.length > foodNameMaxLength - tail.length) break;
    kept.write(c);
  }
  return '${kept.toString().trimRight()}$tail';
}

/// The fields of the food editor that can be wrong. Protein to calories
/// stay right after the name: the editor finds them by their place.
enum FoodField { name, protein, carbs, fat, kcal, serving, piece, aliases }

/// A food's values as the editor holds them: always per 100 g (or 100 ml),
/// however they are shown. Null carbs, fat or calories are unknown.
class FoodDraft {
  FoodDraft({
    this.name = '',
    this.aliases = '',
    this.category = FoodCategory.other,
    this.liquid = false,
    this.protein,
    this.carbs,
    this.fat,
    this.kcal,
    this.servingG = 100,
    this.servingWord = '',
    this.pieceG,
    this.pieceWord = '',
    this.picture,
    this.hidden = false,
  });

  /// The food [e] as it is now.
  factory FoodDraft.of(FoodEntry e) {
    final f = e.food, r = e.row, b = e.builtin;
    final ownWord = r?.pieceWord?.trim() ?? '';
    return FoodDraft(
      name: e.name,
      aliases: commaText(e.aliases) ?? '',
      category: f.category,
      liquid: e.liquid,
      protein: f.per100.protein,
      carbs: f.knowsCarbs ? f.per100.carbs : null,
      fat: f.knowsFat ? f.per100.fat : null,
      kcal: f.knowsKcal ? f.per100.kcal : null,
      servingG: f.servingG,
      servingWord: r?.servingLabel?.trim() ?? '',
      pieceG: f.pieceG,
      pieceWord: ownWord.isNotEmpty || b == null || f.pieceG == null ? ownWord : builtInPieceWord(b),
      picture: e.picture,
      hidden: e.hidden,
    );
  }

  String name;

  /// Other names, with commas between.
  String aliases;

  /// A [FoodCategory] key.
  String category;
  bool liquid;
  double? protein;
  double? carbs;
  double? fat;
  double? kcal;

  /// Grams (or ml) in one usual serving, and what it is called.
  double? servingG;
  String servingWord;

  /// Grams in one piece, when it is counted in pieces, and what a piece is
  /// called.
  double? pieceG;
  String pieceWord;

  /// A picture key, or null for the one its name suggests.
  String? picture;
  bool hidden;

  /// What is wrong, by field; empty when it can be saved. A name already
  /// used by a food in [book] other than the food [id] is refused.
  Map<FoodField, String> problems(FoodBook book, {String? id}) {
    final out = <FoodField, String>{};
    final n = name.trim();
    if (n.isEmpty) {
      out[FoodField.name] = 'Give it a name';
    } else if (n.length > foodNameMaxLength) {
      out[FoodField.name] = 'At most $foodNameMaxLength letters';
    } else if (book.named(n) case final other? when other.id != id) {
      out[FoodField.name] = 'There is already a food called ${other.name}';
    }
    final p = protein;
    if (p == null) {
      out[FoodField.protein] = 'Add the protein';
    } else if (!p.isFinite || p < 0 || p > 100) {
      out[FoodField.protein] = 'More than the food weighs';
    }
    for (final (field, v) in [(FoodField.carbs, carbs), (FoodField.fat, fat)]) {
      if (v != null && (!v.isFinite || v < 0 || v > 100)) out[field] = 'More than the food weighs';
    }
    // Together they can't weigh more than the food either, as values typed
    // for the wrong size often do. Said under protein, the widest field.
    const weighed = [FoodField.protein, FoodField.carbs, FoodField.fat];
    if (p != null && !weighed.any(out.containsKey) && p + (carbs ?? 0) + (fat ?? 0) > 100 + _labelRounding) {
      out[FoodField.protein] = 'Protein, carbs and fat weigh more than the food';
    }
    final k = kcal;
    if (k != null && (!k.isFinite || k < 0 || k > 900)) out[FoodField.kcal] = 'More than any food has';
    final s = servingG;
    if (s == null || !s.isFinite || s <= 0) {
      out[FoodField.serving] = 'Add how much one serving is';
    } else if (s > foodSizeMax) {
      out[FoodField.serving] = 'At most ${foodSizeMax.round()}';
    }
    final piece = pieceG;
    if (piece != null && (!piece.isFinite || piece <= 0)) {
      out[FoodField.piece] = 'Add how much one piece weighs';
    } else if (piece != null && piece > foodSizeMax) {
      out[FoodField.piece] = 'At most ${foodSizeMax.round()}';
    }
    // As they are kept, with a space after each comma, counted as the
    // database counts them.
    if ((commaText(commaList(aliases)) ?? '').length > foodAliasesMaxLength) {
      out[FoodField.aliases] = 'At most $foodAliasesMaxLength letters in all';
    }
    return out;
  }

  static String? _orNull(String s) => s.trim().isEmpty ? null : s.trim();

  /// The row's values. A built-in food keeps its own name.
  FoodItemsCompanion toCompanion({Food? builtin}) => FoodItemsCompanion(
        name: Value(builtin?.name ?? name.trim()),
        aliases: Value(commaText(commaList(aliases))),
        category: Value(category),
        liquid: Value(liquid),
        protein: Value(protein ?? 0),
        carbs: Value(carbs),
        fat: Value(fat),
        kcal: Value(kcal),
        servingG: Value(servingG ?? 100),
        servingLabel: Value(_orNull(servingWord)),
        pieceG: Value(pieceG),
        pieceWord: Value(pieceG == null ? null : _orNull(pieceWord)),
        picture: Value(picture),
        hidden: Value(hidden),
      );

  /// Nothing differs from the built-in food [b] as the app has it, and it
  /// isn't hidden. What a save would keep ([toCompanion]) is judged by
  /// sameAsBuiltIn, as the Foods list judges whether a food is changed.
  bool sameAs(Food b) {
    if (hidden) return false;
    final c = toCompanion(builtin: b);
    return sameAsBuiltIn(
      b,
      protein: c.protein.value,
      carbs: c.carbs.value,
      fat: c.fat.value,
      kcal: c.kcal.value,
      servingG: c.servingG.value,
      pieceG: c.pieceG.value,
      liquid: c.liquid.value,
      category: c.category.value,
      aliases: c.aliases.value,
      servingLabel: c.servingLabel.value,
      pieceWord: c.pieceWord.value,
      picture: c.picture.value,
    );
  }
}

/// One part of one of your meals as the editor holds it: an amount of a
/// food from Foods.
class MealPartDraft {
  MealPartDraft({this.id, required this.foodId, required this.foodName, required this.amount, required this.unit, this.was});

  /// The part as it was saved, to edit it.
  factory MealPartDraft.ofRow(SavedMealPartRow p) =>
      MealPartDraft(id: p.id, foodId: p.foodId, foodName: p.foodName, amount: p.amount, unit: p.unit, was: p);

  /// A new part: one usual amount of [e].
  factory MealPartDraft.of(FoodEntry e, {double amount = 1, String? unit}) =>
      MealPartDraft(foodId: e.id, foodName: e.name, amount: amount, unit: unit ?? e.usualUnit);

  /// The part's row, once saved.
  final String? id;

  /// The food's id in Foods: one of yours, or builtinId of a built-in one.
  final String? foodId;

  /// Its food's name when it was saved.
  final String foodName;

  /// How much, in [unit] (one of [PartUnit]).
  double amount;
  String unit;

  /// The part as it was saved: a part whose food is no longer in Foods
  /// keeps these values, in step with its amount.
  final SavedMealPartRow? was;

  /// Its food in [book]; null once the food is gone.
  FoodEntry? entryIn(FoodBook book) => book.byId(foodId);

  /// The grams (or ml) in it and what it gives, from its food in [book].
  (double grams, Nutrients n) worked(FoodBook book) {
    if (entryIn(book) case final e?) {
      final g = gramsIn(e.food, amount, unit);
      return (g, nutrientsIn(e.food, g));
    }
    final w = was;
    if (w == null || w.amount <= 0) return (0, const Nutrients(0));
    final f = amount / w.amount;
    return (w.grams * f, partNutrients(w) * f);
  }

  /// The part's row values, worked out from its food in [book].
  SavedMealPartsCompanion toCompanion(FoodBook book) {
    final (g, n) = worked(book);
    return SavedMealPartsCompanion(
      id: id == null ? const Value.absent() : Value(id!),
      foodId: Value(foodId),
      foodName: Value(partFoodName(entryIn(book)?.name ?? foodName)),
      amount: Value(amount),
      unit: Value(unit),
      grams: Value(g),
      protein: Value(n.protein),
      carbs: Value(n.carbs),
      fat: Value(n.fat),
      kcal: Value(n.kcal),
    );
  }
}

/// What [parts] give together, from their foods in [book].
Nutrients totalOf(Iterable<MealPartDraft> parts, FoodBook book) =>
    parts.fold(Nutrients.none, (sum, p) => sum + p.worked(book).$2);

/// Writes that change foods, each in one go with every one of your meals
/// made of the food, which is worked out again.
extension FoodWrites on MastersController {
  /// Saves [draft] as the food [entry], or as a new food of your own when
  /// [entry] is null. A built-in food saved just as the app has it goes
  /// back to the built-in one. Returns the food's id.
  Future<String> saveFood(FoodEntry? entry, FoodDraft draft) async {
    final b = entry?.builtin;
    if (b == null) return saveOwnFood(entry?.id, draft.toCompanion());
    if (draft.sameAs(b)) {
      if (entry!.row != null) await resetFood(b);
      return entry.id;
    }
    return changeBuiltinFood(b, draft.toCompanion(builtin: b));
  }

  /// Saves one of your own foods: a new one when [id] is null. Returns its id.
  Future<String> saveOwnFood(String? id, FoodItemsCompanion values) => repo.transaction(() async {
        if (id != null) await _foldSameName(id);
        final foodId = id ?? await repo.addFood(values);
        if (id != null) await repo.updateFood(id, values);
        await _reworkFrom(foodId);
        return foodId;
      });

  /// Deletes your food [id]; [MastersController.restoreFood] brings it
  /// back. Your other foods by its name go into it first, so none of them
  /// shows up in its place.
  Future<void> deleteOwnFood(String id) => repo.transaction(() async {
        // The meals made of them take its values before it goes.
        if (await _foldSameName(id)) await _reworkFrom(id);
        await repo.deleteFood(id);
      });

  /// Your other foods with the name of your food [id] (two phones can each
  /// add one) go into it: the parts of your meals made of them are made of
  /// it, and they are deleted. It is one food again, so renaming or deleting
  /// it leaves no older copy to come back. Returns whether there were any.
  Future<bool> _foldSameName(String id) async {
    final others = foodBook.sameNameIds(id);
    for (final other in others) {
      for (final MapEntry(key: mealId, value: parts) in (await repo.mealsWithFood(other)).entries) {
        await repo.rewriteMeal(mealId, const SavedMealsCompanion(), {
          for (final p in parts)
            if (p.foodId == other) p.id: SavedMealPartsCompanion(foodId: Value(id)),
        });
      }
      await repo.deleteFood(other);
    }
    return others.isNotEmpty;
  }

  /// Saves your change to the built-in food [builtin]: [values] are the
  /// whole food as it should be. Returns the row's id.
  Future<String> changeBuiltinFood(Food builtin, FoodItemsCompanion values) => repo.transaction(() async {
        final id = await repo.saveBuiltinFood(builtin.name, values);
        await _reworkFrom(id, builtin: builtin);
        return id;
      });

  /// Back to the built-in food as the app has it; [undoResetFood] brings
  /// your change back.
  Future<void> resetFood(Food builtin) => repo.transaction(() async {
        await repo.resetBuiltinFood(builtin.name);
        await _rework(builtinId(builtin.name), builtin, liquid: builtInLiquids.contains(builtin.name.toLowerCase()));
      });

  Future<void> undoResetFood(Food builtin) => repo.transaction(() async {
        await repo.restoreFood(builtinId(builtin.name));
        await _reworkFrom(builtinId(builtin.name), builtin: builtin);
      });

  /// Works out again the meals made of the food row [id], as it is now.
  Future<void> _reworkFrom(String id, {Food? builtin}) async {
    final row = await repo.foodRow(id);
    if (row != null && row.deletedAt == null) {
      await _rework(id, foodOfRow(row, builtin: builtin), liquid: row.liquid);
    } else if (builtin != null) {
      await _rework(id, builtin, liquid: builtInLiquids.contains(builtin.name.toLowerCase()));
    }
  }

  /// Every part made of the food [foodId] takes the values [food] gives its
  /// amount now, and each meal with such a part takes the new sum. A part
  /// counted in pieces of a food that no longer has them keeps its weight,
  /// as one serving or in grams (ml for a [liquid] food). A meal whose
  /// parts come out the same is left as it is.
  Future<void> _rework(String foodId, Food food, {required bool liquid}) async {
    bool near(double? a, double? b) => a == null || b == null ? a == b : (a - b).abs() < 1e-9;
    final meals = await repo.mealsWithFood(foodId);
    for (final MapEntry(key: mealId, value: parts) in meals.entries) {
      var total = Nutrients.none;
      final changed = <String, SavedMealPartsCompanion>{};
      for (final p in parts) {
        if (p.foodId != foodId) {
          total += partNutrients(p);
          continue;
        }
        final (amount, unit) = p.unit == PartUnit.piece && food.pieceG == null
            ? partAmountOf(food, p.grams, liquid: liquid)
            : (p.amount, p.unit);
        final grams = gramsIn(food, amount, unit);
        final n = nutrientsIn(food, grams);
        total += n;
        final name = partFoodName(food.name);
        if (name == p.foodName &&
            amount == p.amount &&
            unit == p.unit &&
            near(grams, p.grams) &&
            near(n.protein, p.protein) &&
            near(n.carbs, p.carbs) &&
            near(n.fat, p.fat) &&
            near(n.kcal, p.kcal)) {
          continue;
        }
        changed[p.id] = SavedMealPartsCompanion(
          foodName: Value(name),
          amount: Value(amount),
          unit: Value(unit),
          grams: Value(grams),
          protein: Value(n.protein),
          carbs: Value(n.carbs),
          fat: Value(n.fat),
          kcal: Value(n.kcal),
        );
      }
      if (changed.isNotEmpty) await repo.rewriteMeal(mealId, mealTotals(total), changed);
    }
  }
}
