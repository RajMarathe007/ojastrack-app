import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/core/art/pictures.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/food_book.dart';
import 'package:ojastrack/domain/food_estimate.dart';
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/domain/voice_intents.dart';
import 'package:ojastrack/features/masters/food_writes.dart';

final _t0 = DateTime(2026, 12, 1, 9);

/// A row of the foods table: one of your foods, or with [builtin] your
/// change to that built-in food.
FoodItemRow food(
  String name, {
  String? id,
  String? builtin,
  String? aliases,
  double protein = 10,
  double? carbs = 10,
  double? fat = 5,
  double? kcal = 120,
  double servingG = 100,
  String? servingLabel,
  double? pieceG,
  String? pieceWord,
  bool liquid = false,
  bool hidden = false,
  String? picture,
  String? category,
  DateTime? updatedAt,
  DateTime? deletedAt,
}) =>
    FoodItemRow(
      id: builtin != null ? builtinId(builtin) : id ?? 'own-${normalizeName(name)}',
      createdAt: _t0,
      updatedAt: updatedAt ?? _t0,
      deletedAt: deletedAt,
      name: builtin ?? name,
      aliases: aliases,
      category: category,
      liquid: liquid,
      protein: protein,
      carbs: carbs,
      fat: fat,
      kcal: kcal,
      servingG: servingG,
      servingLabel: servingLabel,
      pieceG: pieceG,
      pieceWord: pieceWord,
      picture: picture,
      hidden: hidden,
    );

Food builtIn(String name) => foods.firstWhere((f) => f.name == name);

