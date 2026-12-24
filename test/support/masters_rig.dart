/// The app's state on an in-memory database with Masters, for tests of the
/// Foods and My meals screens and of the meal sheet with your foods.
library;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/food_book.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/masters/food_writes.dart';
import 'package:ojastrack/features/masters/masters_controller.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/water/water_controller.dart';
import 'package:ojastrack/state/app_state.dart';

import 'interviews_rig.dart' show until;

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

  /// Opens everything; call inside `tester.runAsync` in widget tests.
  static Future<MastersRig> open() async {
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
    r.masters = MastersController(db);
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
