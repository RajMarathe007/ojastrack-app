import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/fuel/fuel_screen.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/water/water_controller.dart';
import 'package:ojastrack/state/app_state.dart';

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

  testWidgets('Fuel tab lays out on a phone and logs water', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // Galaxy S24 Ultra at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    late AppState app;
    late OjasClock clock;
    late WaterController water;
    late TodayController today;
    await tester.runAsync(() async {
      app = AppState(OjasDatabase(NativeDatabase.memory()));
      clock = OjasClock();
      water = WaterController(app.db, clock);
      today = TodayController(app.db, clock, water);
      await until(app, () => app.loaded);
      await app.createProfile(ProfilesCompanion.insert(
        name: 'Test',
        weightKg: 70,
        heightCm: const Value(170),
        goal: Goal.maintain,
        activityLevel: ActivityLevel.light,
      ));
      await until(app, () => app.profile != null);
      await until(today, () => today.loaded && water.loaded);
    });

    await tester.pumpWidget(ClockScope(
      clock: clock,
      child: AppScope(
        state: app,
        child: WaterScope(
          controller: water,
          child: TodayScope(
            controller: today,
            child: MaterialApp(
              theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
              home: const Scaffold(body: FuelScreen()),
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

    // Meals view switches in without errors.
    await tester.tap(find.text('Meals & protein'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Meals arrive in Phase 4'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      today.dispose();
      water.dispose();
      clock.dispose();
      app.dispose(); // closes the database
    });
  });
}
