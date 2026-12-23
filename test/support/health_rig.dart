/// What the Samsung Health tests share: a Health Connect stand-in that
/// remembers what it was asked, and the app on an in-memory database with
/// the health service around it.
library;

import 'dart:async';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/health_stats.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/health/health_service.dart';
import 'package:ojastrack/features/health/health_source.dart';
import 'package:ojastrack/state/app_state.dart';

/// Waits until [test] holds, checking whenever [l] changes.
Future<void> until(Listenable l, bool Function() test) async {
  if (test()) return;
  final done = Completer<void>();
  void check() {
    if (test() && !done.isCompleted) done.complete();
  }

  l.addListener(check);
  try {
    await done.future.timeout(const Duration(seconds: 5));
  } finally {
    l.removeListener(check);
  }
}

/// Health Connect as the tests set it up: what's on the phone, what's
/// allowed, the steps, sleeps and weigh-ins it holds, and every read.
class FakeHealthSource extends HealthSource {
  HealthAvailability available = HealthAvailability.ready;

  /// What OjasTrack may read now, and what asking allows.
  HealthAccess current = HealthAccess.none;
  HealthAccess grants = HealthAccess.everything;

  /// Steps by day key, for reads that start at that day's midnight.
  final stepsByDay = <String, int>{};
  final sessions = <SleepSession>[];
  final readings = <WeightReading>[];

  /// Every steps read, as asked.
  final stepReads = <(DateTime, DateTime)>[];
  var reads = 0;
  var requests = 0;
  var opened = 0;
  var installs = 0;

  /// Makes reads throw, as a broken connection would.
  var fail = false;

  @override
  Future<HealthAvailability> availability() async => available;

  @override
  Future<HealthAccess> hasAccess() async => current;

  @override
  Future<HealthAccess> requestAccess({LaunchGuard guard = noGuard}) async {
    requests++;
    await guard(Future<void>.value());
    return current = grants;
  }

  @override
  Future<bool> openSettings() async {
    opened++;
    return true;
  }

  @override
  Future<void> install() async => installs++;

  @override
  Future<int?> steps(DateTime start, DateTime end) async {
    if (fail) throw StateError('Health Connect went away');
    stepReads.add((start, end));
    return stepsByDay[dateKey(start)];
  }

  @override
  Future<List<SleepSession>> sleep(DateTime start, DateTime end) async {
    if (fail) throw StateError('Health Connect went away');
    return [for (final s in sessions) if (s.end.isAfter(start) && !s.end.isAfter(end)) s];
  }

  @override
  Future<List<WeightReading>> weights(DateTime start, DateTime end) async {
    if (fail) throw StateError('Health Connect went away');
    reads++;
    return [for (final w in readings) if (!w.at.isBefore(start) && !w.at.isAfter(end)) w];
  }
}

/// The app with a profile and the health service, on an in-memory database.
class HealthRig {
  late final AppState app;
  late final OjasClock clock;
  late final HealthService health;

  /// With [on], Samsung Health is already connected (but not yet read).
  static Future<HealthRig> open({required HealthSource source, bool on = false}) async {
    final r = HealthRig();
    r.app = AppState(OjasDatabase(NativeDatabase.memory()));
    r.clock = OjasClock();
    await until(r.app, () => r.app.loaded);
    await r.app.createProfile(ProfilesCompanion.insert(
      name: 'Test',
      weightKg: 70,
      heightCm: const Value(170),
      goal: Goal.maintain,
      activityLevel: ActivityLevel.light,
    ));
    await until(r.app, () => r.app.profile != null);
    if (on) {
      await r.app.setSetting(HealthKeys.on, true);
      await until(r.app, () => r.app.settings.flag(HealthKeys.on));
    }
    r.health = HealthService(app: r.app, clock: r.clock, source: source);
    await until(r.health, () => r.health.loaded);
    return r;
  }

  OjasDatabase get db => app.db;

  /// Midnight today by the app's clock, and [n] days before it.
  DateTime daysAgo(int n) {
    final t = dayOf(clock.now);
    return DateTime(t.year, t.month, t.day - n);
  }

  Future<List<BodyLogRow>> bodyLogs() =>
      (db.select(db.bodyLogs)..orderBy([(b) => OrderingTerm.asc(b.loggedAt)])).get();

  Future<void> close() async {
    health.dispose();
    clock.dispose();
    app.dispose();
  }

  /// For widget tests: opens the rig at [minute] today with the service
  /// started, and with [on] waits for its first read.
  static Future<HealthRig> openFor(
    WidgetTester tester, {
    HealthSource source = const DemoHealthSource(),
    bool on = false,
    int minute = 12 * 60,
  }) async {
    late HealthRig r;
    await tester.runAsync(() async {
      r = await open(source: source, on: on);
      r.clock.previewAt(minute);
      await r.health.start();
      if (on) {
        for (var i = 0; i < 250 && (r.health.lastRead == null || r.health.reading); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        await until(r.health, () => r.health.rows.isNotEmpty);
      }
    });
    return r;
  }

  /// Unmounts what was pumped and closes everything.
  Future<void> closeFor(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(close);
  }

  /// [home] in the app's scopes, in the look of the clock's time of day
  /// (set it first with `clock.previewAt`), with text [textScale] times
  /// its size.
  Widget wrap(Widget home, {double textScale = 1}) => ClockScope(
        clock: clock,
        child: AppScope(
          state: app,
          child: HealthScope(
            service: health,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ojasTheme(ThemePack.livingSky, clock.phase.value),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
              home: home,
            ),
          ),
        ),
      );
}

/// The background drifts for ever, so pump past transitions instead of
/// settling.
Future<void> settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Waits until [test] holds, giving reads and writes started by a tap real
/// time to finish.
Future<void> waitFor(WidgetTester tester, bool Function() test, {String? reason}) async {
  for (var i = 0; i < 250 && !test(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(test(), isTrue, reason: reason);
}
