/// The app's state on an in-memory database, for tests of the interview
/// screens and cards, with helpers to wait for streams and animations.
library;

import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/interview_types.dart';
import 'package:ojastrack/domain/interviews.dart';
import 'package:ojastrack/domain/prep_library.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/interviews/interviews_controller.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/water/water_controller.dart';
import 'package:ojastrack/state/app_state.dart';

/// Waits until a controller's streams have delivered what [test] expects.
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

/// The background animates for ever, so pump past transitions instead of settling.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Waits for database writes started by a tap: real time and frames, turn about.
Future<void> waitFor(WidgetTester tester, bool Function() test) async {
  for (var i = 0; i < 150 && !test(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  expect(test(), isTrue);
}

/// Made-up notes: two cards on a finished lesson, one on a lesson not
/// reached yet.
const goNotes = '''
# MODULE 1 — GO BASICS

# LESSON 2 — Variables

Declared with var, or := inside functions.

### Q1. What is the difference between var and :=?

var works anywhere; := only inside functions.

### Q2. Can you redeclare a variable with :=?

Only with at least one new name on the left.

# MODULE 5 — CONCURRENCY

# LESSON 1 — Goroutines

A function running at the same time as others.

### Q1. What is a goroutine?

A function running concurrently, scheduled by the Go runtime.
''';

/// Every controller the interview screens use, on one in-memory database.
class InterviewsRig {
  late final AppState app;
  late final OjasClock clock;
  late final WaterController water;
  late final MealController meals;
  late final TrainingController training;
  late final PrepController prep;
  late final TodayController today;
  late final InterviewsController interviews;

  /// Opens everything; call inside `tester.runAsync` in widget tests.
  static Future<InterviewsRig> open() async {
    final r = InterviewsRig();
    r.app = AppState(OjasDatabase(NativeDatabase.memory()));
    final db = r.app.db;
    r.clock = OjasClock();
    r.water = WaterController(db, r.clock);
    r.meals = MealController(db, r.clock);
    r.training = TrainingController(db, r.clock);
    r.prep = PrepController(db, r.clock);
    r.today = TodayController(db, r.clock, r.water, r.meals, r.training, r.prep);
    r.interviews = InterviewsController(db, r.clock);
    await until(r.app, () => r.app.loaded);
    await until(r.today, () => r.today.loaded);
    await until(r.prep, () => r.prep.loaded);
    await until(r.interviews, () => r.interviews.loaded);
    return r;
  }

  OjasDatabase get db => app.db;

  /// The Go backend track with the first 15 items done and [goNotes] in it.
  Future<String> goTrack() async {
    final id = await prep.addTemplate(goBackendTrack, startAt: 15);
    await until(prep, () => prep.progressOf(id).done == 15);
    await prep.importNotes(id, goNotes);
    await until(prep, () => prep.cardCount == 3);
    return id;
  }

  /// Adds an application and waits for it to arrive.
  Future<ApplicationRow> addApp(
    String company, {
    String role = 'Backend engineer (Go)',
    AppStage stage = AppStage.applied,
    String? location,
    String? source,
    String? link,
    String? notes,
    String? trackId,
    int daysOld = 0,
  }) async {
    final id = await interviews.addApplication(ApplicationDraft(
      company: company,
      role: role,
      stage: stage,
      appliedDay: stage == AppStage.wishlist ? null : dateKey(clock.now.subtract(Duration(days: daysOld))),
      location: location,
      source: source,
      link: link,
      notes: notes,
      trackId: trackId,
    ));
    if (daysOld > 0) {
      final then = clock.now.subtract(Duration(days: daysOld));
      await (db.update(db.jobApplications)..where((a) => a.id.equals(id)))
          .write(JobApplicationsCompanion(createdAt: Value(then), updatedAt: Value(then)));
      final settled = then.add(const Duration(seconds: 1));
      await until(interviews, () => interviews.applicationById(id)?.createdAt.isBefore(settled) ?? false);
    }
    await until(interviews, () => interviews.applicationById(id) != null);
    return interviews.applicationById(id)!;
  }

  /// Adds a round and waits for it to arrive.
  Future<RoundRow> addRound(ApplicationRow app, RoundDraft draft) async {
    final saved = await interviews.addRound(app, draft);
    await until(interviews, () => interviews.roundById(saved.id) != null);
    return interviews.roundById(saved.id)!;
  }

  /// Today at [minuteOfDay] on the rig's clock, plus [days].
  DateTime todayAt(int minuteOfDay, {int days = 0}) {
    final n = clock.now;
    return DateTime(n.year, n.month, n.day + days, minuteOfDay ~/ 60, minuteOfDay % 60);
  }

  /// The app around [home], as main.dart puts it together.
  Widget wrap(Widget home, {DayPhase? phase}) => ClockScope(
        clock: clock,
        child: AppScope(
          state: app,
          child: PrepScope(
            controller: prep,
            child: TodayScope(
              controller: today,
              child: InterviewsScope(
                controller: interviews,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: ojasTheme(ThemePack.livingSky, phase ?? clock.phase.value),
                  home: home,
                ),
              ),
            ),
          ),
        ),
      );

  Future<void> close() async {
    interviews.dispose();
    today.dispose();
    prep.dispose();
    training.dispose();
    meals.dispose();
    water.dispose();
    clock.dispose();
    app.dispose(); // closes the database
  }
}