void main() {
  group('the merged foods', () {
    test('your foods come first, then the built-in list in its own order', () {
      final book = FoodBook.of([food('Protein oats', protein: 25), food('Kimchi', protein: 1.1)]);
      expect(book.entries.take(2).map((e) => e.name), ['Kimchi', 'Protein oats']);
      expect(book.entries.skip(2).map((e) => e.name), [for (final f in foods) f.name]);
      expect(book.builtInCount, foods.length);
      expect(book.yoursCount, 2);
      expect(book.changedCount, 0);
    });

    test('your food claims its words before a built-in food does', () {
      final book = FoodBook.of([food('Protein oats', protein: 25, carbs: 50, fat: 8, kcal: 380, servingG: 60)]);
      final e = estimateMeal('protein oats and 2 eggs', matchers: book.typed)!;
      expect(e.complete, isTrue);
      expect(e.parts.map((p) => p.food.name), ['Protein oats', 'egg']);
      expect(e.parts.first.grams, 60); // its own serving
      expect(e.proteinG, (25 * 0.6 + 12.6).round());
      // Without Masters, the built-in list alone reads oats.
      expect(estimateMeal('protein oats')!.parts.single.food.name, 'oats');
    });

    test('your longest names claim first', () {
      final book = FoodBook.of([
        food('Chicken tikka', protein: 25),
        food('Chicken tikka masala', protein: 14),
      ]);
      final e = estimateMeal('chicken tikka masala', matchers: book.typed)!;
      expect(e.parts.single.food.name, 'Chicken tikka masala');
    });

    test('other names are plain words, escaped', () {
      final book = FoodBook.of([food('Kimchi', aliases: 'kimchee, kimchi (spicy)', protein: 1.1, servingG: 50)]);
      final two = estimateMeal('2 bowls of kimchee', matchers: book.typed)!;
      expect(two.parts.single.food.name, 'Kimchi');
      expect(two.parts.single.grams, 100);
      expect(estimateMeal('kimchi (spicy)', matchers: book.typed)!.parts.single.food.name, 'Kimchi');
      // A "." in a name is only a dot.
      final dots = FoodBook.of([food('a.b', protein: 5)]);
      expect(estimateMeal('axb', matchers: dots.typed), isNull);
    });

    test('a built-in food you changed keeps its place with your values', () {
      final book = FoodBook.of([food('', builtin: 'paneer', protein: 20, aliases: 'chhena')]);
      final paneer = book.byId(builtinId('paneer'))!;
      expect(paneer.isBuiltin, isTrue);
      expect(paneer.isChanged, isTrue);
      expect(paneer.isEdited, isTrue);
      expect(book.changedCount, 1);
      expect(book.entries.where((e) => e.isBuiltin).map((e) => e.name), [for (final f in foods) f.name]);
      final e = estimateMeal('200 g paneer', matchers: book.typed)!;
      expect(e.proteinG, 40);
      expect(estimateMeal('chhena', matchers: book.typed)!.parts.single.food.name, 'paneer');
      // "egg white" still comes before "egg".
      expect(estimateMeal('3 egg whites', matchers: book.typed)!.parts.single.food.name, 'egg white');
    });

    test('a hidden food is left out of the list to pick from but still found', () {
      final book = FoodBook.of([
        food('', builtin: 'paneer', protein: 18, carbs: 3.6, fat: 20, kcal: 265, category: FoodCategory.dairy, hidden: true),
      ]);
      final paneer = book.byId(builtinId('paneer'))!;
      expect(paneer.hidden, isTrue);
      expect(paneer.isEdited, isFalse); // hiding is not a change to its values
      expect(book.changedCount, 0);
      expect(book.hiddenCount, 1);
      expect(book.visible.any((e) => e.id == paneer.id), isFalse);
      expect(estimateMeal('paneer', matchers: book.typed)!.parts.single.food.name, 'paneer');
    });

    test('a reset change (a deleted row) leaves the built-in food as the app has it', () {
      final book = FoodBook.of([food('', builtin: 'paneer', protein: 20, deletedAt: _t0)]);
      final paneer = book.byId(builtinId('paneer'))!;
      expect(paneer.isChanged, isFalse);
      expect(paneer.food, same(builtIn('paneer')));
      expect(estimateMeal('100 g paneer', matchers: book.typed)!.proteinG, 18);
    });

    test('of two of your foods with the same name, the newest is kept', () {
      final book = FoodBook.of([
        food('Kimchi', id: 'a', protein: 1, updatedAt: _t0),
        food('kimchi ', id: 'b', protein: 2, updatedAt: _t0.add(const Duration(minutes: 1))),
      ]);
      expect(book.yoursCount, 1);
      expect(book.named('KIMCHI')!.id, 'b');
    });

    test('a value your food leaves unknown makes that total unknown', () {
      final book = FoodBook.of([food('Kimchi', protein: 1, carbs: null, fat: 0.5, kcal: null, servingG: 50)]);
      final e = estimateMeal('kimchi and 2 eggs', matchers: book.typed)!;
      expect(e.carbsG, isNull);
      expect(e.kcal, isNull);
      expect(e.fatG, isNotNull);
      expect(e.proteinG, (0.5 + 12.6).round());
    });

    test('words no food knows are given back without their amounts', () {
      expect(unknownFoods('paneer and 2 bowls of gimbap'), ['gimbap']);
      expect(unknownFoods('3 eggs'), isEmpty);
      final book = FoodBook.of([food('Gimbap', protein: 6)]);
      expect(unknownFoods('paneer and 2 bowls of gimbap', matchers: book.typed), isEmpty);
    });
  });

  group('amounts and words', () {
    test('a food row as the list shows it', () {
      final roti = FoodBook.builtIn.byId(builtinId('roti'))!;
      expect(roti.summary, '1 roti (40 g) · 3.2 g protein · 106 kcal');
      final whey = FoodBook.builtIn.byId(builtinId('whey'))!;
      expect(whey.pieceWord, 'scoop');
      expect(whey.amountLabel(2, PartUnit.piece), '2 scoops');
      final dal = FoodBook.builtIn.byId(builtinId('dal'))!;
      expect(dal.units, [PartUnit.serving, PartUnit.g]);
      final shake = FoodBook.of([food('Shake', protein: 8, kcal: null, liquid: true, servingG: 250, servingLabel: 'glass')])
          .named('shake')!;
      expect(shake.summary, '1 glass (250 ml) · 20 g protein');
      expect(shake.units, [PartUnit.serving, PartUnit.ml]);
    });

    test('parts of a meal in words', () {
      final book = FoodBook.builtIn;
      expect(partLabel(book.byId(builtinId('roti')), 'roti', 2, PartUnit.piece), '2 rotis');
      expect(partLabel(book.byId(builtinId('whey')), 'whey', 1, PartUnit.piece), '1 scoop of whey');
      expect(partLabel(book.byId(builtinId('dal')), 'dal', 1, PartUnit.serving), '1 serving of dal');
      expect(partLabel(book.byId(builtinId('paneer')), 'paneer', 150, PartUnit.g), '150 g paneer');
      expect(partLabel(null, 'kimchi', 2, PartUnit.piece), '2 pieces of kimchi');
      expect(countOf('strawberry', 2), 'strawberries');
      expect(countOf('tbsp', 2), 'tbsp');
    });

    test('an estimated amount reads in the food\'s own unit', () {
      expect(partAmountOf(builtIn('egg'), 100), (2.0, PartUnit.piece));
      expect(partAmountOf(builtIn('dal'), 150), (1.0, PartUnit.serving));
      expect(partAmountOf(builtIn('paneer'), 200), (200.0, PartUnit.g));
      expect(partAmountOf(builtIn('milk'), 300, liquid: true), (300.0, PartUnit.ml));
      expect(gramsIn(builtIn('egg'), 3, PartUnit.piece), 150);
      expect(gramsIn(builtIn('dal'), 2, PartUnit.serving), 300);
      expect(gramsIn(builtIn('dal'), 2, PartUnit.piece), 300); // no pieces: a serving
    });
  });

  group('the food editor\'s rules', () {
    test('a name is needed, and one no other food has', () {
      final book = FoodBook.of([food('Kimchi', protein: 1)]);
      expect(FoodDraft(protein: 5).problems(book)[FoodField.name], 'Give it a name');
      expect(FoodDraft(name: ' PANEER ', protein: 5).problems(book)[FoodField.name], 'There is already a food called paneer');
      expect(FoodDraft(name: 'kimchi', protein: 5).problems(book)[FoodField.name], 'There is already a food called Kimchi');
      // The food itself may keep its name.
      expect(FoodDraft(name: 'kimchi', protein: 5).problems(book, id: 'own-kimchi'), isEmpty);
      expect(FoodDraft(name: 'Gimbap', protein: 5).problems(book), isEmpty);
    });

    test('protein is needed; values must fit what the food weighs', () {
      final book = FoodBook.builtIn;
      expect(FoodDraft(name: 'X').problems(book)[FoodField.protein], 'Add the protein');
      expect(FoodDraft(name: 'X', protein: 101).problems(book)[FoodField.protein], isNotNull);
      expect(FoodDraft(name: 'X', protein: 5, carbs: 120).problems(book)[FoodField.carbs], isNotNull);
      expect(FoodDraft(name: 'X', protein: 5, fat: -1).problems(book)[FoodField.fat], isNotNull);
      expect(FoodDraft(name: 'X', protein: 5, kcal: 950).problems(book)[FoodField.kcal], isNotNull);
      expect(FoodDraft(name: 'X', protein: 5, servingG: 0).problems(book)[FoodField.serving], isNotNull);
      expect(FoodDraft(name: 'X', protein: 5, pieceG: 0).problems(book)[FoodField.piece], isNotNull);
      expect(FoodDraft(name: 'X', protein: 5, pieceG: 6000).problems(book)[FoodField.piece], isNotNull);
      expect(FoodDraft(name: 'X' * 61, protein: 5).problems(book)[FoodField.name], isNotNull);
      expect(FoodDraft(name: 'X', protein: 5).problems(book), isEmpty);
    });

    test('a built-in food opened and saved unchanged is still the built-in one', () {
      for (final name in ['egg', 'whey', 'milk', 'dal']) {
        final e = FoodBook.builtIn.byId(builtinId(name))!;
        expect(FoodDraft.of(e).sameAs(e.builtin!), isTrue, reason: name);
        expect((FoodDraft.of(e)..hidden = true).sameAs(e.builtin!), isFalse, reason: name);
        expect((FoodDraft.of(e)..protein = 1).sameAs(e.builtin!), isFalse, reason: name);
        expect((FoodDraft.of(e)..aliases = 'x').sameAs(e.builtin!), isFalse, reason: name);
      }
    });

    test('a draft keeps unknown values unknown', () {
      final c = FoodDraft(name: ' Kimchi ', aliases: ' kimchee ,, ', protein: 1, servingWord: ' bowl ').toCompanion();
      expect(c.name.value, 'Kimchi');
      expect(c.aliases.value, 'kimchee');
      expect(c.carbs.value, isNull);
      expect(c.kcal.value, isNull);
      expect(c.servingLabel.value, 'bowl');
      expect(c.pieceWord.value, isNull); // no piece size, no piece word
    });
  });

  test('spoken meals know your foods, their other names and your changes', () {
    final book = FoodBook.of([
      food('Kimchi', aliases: 'kimchee', protein: 1.1, carbs: 2.4, fat: 0.5, kcal: null, servingG: 50),
      food('', builtin: 'paneer', protein: 20, carbs: 3.6, fat: 20, kcal: 265),
    ]);
    final ctx = VoiceContext(foods: book);
    final m = parseUtterance('had kimchee and 100 grams paneer', context: ctx).single as MealIntent;
    expect(m.items.map((i) => i.food!.name), ['Kimchi', 'paneer']);
    expect(m.proteinG, (1.1 * 0.5 + 20).round());
    expect(m.kcal, isNull); // the kimchi's calories are unknown
    expect(m.carbsG, isNotNull);
    // Without your foods, kimchi is unknown and paneer is the app's.
    final plain = parseUtterance('had 100 grams paneer').single as MealIntent;
    expect(plain.proteinG, 18);
  });

  test('a picture you chose for a food comes first', () {
    final book = FoodBook.of([
      food('Kimchi', protein: 1, picture: 'leafy_greens'),
      food('', builtin: 'paneer', protein: 18, carbs: 3.6, fat: 20, kcal: 265, picture: 'butter'),
    ]);
    expect(foodPicture('kimchi', foods: book), 'leafy_greens');
    expect(foodPicture('2 bowls of kimchi with rice', foods: book), 'leafy_greens');
    expect(foodPicture('paneer', foods: book), 'butter');
    expect(foodPicture('paneer'), isNot('butter'));
    // A newer book of foods replaces what was worked out with the older one.
    final newer = FoodBook.of([food('Kimchi', protein: 1, picture: 'salad')]);
    expect(foodPicture('kimchi', foods: newer), 'salad');
  });
}
