import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/plan/activity_editor.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/water/water_controller.dart';

Future<void> until(TodayController c, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  c.addListener(check);
  await done.future.timeout(const Duration(seconds: 5));
  c.removeListener(check);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('typing a title auto-fills the activity, and saving stores it', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // Galaxy S24 Ultra at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    late OjasDatabase db;
    late OjasClock clock;
    late WaterController water;
    late MealController meals;
    late TrainingController training;
    late PrepController prep;
    late TodayController ctrl;
    await tester.runAsync(() async {
      db = OjasDatabase(NativeDatabase.memory());
      clock = OjasClock();
      water = WaterController(db, clock);
      meals = MealController(db, clock);
      training = TrainingController(db, clock);
      prep = PrepController(db, clock);
      ctrl = TodayController(db, clock, water, meals, training, prep);
      await until(ctrl, () => ctrl.loaded);
    });

    await tester.pumpWidget(ClockScope(
      clock: clock,
      child: TodayScope(
        controller: ctrl,
        child: MaterialApp(
          theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(onPressed: () => showActivityEditor(context), child: const Text('open')),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('New activity'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Morning walk');
    await tester.pumpAndSettle();
    expect(find.text('Auto-set: Workout · 30m'), findsOneWidget);

    // Days of your choosing are named with their capitals.
    await tester.ensureVisible(find.text('Custom'));
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    // Custom starts with today alone; make it Monday and Wednesday.
    final days = find.descendant(of: find.byType(DayToggles), matching: find.byType(GestureDetector));
    final today = clock.now.weekday;
    for (var d = 1; d <= 7; d++) {
      if ((d == 1 || d == 3) != (d == today)) {
        await tester.ensureVisible(days.at(d - 1));
        await tester.tap(days.at(d - 1));
        await tester.pumpAndSettle();
      }
    }
    expect(find.textContaining('Happens on Mon, Wed'), findsOneWidget);

    // Weekends only.
    await tester.ensureVisible(find.text('Weekends'));
    await tester.tap(find.text('Weekends'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Happens on weekends'), findsOneWidget);

    await tester.tap(find.text('Add to plan'));
    await tester.runAsync(() => until(ctrl, () => ctrl.activities.length == 1));
    await tester.pumpAndSettle();

    final saved = ctrl.activities.single;
    expect(saved.title, 'Morning walk');
    expect(saved.category, KCategory.workout);
    expect(saved.iconKey, 'walk');
    expect(saved.durationMin, 30);
    expect(saved.daysMask, DayMask.weekends);
    expect(find.text('New activity'), findsNothing); // sheet closed

    await tester.runAsync(() async {
      ctrl.dispose();
      training.dispose();
      prep.dispose();
      meals.dispose();
      water.dispose();
      clock.dispose();
      await db.close();
    });
  });
}
