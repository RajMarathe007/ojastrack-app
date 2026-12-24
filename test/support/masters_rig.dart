/// The app's state on an in-memory database with Masters, for tests of the
/// Masters screens and the sheets that use them, and the helpers those
/// tests share: a profile, an opener, scrolling through a list and checking
/// that text shows whole.
library;

import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart' show RenderFittedBox, RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/masters_repository.dart';
import 'package:ojastrack/domain/food_book.dart';
import 'package:ojastrack/domain/food_estimate.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/masters/food_writes.dart';
import 'package:ojastrack/features/masters/masters_controller.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/water/water_controller.dart';
import 'package:ojastrack/state/app_state.dart';

import 'interviews_rig.dart' show settle, until;

/// Every controller the meal sheet and the Masters screens use, on one
/// in-memory database.
class MastersRig {
  late final AppState app;
  late final OjasClock clock;
  late final WaterController water;
  late final MealController meals;
  late final TrainingController training;
  late final PrepController prep;
  late final TodayController today;
  late final MastersController masters;

  /// Opens everything; call inside `tester.runAsync` in widget tests. Masters
  /// writes through [repository] when given, such as one that fails.
  static Future<MastersRig> open({MastersRepository Function(OjasDatabase db)? repository}) async {
    final r = MastersRig();
    r.app = AppState(OjasDatabase(NativeDatabase.memory()));
    final db = r.app.db;
    r.clock = OjasClock();
    r.water = WaterController(db, r.clock);
    r.meals = MealController(db, r.clock);
    // As app.dart links them: targets and new workouts know your exercises.
    r.training = TrainingController(db, r.clock)..exerciseBook = (() => r.masters.exerciseBook);
    r.prep = PrepController(db, r.clock);
    r.today = TodayController(db, r.clock, r.water, r.meals, r.training, r.prep);
    r.masters = MastersController(db, repository: repository?.call(db));
    await until(r.app, () => r.app.loaded);
    await until(r.today, () => r.today.loaded && r.meals.loaded);
    await until(r.masters, () => r.masters.loaded);
    return r;
  }

  OjasDatabase get db => app.db;

  /// Adds a food of your own and waits for it to arrive; returns it.
  Future<FoodEntry> addFood(FoodDraft draft) async {
    final id = await masters.saveFood(null, draft);
    await until(masters, () => masters.foodBook.byId(id) != null);
    return masters.foodBook.byId(id)!;
  }

  /// Saves one of your meals and waits for it to arrive; returns its id.
  Future<String> addMeal(
    String name, {
    List<MealPartDraft> parts = const [],
    int protein = 0,
    String? slot,
  }) async {
    final book = masters.foodBook;
    final totals = parts.isEmpty
        ? SavedMealsCompanion(proteinG: Value(protein))
        : mealTotals(totalOf(parts, book));
    final id = await masters.saveMeal(
      meal: totals.copyWith(description: Value(name), slot: Value(slot)),
      parts: [for (final p in parts) p.toCompanion(book)],
    );
    await until(meals, () => meals.saved.any((s) => s.id == id));
    await until(masters, () => masters.partsOf(id).length == parts.length);
    return id;
  }

