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
import 'package:ojastrack/domain/prep_library.dart';
import 'package:ojastrack/domain/prep_types.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/prep/revision_screen.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/water/water_controller.dart';
import 'package:ojastrack/state/app_state.dart';

Future<void> until(Listenable c, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  c.addListener(check);
  await done.future.timeout(const Duration(seconds: 5));
  c.removeListener(check);
}

/// Made-up notes: one lesson with two cards, one with notes only.
const notes = '''
# MODULE 1 — GO BASICS

# LESSON 2 — Variables

Declared with var, or := inside functions.

### Q1. What is the difference between var and :=?

var works anywhere; := only inside functions.

### Q2. Can you redeclare a variable with :=?

Only with at least one new name on the left.

# LESSON 5 — Zero values

Every type starts at its zero value: 0, "", false or nil.
''';

/// The background animates for ever, so pump past transitions instead of settling.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Waits for writes started by a tap: they run in the test's zone, so it
/// takes real time and frames, turn about. Up to 10 s of real time, as a
/// busy machine running the whole suite can be slow.
Future<void> waitFor(WidgetTester tester, bool Function() test) async {
  final watch = Stopwatch()..start();
  while (!test() && watch.elapsed < const Duration(seconds: 10)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  expect(test(), isTrue);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets(
    'a revision goes through cards, then notes, and schedules the next review',
    (tester) async {
      tester.view.physicalSize = const Size(1236, 2676);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      late AppState app;
      late OjasClock clock;
      late WaterController water;
      late MealController meals;
      late TrainingController training;
      late PrepController prep;
      late TodayController today;
      late String trackId;
      PrepLessonRow lesson(String title) =>
          prep.itemsOf(trackId).firstWhere((l) => l.title == title);

      await tester.runAsync(() async {
        app = AppState(OjasDatabase(NativeDatabase.memory()));
        final db = app.db;
        clock = OjasClock();
        water = WaterController(db, clock);
        meals = MealController(db, clock);
        training = TrainingController(db, clock);
        prep = PrepController(db, clock);
        today = TodayController(db, clock, water, meals, training, prep);
        await until(app, () => app.loaded);
        await until(today, () => today.loaded);
        await until(prep, () => prep.loaded);
        trackId = await prep.addTemplate(goBackendTrack, startAt: 15);
        await until(prep, () => prep.progressOf(trackId).done == 15);
        await prep.importNotes(trackId, notes);
        await until(prep, () => prep.cardCount == 2);
        await prep.repo.updateLessons({
          for (final t in ['Variables', 'Zero values'])
            lesson(t).id: PrepLessonsCompanion(
              nextReview: Value(prep.todayKey),
            ),
        });
        await until(prep, () => prep.dueLessons.length == 2);
      });

      await tester.pumpWidget(
        ClockScope(
          clock: clock,
          child: AppScope(
            state: app,
            child: PrepScope(
              controller: prep,
              child: TodayScope(
                controller: today,
                child: MaterialApp(
                  theme: ojasTheme(ThemePack.livingSky, DayPhase.day),
                  home: Scaffold(
                    body: Builder(
                      builder: (context) => Center(
                        child: TextButton(
                          onPressed: () => openRevision(context),
                          child: const Text('revise'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('revise'));
      await settle(tester);
      expect(find.text('1 of 2'), findsOneWidget);
      expect(find.text('Card 1 of 2'), findsOneWidget);
      expect(
        find.text('What is the difference between var and :=?'),
        findsOneWidget,
      );

      // First card: remembered. Second card: missed.
      await tester.tap(find.text('Show answer'));
      await settle(tester);
      expect(
        find.textContaining('only inside functions', findRichText: true),
        findsOneWidget,
      );
      await tester.tap(find.text('Got it'));
      await settle(tester);
      expect(find.text('Card 2 of 2'), findsOneWidget);
      await tester.tap(find.text('Show answer'));
      await settle(tester);
      await tester.tap(find.text('Missed'));
      await waitFor(
        tester,
        () => lesson('Variables').nextReview != prep.todayKey,
      );
      await settle(tester);

      // A lesson without cards: recall from memory, then check the notes.
      expect(find.text('2 of 2'), findsOneWidget);
      expect(find.text('Zero values'), findsWidgets);
      await tester.tap(find.text('Check my notes'));
      await settle(tester);
      expect(
        find.textContaining(
          'Every type starts at its zero value',
          findRichText: true,
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Shaky'));
      await waitFor(tester, () => prep.dueLessons.isEmpty);
      await settle(tester);

      expect(find.text('2 lessons revised'), findsOneWidget);
      final cards = prep.cardsOf(lesson('Variables').id);
      expect(
        cards.map((c) => c.lastResult),
        containsAll([Recall.gotIt, Recall.missed]),
      );
      expect(
        cards.where((c) => c.lastResult == Recall.missed).single.missedCount,
        1,
      );
      // A missed card brings the lesson back tomorrow.
      expect(
        lesson('Variables').nextReview,
        dateKey(prep.today.add(const Duration(days: 1))),
      );
      expect(lesson('Zero values').nextReview, isNot(prep.todayKey));

      await tester.tap(find.text('Done'));
      await settle(tester);
      expect(find.text('revise'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        today.dispose();
        training.dispose();
        prep.dispose();
        meals.dispose();
        water.dispose();
        clock.dispose();
        app.dispose(); // closes the database
      });
    },
  );
}
