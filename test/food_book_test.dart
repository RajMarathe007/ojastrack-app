import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/core/art/pictures.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/food_book.dart';
import 'package:ojastrack/domain/food_estimate.dart';
import 'package:ojastrack/domain/masters.dart';
import 'package:ojastrack/domain/voice_intents.dart';
import 'package:ojastrack/features/masters/food_writes.dart';

import 'support/masters_rig.dart' show builtInFoodChanges;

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

/// The built-in food [b] as Foods shows it once [d] is saved as your change
/// to it: from the row the repository keeps for it.
FoodEntry saved(Food b, FoodDraft d) {
  final c = d.toCompanion(builtin: b);
  final row = FoodItemRow(
    id: builtinId(b.name),
    createdAt: _t0,
    updatedAt: _t0,
    name: c.name.value,
    aliases: c.aliases.value,
    category: c.category.value,
    liquid: c.liquid.value,
    protein: c.protein.value,
    carbs: c.carbs.value,
    fat: c.fat.value,
    kcal: c.kcal.value,
    servingG: c.servingG.value,
    servingLabel: c.servingLabel.value,
    pieceG: c.pieceG.value,
    pieceWord: c.pieceWord.value,
    picture: c.picture.value,
    hidden: c.hidden.value,
  );
  return FoodBook.of([row]).byId(builtinId(b.name))!;
}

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
        food('KIMCHI', id: 'c', protein: 3, updatedAt: _t0.subtract(const Duration(minutes: 1))),
      ]);
      expect(book.yoursCount, 1);
      expect(book.named('KIMCHI')!.id, 'b');
      // A meal made on the other phone, of the older one, finds the one kept.
      expect(book.byId('a'), same(book.named('kimchi')));
      expect(book.byId('c'), same(book.named('kimchi')));
      expect(book.sameNameIds('b'), unorderedEquals(['a', 'c']));
      expect(book.sameNameIds('a'), isEmpty);
      final part = MealPartDraft(foodId: 'a', foodName: 'Kimchi', amount: 100, unit: PartUnit.g);
      expect(part.worked(book).$2.protein, closeTo(2, 1e-9));
    });

    test('a value your food leaves unknown makes that total unknown', () {
      final book = FoodBook.of([food('Kimchi', protein: 1, carbs: null, fat: 0.5, kcal: null, servingG: 50)]);
      final e = estimateMeal('kimchi and 2 eggs', matchers: book.typed)!;
      expect(e.carbsG, isNull);
      expect(e.kcal, isNull);
      expect(e.fatG, isNotNull);
      expect(e.proteinG, (0.5 + 12.6).round());
    });

    test('a search finds a built-in food by the words the app knows it by', () {
      final book = FoodBook.of([food('Kimchi', aliases: 'kimchee', protein: 1)]);
      List<String> found(String query) => [
            for (final e in book.entries)
              if (e.foundBy(normalizeName(query))) e.name,
          ];
      expect(found('dahi'), contains('curd'));
      expect(found('Chapati'), contains('roti'));
      expect(found('phulka'), contains('roti'));
      expect(found('anda'), contains('egg'));
      expect(found('chaas'), contains('buttermilk'));
      expect(found('doodh'), contains('milk'));
      expect(found('kela'), contains('banana'));
      expect(found('badam'), contains('almonds'));
      expect(found('chawal'), contains('rice'));
      expect(found('chole'), contains('chana'));
      // A changed built-in food is still found by them.
      final changed = FoodBook.of([food('', builtin: 'curd', protein: 4)]);
      expect(changed.byId(builtinId('curd'))!.foundBy('dahi'), isTrue);
      // Part of a name, or of another name you gave, as before.
      expect(found('kimch'), ['Kimchi']);
      expect(found('kimche'), ['Kimchi']);
      expect(found(''), hasLength(book.entries.length));
      // The app's own words are whole words, and a letter alone is none.
      expect(found('dah'), isNot(contains('curd')));
      bool inNames(FoodEntry e, String q) =>
          normalizeName(e.name).contains(q) || e.aliases.any((a) => normalizeName(a).contains(q));
      for (final letter in ['a', 'e', 'i', 'o', 's', 'x', '1']) {
        expect(found(letter), [for (final e in book.entries) if (inNames(e, letter)) e.name], reason: letter);
      }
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

    test('a food of small pieces starts at a serving; bigger pieces start at one', () {
      FoodEntry builtInEntry(String name) => FoodBook.builtIn.byId(builtinId(name))!;
      final raisins = builtInEntry('raisins');
      expect(raisins.smallPieces, isTrue);
      expect(raisins.usualUnit, PartUnit.serving);
      expect(raisins.summary, '1 serving (15 g) · 0.42 g protein · 45 kcal');
      expect(raisins.units, [PartUnit.piece, PartUnit.serving, PartUnit.g]); // pieces can still be chosen
      final almonds = builtInEntry('almonds');
      expect(almonds.usualUnit, PartUnit.serving);
      expect(almonds.summary, '1 serving (25 g) · ${fmtNumber(5.25)} g protein · 145 kcal');
      expect(builtInEntry('nuts').usualUnit, PartUnit.serving);
      expect(MealPartDraft.of(raisins).unit, PartUnit.serving);
      for (final name in ['dates', 'strawberries', 'biscuits', 'ghee or oil', 'egg', 'roti']) {
        final e = builtInEntry(name);
        expect(e.smallPieces, isFalse, reason: name);
        expect(e.usualUnit, PartUnit.piece, reason: name);
      }
      expect(builtInEntry('dates').summary, startsWith('1 date (10 g) · '));
      // One of yours with tiny pieces too.
      final seeds = FoodBook.of([food('Roasted chana', protein: 20, servingG: 30, pieceG: 0.8)]).named('roasted chana')!;
      expect(seeds.usualUnit, PartUnit.serving);
      expect(builtInEntry('dal').smallPieces, isFalse); // no pieces at all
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

    test('more than one glass is glasses, and more than one potato is potatoes', () {
      expect(countOf('glass', 2), 'glasses');
      expect(countOf('glass', 1.5), 'glasses');
      expect(countOf('Glass', 2), 'Glasses');
      expect(countOf('glass', 1), 'glass');
      for (final (word, words) in [
        ('potato', 'potatoes'),
        ('sweet potato', 'sweet potatoes'),
        ('tomato', 'tomatoes'),
        ('mango', 'mangoes'),
        ('momo', 'momos'),
        ('sandwich', 'sandwiches'),
      ]) {
        expect(countOf(word, 2), words, reason: word);
      }
      // A word already ending in "s" stays as it is.
      expect(countOf('biscuits', 2), 'biscuits');
      expect(countOf('oats', 3), 'oats');
      final book = FoodBook.builtIn;
      expect(partLabel(book.byId(builtinId('potato')), 'potato', 2, PartUnit.piece), '2 potatoes');
      expect(partLabel(book.byId(builtinId('sweet potato')), 'sweet potato', 2, PartUnit.piece), '2 sweet potatoes');
      final lassi = FoodBook.of([food('Sweet lassi', protein: 3, liquid: true, servingG: 250, servingLabel: 'glass')])
          .named('sweet lassi')!;
      expect(lassi.amountLabel(2, PartUnit.serving), '2 glasses');
      expect(partLabel(lassi, lassi.name, 1.5, PartUnit.serving), '1.5 glasses of Sweet lassi');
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

    test('protein, carbs and fat together must fit what the food weighs too', () {
      final book = FoodBook.builtIn;
      const tooMuch = {FoodField.protein: 'Protein, carbs and fat weigh more than the food'};
      // A bar's label, per 100 g, typed for its 60 g serving.
      expect(
        FoodDraft(name: 'Oat bar', protein: 55, carbs: 61.7, fat: 20, kcal: 633, servingG: 60).problems(book),
        tooMuch,
      );
      expect(
        FoodDraft(name: 'Oat bar', protein: 33, carbs: 37, fat: 12, kcal: 380, servingG: 60).problems(book),
        isEmpty,
      );
      // An unknown value counts for nothing.
      expect(FoodDraft(name: 'X', protein: 60, carbs: 50).problems(book), tooMuch);
      expect(FoodDraft(name: 'X', protein: 60, fat: 50).problems(book), tooMuch);
      expect(FoodDraft(name: 'X', protein: 60, carbs: 40).problems(book), isEmpty);
      // A label's rounding is let through.
      expect(FoodDraft(name: 'Ghee', protein: 0.3, carbs: 0.6, fat: 100, kcal: 900).problems(book), isEmpty);
      expect(FoodDraft(name: 'X', protein: 30, carbs: 50, fat: 22).problems(book), isEmpty);
      expect(FoodDraft(name: 'X', protein: 30, carbs: 50, fat: 22.5).problems(book), tooMuch);
      // A value too much on its own is said once, under it.
      expect(FoodDraft(name: 'X', protein: 50, carbs: 120).problems(book).keys, [FoodField.carbs]);
      // Every built-in food, as the app has it, can be saved.
      for (final e in book.entries) {
        expect(FoodDraft.of(e).problems(book, id: e.id), isEmpty, reason: e.name);
      }
    });

    test('a built-in food opened and saved unchanged is still the built-in one', () {
      for (final e in FoodBook.builtIn.entries) {
        final b = e.builtin!;
        expect(FoodDraft.of(e).sameAs(b), isTrue, reason: b.name);
        expect(e.isEdited, isFalse, reason: b.name);
        // Hidden only: a row is kept, but the food isn't changed.
        final hidden = FoodDraft.of(e)..hidden = true;
        expect(hidden.sameAs(b), isFalse, reason: b.name);
        expect(saved(b, hidden).isEdited, isFalse, reason: b.name);
        expect(saved(b, hidden).hidden, isTrue, reason: b.name);
        // Any one value changed is a change, both before a save and after it.
        for (final (field, change) in builtInFoodChanges(b)) {
          final d = change(FoodDraft.of(e));
          expect(d.sameAs(b), isFalse, reason: '${b.name}: $field');
          expect(saved(b, d).isEdited, isTrue, reason: '${b.name}: $field');
        }
        // A word for a piece of a food that has no pieces is no change.
        if (b.pieceG == null) {
          final word = FoodDraft.of(e)..pieceWord = 'bite';
          expect(word.sameAs(b), isTrue, reason: b.name);
          expect(saved(b, word..hidden = true).isEdited, isFalse, reason: b.name);
        }
      }
    });

    test('a food shows as changed only when a save would keep the change', () {
      final dal = builtIn('dal'), roti = builtIn('roti');
      // A word for a piece, kept without a piece size, counts for nothing.
      final word = FoodBook.of([
        food('', builtin: 'dal', protein: 6, carbs: 15, fat: 2.5, kcal: 105, servingG: 150, pieceWord: 'bowl',
            category: FoodCategory.legumes),
      ]).byId(builtinId('dal'))!;
      expect(word.isEdited, isFalse);
      expect(FoodDraft.of(word).sameAs(dal), isTrue);
      // A size that makes no sense is read as the app's own.
      final odd = FoodBook.of([
        food('', builtin: 'roti', protein: 8, carbs: 43, fat: 7, kcal: 265, servingG: -1, pieceG: 40,
            category: FoodCategory.grains),
      ]).byId(builtinId('roti'))!;
      expect(odd.food.servingG, roti.servingG);
      expect(odd.isEdited, isFalse);
      expect(FoodDraft.of(odd).sameAs(roti), isTrue);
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