  /// The app around [home], as app.dart puts it together.
  Widget wrap(Widget home) => ClockScope(
        clock: clock,
        child: AppScope(
          state: app,
          child: WaterScope(
            controller: water,
            child: MealScope(
              controller: meals,
              child: TrainingScope(
                controller: training,
                child: PrepScope(
                  controller: prep,
                  child: TodayScope(
                    controller: today,
                    child: MastersScope(
                      controller: masters,
                      child: MaterialApp(
                        debugShowCheckedModeBanner: false,
                        theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
                        home: home,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Future<void> close() async {
    masters.dispose();
    today.dispose();
    prep.dispose();
    training.dispose();
    meals.dispose();
    water.dispose();
    clock.dispose();
    app.dispose(); // closes the database
  }
}

/// Unmounts the app and closes [rig], letting drift's stream timers run.
Future<void> closeRig(WidgetTester tester, MastersRig rig) async {
  await tester.pumpWidget(const SizedBox());
  // Drift closes a dropped stream on a zero-length timer; let it run.
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.runAsync(rig.close);
}

/// A profile, which the Plan tab, the Starter routine, the water screens,
/// the widget and the alerts need.
Future<void> addProfile(MastersRig rig) async {
  await rig.app.createProfile(ProfilesCompanion.insert(
    name: 'Test',
    weightKg: 70,
    heightCm: const Value(170),
    goal: Goal.maintain,
    activityLevel: ActivityLevel.light,
  ));
  await until(rig.app, () => rig.app.profile != null);
}

/// The app around a button that runs [open] on tap.
Widget opener(MastersRig rig, String label, void Function(BuildContext context) open) => rig.wrap(Scaffold(
      body: Builder(
        builder: (context) => Center(child: TextButton(onPressed: () => open(context), child: Text(label))),
      ),
    ));

/// The scrolling list of [screen].
Finder listIn(Type screen) => find.descendant(of: find.byType(screen), matching: find.byType(Scrollable)).first;

/// Scrolls [list] to its end a screen at a time, checking each stretch. The
/// end is read again at each step, as lists build more as they scroll.
Future<void> scrollThrough(WidgetTester tester, Finder list, String reason) async {
  for (var i = 0; i < 40; i++) {
    final at = tester.state<ScrollableState>(list).position;
    if (at.pixels >= at.maxScrollExtent) break;
    at.jumpTo(math.min(at.pixels + 600, at.maxScrollExtent));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: '$reason, further down');
  }
}

/// Scrolls [list] back to its top.
Future<void> backToTop(WidgetTester tester, Finder list) async {
  tester.state<ScrollableState>(list).position.jumpTo(0);
  await settle(tester);
}

/// Checks that the text in [scope] shows whole: none of it ends in "…" or
/// runs out of lines or room, and no FittedBox shrinks it below [minScale].
/// For text that must not be cut, such as titles, group labels, pills,
/// choice chips and dialogs; list rows end a long name in "…" by design.
void expectNotCut(Finder scope, String reason, {double minScale = 0.8}) {
  expect(scope, findsWidgets, reason: '$reason: nothing to check');
  bool isIcon(String t) => t.runes.every((r) => r >= 0xE000 && r <= 0xF8FF);
  for (final e in find.descendant(of: scope, matching: find.byType(RichText), matchRoot: true).evaluate()) {
    final r = e.renderObject;
    if (r is! RenderParagraph || !r.attached || !r.hasSize || r.debugNeedsLayout) continue;
    final text = r.text.toPlainText().replaceAll('\n', ' ');
    if (text.trim().isEmpty || isIcon(text)) continue;
    final cut = r.didExceedMaxLines ||
        r.textSize.width > r.size.width + 0.5 ||
        r.textSize.height > r.size.height + 0.5;
    expect(cut, isFalse, reason: '$reason: "$text" is cut short');
  }
  for (final e in find.descendant(of: scope, matching: find.byType(FittedBox), matchRoot: true).evaluate()) {
    final r = e.renderObject;
    if (r is! RenderFittedBox || !r.hasSize) continue;
    final c = r.child;
    if (c == null || !c.hasSize || c.size.isEmpty) continue;
    final s = math.min(r.size.width / c.size.width, r.size.height / c.size.height);
    expect(s, greaterThanOrEqualTo(minScale), reason: '$reason: text shrunk to ${(s * 100).round()}%');
  }
}

/// Every value of the built-in food [b] that the food editor can change,
/// each with one change to it: (what changes, the change).
List<(String, FoodDraft Function(FoodDraft))> builtInFoodChanges(Food b) => [
      ('protein', (d) => d..protein = b.per100.protein + 1),
      ('carbs', (d) => d..carbs = b.per100.carbs + 1),
      ('carbs unknown', (d) => d..carbs = null),
      ('fat', (d) => d..fat = b.per100.fat + 1),
      ('calories', (d) => d..kcal = b.per100.kcal + 1),
      ('serving', (d) => d..servingG = b.servingG + 1),
      ('piece', (d) => d..pieceG = (b.pieceG ?? 9) + 1),
      if (b.pieceG != null) ('no piece', (d) => d..pieceG = null),
      if (b.pieceG != null) ('piece word', (d) => d..pieceWord = 'bite'),
      ('drink', (d) => d..liquid = !d.liquid),
      ('group', (d) => d..category = b.category == FoodCategory.other ? FoodCategory.dishes : FoodCategory.other),
      ('other names', (d) => d..aliases = 'x'),
      ('serving word', (d) => d..servingWord = 'bowl'),
      ('picture', (d) => d..picture = 'bowl'),
    ];
