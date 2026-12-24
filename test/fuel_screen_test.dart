import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/core/widgets/bits.dart' show PillButton;
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/nutrition.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/fuel/fuel_screen.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/meals/meals_view.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/water/hydration_view.dart';
import 'package:ojastrack/features/water/water_controller.dart';
import 'package:ojastrack/state/app_state.dart';

import 'support/interviews_rig.dart' show settle;
import 'support/masters_rig.dart';

Future<void> until(Listenable l, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  l.addListener(check);
  await done.future.timeout(const Duration(seconds: 5));
  l.removeListener(check);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('Fuel tab lays out on a phone, logs water and logs a meal', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // Galaxy S24 Ultra at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    FuelScreen.view.value = FuelView.water;

    late AppState app;
    late OjasClock clock;
    late WaterController water;
    late MealController meals;
    late TrainingController training;
    late PrepController prep;
    late TodayController today;
    await tester.runAsync(() async {
      app = AppState(OjasDatabase(NativeDatabase.memory()));
      clock = OjasClock();
      water = WaterController(app.db, clock);
      meals = MealController(app.db, clock);
      training = TrainingController(app.db, clock);
      prep = PrepController(app.db, clock);
      today = TodayController(app.db, clock, water, meals, training, prep);
      await until(app, () => app.loaded);
      await app.createProfile(ProfilesCompanion.insert(
        name: 'Test',
        weightKg: 70,
        heightCm: const Value(170),
        goal: Goal.maintain,
        activityLevel: ActivityLevel.light,
      ));
      await until(app, () => app.profile != null);
      await until(today, () => today.loaded && water.loaded && meals.loaded);
    });

    await tester.pumpWidget(ClockScope(
      clock: clock,
      child: AppScope(
        state: app,
        child: WaterScope(
          controller: water,
          child: MealScope(
            controller: meals,
            child: TodayScope(
              controller: today,
              child: MaterialApp(
                theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
                home: const Scaffold(body: FuelScreen()),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 2)); // entrance animations
    expect(tester.takeException(), isNull);
    expect(find.text('Quick add'), findsOneWidget);
    expect(find.textContaining('of 2.5 L'), findsOneWidget); // 70 kg × 35 ml, rounded

    // One tap on the 250 ml tile.
    await tester.tap(find.text('250').first);
    await tester.runAsync(() => until(water, () => water.todayMl == 250));
    await tester.pump(const Duration(seconds: 1));

    // "Other" opens the sheet; nudge the amount up by 50 and log it.
    await tester.tap(find.text('Other'));
    await tester.pump(); // the sheet's animation starts on this frame
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Log water'), findsWidgets);
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.byIcon(Icons.add_rounded)));
    await tester.pump();
    await tester.tap(find.text('Log 300 ml'));
    await tester.runAsync(() => until(water, () => water.todayMl == 550));
    await tester.pump(const Duration(seconds: 1));
    expect(water.logsOn(water.today).map((l) => l.ml), [250, 300]);

    // Meals: empty at first, with the protein target from the profile.
    await tester.tap(find.text('Meals & protein'));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    expect(find.text('PROTEIN TODAY'), findsOneWidget);
    expect(find.text('Log your first meal'), findsOneWidget);
    expect(find.textContaining('Target 90 g'), findsOneWidget); // 70 kg × 1.3 g/kg (maintain, light) → 90 g

    // Type a meal: the protein is estimated from the text.
    final logButton = find.text('Log a meal');
    await tester.ensureVisible(logButton);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(logButton);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(
        find.widgetWithText(TextField, 'What did you eat?'), '3 eggs and 2 slices whole wheat toast');
    await tester.pump();
    expect(find.textContaining('Estimate: 3× egg 19 g + 2× toast 7 g'), findsOneWidget);
    expect(find.text('Log 26 g'), findsOneWidget);
    await tester.tap(find.text('Log 26 g'));
    await tester.runAsync(() => until(meals, () => meals.todayProteinG == 26));
    await tester.pump(const Duration(seconds: 1));
    expect(meals.logsOn(meals.today).single.kcal, greaterThan(300));
    expect(find.text('3 eggs and 2 slices whole wheat toast'), findsWidgets);
    expect(find.text('64 g to go'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    // Drift closes a dropped stream on a zero-length timer; let it run.
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.runAsync(() async {
      today.dispose();
      training.dispose();
      prep.dispose();
      meals.dispose();
      water.dispose();
      clock.dispose();
      app.dispose(); // closes the database
    });
  });

  // After the test above: the app's fonts, loaded here, stay for the rest
  // of the file.
  testWidgets('the Fuel tab fits twice the text size on both views, with my meals and targets', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // 412 dp wide at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(() => FuelScreen.view.value = FuelView.water);
    const plate = 'Paneer roti plate with a bowl of dal and a salad on the side';
    late MastersRig rig;
    late String plateId;
    await tester.runAsync(() async {
      rig = await MastersRig.open();
      await addProfile(rig);
      await rig.today.addWater(250);
      await rig.today.addMeal(const MealValues(
        slot: 'Lunch',
        description: 'Rice, dal and a big bowl of curd',
        proteinG: 30,
        carbsG: 80,
        fatG: 12,
        kcal: 560,
      ));
      plateId = await rig.addMeal(plate, protein: 32);
      await rig.addMeal('Protein oats', protein: 30);
      await until(rig.meals, () => rig.meals.todayProteinG == 30 && rig.meals.saved.length == 2);
    });

    // The whole tab on [view], its header too, scrolled from top to end.
    Future<Finder> show(FuelView view, String reason) async {
      FuelScreen.view.value = view;
      await tester.pumpWidget(rig.wrap(const Scaffold(body: FuelScreen())));
      await tester.runAsync(GoogleFonts.pendingFonts);
      await settle(tester);
      expect(tester.takeException(), isNull, reason: reason);
      // Both choices at the top show whole, on two lines if need be.
      expectNotCut(find.text('Water'), '$reason: the header');
      expectNotCut(find.text('Meals & protein'), '$reason: the header');
      final list = find.byType(Scrollable).first;
      await scrollThrough(tester, list, reason);
      await backToTop(tester, list);
      return list;
    }

    await show(FuelView.water, 'water');
    expect(find.byType(HydrationView), findsOneWidget);
    expect(find.text('Quick add'), findsOneWidget);
    final list = await show(FuelView.meals, 'meals');
    expect(find.byType(MealsView), findsOneWidget);
    expect(find.text('PROTEIN TODAY'), findsOneWidget);

    // My meals: the count goes under its title, and each log pill under
    // the meal's name, which keeps the name wide enough to read.
    final count = find.text('2 saved');
    await tester.scrollUntilVisible(count, 300, scrollable: list);
    await settle(tester);
    expect(tester.getTopLeft(count).dy, greaterThanOrEqualTo(tester.getBottomLeft(find.text('My meals')).dy - 1));
    // In the My meals card; Quick log shows it too.
    final name = find.descendant(of: find.byKey(ValueKey('saved-$plateId')), matching: find.text(plate));
    await tester.scrollUntilVisible(name, 300, scrollable: list);
    await settle(tester);
    expect(
      tester.getTopLeft(find.widgetWithText(PillButton, '+ 32 g')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(name).dy),
    );
    expect(tester.takeException(), isNull);
    await closeRig(tester, rig);
  });
}
