import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/food_book.dart';
import 'package:ojastrack/domain/food_estimate.dart';
import 'package:ojastrack/domain/nutrition.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/targets.dart';

var _n = 0;

MealLogRow log(String text, int protein, DateTime at, {String slot = 'Lunch', int? kcal}) => MealLogRow(
      id: 'm${_n++}',
      createdAt: at,
      updatedAt: at,
      day: dateKey(at),
      loggedAt: at,
      slot: slot,
      description: text,
      proteinG: protein,
      kcal: kcal,
    );

SavedMealRow saved(String text, int protein, {String? slot}) => SavedMealRow(
      id: 's${_n++}',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      description: text,
      slot: slot,
      proteinG: protein,
    );

/// One of your foods, as the foods table keeps it: 100 g a serving.
FoodItemRow yourFood(String name, {String? aliases}) => FoodItemRow(
      id: 'f${_n++}',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      name: name,
      aliases: aliases,
      liquid: false,
      protein: 10,
      carbs: 10,
      fat: 5,
      kcal: 120,
      servingG: 100,
      hidden: false,
    );

void main() {
  group('estimateMeal', () {
    String parts(String text) => estimateMeal(text)!.parts.map((p) => p.label).join(' + ');

    test('counts pieces, slices and scoops', () {
      final e = estimateMeal('3 eggs and 2 slices whole wheat toast')!;
      expect(parts('3 eggs and 2 slices whole wheat toast'), '3× egg + 2× toast');
      expect(e.proteinG, 26); // 3 × 6.3 + 2 × 3.3
      expect(e.complete, isTrue);
      expect(estimateMeal('2 scoops whey')!.proteinG, 47);
    });

    test('reads grams before or after the food, and serving words', () {
      expect(parts('150g grilled chicken and rice'), '150 g chicken breast + 150 g rice');
      expect(estimateMeal('150g grilled chicken')!.proteinG, 47); // 31 g per 100 g
      expect(parts('rice 200g dal'), '200 g rice + 150 g dal');
      expect(parts('fish curry 200 g with 2 rotis'), '200 g fish + 2× roti');
      expect(parts('a bowl of curd'), '150 g curd');
      expect(parts('half cup soya chunks'), '25 g soya chunks');
    });

    test('dishes are counted once, not as their parts', () {
      expect(parts('chicken biryani'), '300 g biryani');
      expect(parts('3 egg omelette'), '3× egg');
      expect(parts('aloo paratha with curd'), '1× paratha + 150 g curd');
      expect(parts('2 scoops whey in almond milk'), '2× whey + 250 g plant milk');
    });

    test('unknown text gives no estimate, or marks it incomplete', () {
      expect(estimateMeal('kimchi'), isNull);
      expect(estimateMeal(''), isNull);
      final partial = estimateMeal('paneer and kimchi')!;
      expect(partial.complete, isFalse);
      expect(partial.proteinG, 18);
      expect(estimateMeal('black coffee')!.proteinG, 0);
    });

    test('knows the newer foods by their usual names', () {
      expect(parts('2 eggs omelette'), '2× egg');
      expect(parts('1 scoop casein'), '1× casein');
      expect(estimateMeal('1 scoop casein')!.proteinG, 26); // a 33 g scoop, 78 g per 100 g
      expect(parts('100 g soya chunks'), '100 g soya chunks');
      expect(estimateMeal('100 g soya chunks')!.proteinG, 52);
      expect(parts('1 bowl chole'), '150 g chana');
      expect(estimateMeal('1 bowl chole')!.proteinG, 13);
      expect(parts('cottage cheese'), '100 g cottage cheese');
      expect(estimateMeal('cottage cheese')!.proteinG, 11);
      expect(parts('2 samosas'), '2× samosa');
      expect(parts('3 methi theplas with curd'), '3× thepla + 150 g curd');
      expect(parts('a bowl of daliya'), '200 g dalia');
      expect(parts('2 tbsp besan'), '30 g besan');
      expect(parts('1 tbsp chia seeds'), '15 g chia seeds');
      expect(parts('a handful of pumpkin seeds'), '30 g pumpkin seeds');
      expect(parts('3 dates and 10 almonds'), '3× dates + 10× almonds');
      expect(parts('a glass of mosambi juice'), '250 g juice');
      expect(parts('2 cold drinks'), '500 g soft drink');
      expect(parts('sweet corn'), '1× sweet corn');
      expect(parts('green peas, spinach and mushrooms'), '100 g green peas + 100 g spinach + 100 g mushrooms');
    });

    test('two foods eaten together are both counted', () {
      expect(parts('vada pav'), '1× potato vada + 1× pav');
      expect(parts('dahi vada'), '150 g curd + 1× vada');
      expect(parts('aloo puri'), '1× potato + 3× puri');
      expect(parts('cornflakes with milk'), '30 g cornflakes + 250 g milk');
    });

    test('newer foods leave the words of older ones alone', () {
      expect(parts('peanut butter toast'), '2× peanut butter + 2× toast');
      expect(parts('palak paneer'), '100 g paneer');
      expect(parts('matar paneer'), '100 g paneer');
      expect(parts('besan chilla'), '1× chilla');
      expect(parts('mushroom pizza'), '2× pizza');
      // Drinks named after a food are still water, and these are dishes of their own.
      for (final text in ['coconut water', 'chia seed water', 'pani puri', 'sev puri', 'gajar halwa', 'baby corn']) {
        expect(estimateMeal(text), isNull, reason: text);
      }
    });

    test('a dish named after a food is the dish, not the food', () {
      expect(parts('aloo samosa'), '1× samosa');
      expect(parts('2 chicken samosas'), '2× samosa');
      expect(parts('orange juice'), '250 g juice');
      expect(parts('pav bhaji'), '1× pav + 150 g vegetables');
      expect(parts('egg biryani'), '300 g biryani');
      expect(parts('dal vada'), '1× vada');
      expect(parts('casein protein shake'), '1× casein');
      // The vegetables take any word before "sabzi", but not a food's.
      expect(parts('aloo sabzi'), '1× potato');
      expect(parts('paneer sabzi'), '100 g paneer');
      expect(parts('bhindi sabzi'), '150 g vegetables');
    });

    test('knows the potato vada and the vegetable juices', () {
      expect(parts('2 batata vadas'), '2× potato vada');
      expect(estimateMeal('1 batata vada')!.kcal, 123); // a 60 g vada, 205 kcal per 100 g
      expect(parts('medu vada'), '1× vada');
      expect(parts('a glass of lauki juice'), '250 g vegetable juice');
      expect(estimateMeal('a glass of lauki juice')!.kcal, 50);
      expect(parts('tomato juice and amla juice'), '250 g vegetable juice + 250 g vegetable juice');
      // The vegetable in it, by its English or Hindi name, is part of the juice.
      for (final text in [
        'cucumber juice', 'kakdi juice', 'kheere ka juice', 'palak ka juice', 'karele ka juice', 'tamatar juice',
        'mixed veg juice',
      ]) {
        expect(parts(text), '250 g vegetable juice', reason: text);
      }
      expect(parts('mosambi juice'), '250 g juice');
      // Carrot, beet and sugarcane juice are close to fruit juice.
      expect(parts('carrot juice'), '250 g juice');
    });

    test('your foods: the longer name wins, and yours where they are the same', () {
      String yours(List<FoodItemRow> rows, String text) =>
          estimateMeal(text, matchers: FoodBook.of(rows).typed)!.parts.map((p) => p.label).join(' + ');
      final gobi = [yourFood('Gobi')];
      expect(yours(gobi, '2 gobi parathas'), '2× paratha');
      expect(yours(gobi, 'gobi'), '100 g Gobi');
      expect(yours([yourFood('Gobi paratha')], 'gobi paratha'), '100 g Gobi paratha');
      final whey = [
        yourFood('Whey', aliases: 'muscleblaze biozyme whey protein'),
        yourFood('Whey isolate'),
      ];
      expect(yours(whey, 'whey isolate'), '100 g Whey isolate');
      expect(yours(whey, 'muscleblaze biozyme whey protein'), '100 g Whey');
    });

    test('your foods with "and", "with" or "&" in their names stay whole', () {
      final book = FoodBook.of([yourFood('Mac n cheese'), yourFood('Bread & butter'), yourFood('Curd with sugar')]);
      MealEstimate read(String text) => estimateMeal(text, matchers: book.typed)!;
      expect(read('mac n cheese').parts.map((p) => p.label), ['100 g Mac n cheese']);
      expect(read('Bread & butter').parts.map((p) => p.label), ['100 g Bread & butter']);
      final two = read('curd with sugar and 2 rotis');
      expect(two.parts.map((p) => p.label), ['100 g Curd with sugar', '2× roti']);
      expect(two.complete, isTrue);
    });
  });

  group('the food list', () {
    test('every food has a category and values that add up', () {
      final names = <String>{};
      for (final f in foods) {
        final m = f.per100;
        expect(FoodCategory.all, contains(f.category), reason: f.name);
        expect(f.category, isNot(FoodCategory.other), reason: f.name);
        for (final grams in [m.protein, m.carbs, m.fat]) {
          expect(grams, inInclusiveRange(0, 100), reason: f.name);
        }
        // About 4 kcal for each gram of protein or carbs and 9 for each gram of fat.
        final fromMacros = 4 * m.protein + 4 * m.carbs + 9 * m.fat;
        final allowed = m.kcal * 0.15 < 20 ? 20 : m.kcal * 0.15;
        expect((m.kcal - fromMacros).abs(), lessThanOrEqualTo(allowed), reason: f.name);
        expect(f.servingG, greaterThan(0), reason: f.name);
        if (f.pieceG != null) expect(f.pieceG, greaterThan(0), reason: f.name);
        expect(names.add(f.name.toLowerCase()), isTrue, reason: 'two foods called ${f.name}');
      }
    });

    test('each category has its own label, and an unknown key is Other', () {
      expect(FoodCategory.label(FoodCategory.legumes), 'Dals & legumes');
      expect({for (final k in FoodCategory.all) FoodCategory.label(k)}, hasLength(FoodCategory.all.length));
      expect(FoodCategory.of(' Dairy '), FoodCategory.dairy);
      expect(FoodCategory.of('sweets'), FoodCategory.other);
      expect(FoodCategory.of(null), FoodCategory.other);
      expect(FoodCategory.label('sweets'), 'Other');
    });
  });

  group('guessSlot', () {
    test('follows the time of day', () {
      expect(guessSlot(7 * 60 + 30), 'Breakfast');
      expect(guessSlot(11 * 60 + 15), 'Snack');
      expect(guessSlot(13 * 60), 'Lunch');
      expect(guessSlot(17 * 60), 'Snack');
      expect(guessSlot(20 * 60), 'Dinner');
      expect(guessSlot(23 * 60 + 30), 'Snack');
    });

    test('late risers have breakfast later', () {
      expect(guessSlot(11 * 60 + 15, wakeMin: 9 * 60), 'Breakfast');
    });

    test('after a workout, planned meals, and meals already eaten', () {
      expect(guessSlot(19 * 60 + 30, workoutEndMin: 19 * 60), 'Post-workout');
      expect(guessSlot(21 * 60 + 30, workoutEndMin: 19 * 60), 'Dinner'); // too long after
      expect(guessSlot(16 * 60 + 20, plannedMeals: [('Protein shake', 16 * 60 + 30)]), 'Protein shake');
      // Lunch logged at 1 PM: more food at 2:30 PM is a snack, more at 1:20 PM still lunch.
      expect(guessSlot(14 * 60 + 30, lastLoggedMin: {'Lunch': 13 * 60}), 'Snack');
      expect(guessSlot(13 * 60 + 20, lastLoggedMin: {'Lunch': 13 * 60}), 'Lunch');
    });
  });

  group('totals and learning', () {
    final now = DateTime(2026, 12, 21, 20);
    DateTime daysAgo(int d, int hour) => DateTime(2026, 12, 21 - d, hour);

    test('daily totals, summaries and the protein streak', () {
      final logs = [
        log('Oats', 40, daysAgo(0, 8), kcal: 400),
        log('Chicken rice', 60, daysAgo(0, 13)),
        log('Paneer', 30, daysAgo(1, 13)),
        log('Paneer', 30, daysAgo(1, 20)),
        log('Eggs', 120, daysAgo(2, 9)),
        log('Eggs', 120, daysAgo(3, 9)),
      ];
      final byDay = nutritionByDay(logs);
      expect(byDay[dateKey(now)]!.proteinG, 100);
      expect(byDay[dateKey(now)]!.kcal, 400);
      expect(byDay[dateKey(now)]!.entries, 2);

      final days = [for (var i = 3; i >= 0; i--) DateTime(2026, 12, 21 - i)];
      final s = summarizeNutrition(days, byDay, (_) => 100);
      expect(s.hitDays, 3); // 120, 120, (60 missed), 100
      expect(s.avgProteinG, 100); // 400 g over 4 days
      expect(s.bestProteinG, 120);

      int protein(DateTime d) => byDay[dateKey(d)]?.proteinG ?? 0;
      expect(targetStreak(today: now, valueFor: protein, targetFor: (_) => 100), 1); // yesterday broke it
      expect(targetStreak(today: now, valueFor: protein, targetFor: (_) => 60), 4);
    });

    test('groups a day by slot in eating order', () {
      final logs = [
        log('Toast', 8, daysAgo(0, 8), slot: 'Breakfast'),
        log('Rice', 5, daysAgo(0, 13)),
        log('Eggs', 12, DateTime(2026, 12, 21, 8, 5), slot: 'breakfast'),
      ];
      final groups = groupBySlot(logs);
      expect(groups.map((g) => g.$1), ['Breakfast', 'Lunch']);
      expect(groups.first.$2.map((l) => l.description), ['Toast', 'Eggs']);
    });

    test('suggestions favour saved meals, the slot and how often you eat them', () {
      final logs = [
        for (var d = 0; d < 4; d++) log('Rajma chawal', 21, daysAgo(d + 1, 13)),
        log('Oats with whey', 38, daysAgo(1, 8), slot: 'Breakfast'),
        log('Oats with whey', 35, daysAgo(0, 8), slot: 'Breakfast'),
        log('Old meal', 10, daysAgo(90, 13)), // too old to learn from
      ];
      final saved_ = [saved('Whey shake', 24, slot: 'Post-workout')];
      final lunch = learnedMeals(logs, saved_, now, slot: 'Lunch');
      expect(lunch.first.values.description, 'Rajma chawal');
      expect(lunch.any((m) => m.values.description == 'Old meal'), isFalse);

      final breakfast = learnedMeals(logs, saved_, now, slot: 'Breakfast');
      expect(breakfast.first.values.description, 'Oats with whey');
      expect(breakfast.first.values.proteinG, 35); // the latest values

      final search = learnedMeals(logs, saved_, now, query: 'whey');
      expect(search.map((m) => m.values.description), containsAll(['Oats with whey', 'Whey shake']));
      expect(search.firstWhere((m) => m.values.description == 'Whey shake').isSaved, isTrue);

      expect(knownMeal('  rajma   CHAWAL ', logs, saved_)!.proteinG, 21);
      expect(knownMeal('whey shake', logs, saved_)!.slot, 'Post-workout');
      expect(knownMeal('something new', logs, saved_), isNull);

      // A 30 g gap: the biggest meal that does not overshoot by more than 10 g.
      expect(bestForGap(learnedMeals(logs, saved_, now, count: 10), 30)!.values.description, 'Oats with whey');
      expect(bestForGap(learnedMeals(logs, saved_, now, count: 10), 15)!.values.description, 'Whey shake');
      expect(bestForGap(learnedMeals(logs, saved_, now, count: 10), 5), isNull);
    });
  });

  group('targets', () {
    test('manual carbs and fat override the split; the rest stays auto', () {
      final auto = TargetCalculator.compute(
        weightKg: 70,
        heightCm: 175,
        age: 30,
        sex: Sex.male,
        goal: Goal.maintain,
        activity: ActivityLevel.moderate,
      );
      final custom = TargetCalculator.compute(
        weightKg: 70,
        heightCm: 175,
        age: 30,
        sex: Sex.male,
        goal: Goal.maintain,
        activity: ActivityLevel.moderate,
        fatOverrideG: 60,
      );
      expect(custom.fatG, 60);
      expect(custom.fatIsCustom, isTrue);
      expect(custom.carbsIsCustom, isFalse);
      // Carbs fill what protein and the new fat leave.
      expect(custom.carbsG, ((auto.caloriesKcal! - auto.proteinG * 4 - 60 * 9) / 4).round());

      final noCalories = TargetCalculator.compute(
        weightKg: 70,
        goal: Goal.maintain,
        activity: ActivityLevel.moderate,
        carbsOverrideG: 250,
      );
      expect(noCalories.caloriesKcal, isNull);
      expect(noCalories.carbsG, 250);
      expect(noCalories.fatG, isNull);
    });

    test('protein factor sits within the goal range', () {
      expect(TargetCalculator.proteinFactor(goal: Goal.buildMuscle, activity: ActivityLevel.sedentary), closeTo(1.6, 1e-9));
      expect(TargetCalculator.proteinFactor(goal: Goal.buildMuscle, activity: ActivityLevel.athlete), closeTo(2.2, 1e-9));
      expect(TargetCalculator.protein(weightKg: 160 * kgPerLb, goal: Goal.maintain, activity: ActivityLevel.light),
          95); // 72.6 kg × 1.3 = 94.3 → 95
    });
  });
}
