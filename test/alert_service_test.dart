import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ojastrack/core/theme/theme.dart';
import 'package:ojastrack/core/time/day_phase.dart';
import 'package:ojastrack/core/time/ojas_clock.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/data/repositories.dart';
import 'package:ojastrack/domain/alerts.dart';
import 'package:ojastrack/domain/profile_enums.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/alerts/alert_actions.dart';
import 'package:ojastrack/features/alerts/alert_engine.dart';
import 'package:ojastrack/features/alerts/alert_service.dart';
import 'package:ojastrack/features/alerts/alerts_screen.dart';
import 'package:ojastrack/features/alerts/reminder_sheet.dart';
import 'package:ojastrack/features/meals/meal_controller.dart';
import 'package:ojastrack/features/plan/activity_editor.dart';
import 'package:ojastrack/features/prep/prep_controller.dart';
import 'package:ojastrack/features/today/data/today_controller.dart';
import 'package:ojastrack/features/train/training_controller.dart';
import 'package:ojastrack/features/water/water_controller.dart';
import 'package:ojastrack/features/widget/home_widget_service.dart';
import 'package:ojastrack/features/widget/widget_snapshot.dart';
import 'package:ojastrack/state/app_state.dart';

import 'revision_screen_test.dart' show settle, until, waitFor;

/// Stands in for Android: remembers what is scheduled.
class FakeEngine implements AlertEngine {
  final pendingById = <int, String?>{};
  final scheduled = <String>[];
  final cancelled = <int>[];
  final shown = <PlannedAlert>[];
  final opened = <String>[];
  var asks = 0;
  var sound = SoundCheck.unknown;

  /// Each set of sounds the channels were made with.
  final tonesUsed = <Map<AlertChannel, AlertTone>>[];

  /// What useTones answers: false while an old channel still has an alert
  /// showing.
  var tidy = true;

  /// "channel:tone" for each sound played to try it.
  final played = <String>[];
  var stops = 0;
  var play = TonePlay.playing;

  @override
  /// False for the browser preview.
  @override
  bool supported = true;

  @override
  Future<void> init(void Function(AlertTap tap) onTap) async {}

  @override
  Future<AlertTap?> launchTap() async => null;

  @override
  Future<AlertAccess> access() async => const AlertAccess(notifications: true, exact: true);

  @override
  Future<AlertAccess> requestAccess({bool exact = false}) async {
    asks++;
    return access();
  }

  @override
  Future<SoundCheck> soundCheck() async => sound;

  @override
  Future<void> openSettings({AlertChannel? channel, bool doNotDisturb = false}) async =>
      opened.add(doNotDisturb ? 'dnd' : 'channel:${channel?.name}');

  @override
  Future<bool> useTones(Map<AlertChannel, AlertTone> tones) async {
    tonesUsed.add(Map.of(tones));
    return tidy;
  }

  @override
  Future<TonePlay> playTone(AlertTone tone, {AlertChannel channel = AlertChannel.activities}) async {
    played.add('${channel.name}:${tone.name}');
    return play;
  }

  @override
  Future<void> stopTone() async => stops++;

  @override
  Future<List<PendingAlert>> pending() async => [for (final e in pendingById.entries) PendingAlert(e.key, e.value)];

  @override
  Future<void> schedule(PlannedAlert alert, {required bool exact}) async {
    scheduled.add(alert.key);
    pendingById[alert.id] = alert.payload;
  }

  @override
  Future<void> show(PlannedAlert alert) async => shown.add(alert);

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
    pendingById.remove(id);
  }

  @override
  Future<void> cancelAll() async {
    pendingById.clear();
    shown.clear();
  }
}

/// The app's state on an in-memory database, with only activity alerts on.
class Rig {
  late final AppState app;
  late final OjasClock clock;
  late final WaterController water;
  late final MealController meals;
  late final TrainingController training;
  late final PrepController prep;
  late final TodayController today;
  late final AlertService alerts;
  final engine = FakeEngine();

  static Future<Rig> open({OjasDatabase? database}) async {
    final r = Rig();
    r.app = AppState(database ?? OjasDatabase(NativeDatabase.memory()));
    r.clock = OjasClock();
    final db = r.app.db;
    r.water = WaterController(db, r.clock);
    r.meals = MealController(db, r.clock);
    r.training = TrainingController(db, r.clock);
    r.prep = PrepController(db, r.clock);
    r.today = TodayController(db, r.clock, r.water, r.meals, r.training, r.prep);
    await until(r.app, () => r.app.loaded);
    await r.app.createProfile(ProfilesCompanion.insert(
      name: 'Test',
      weightKg: 70,
      heightCm: const Value(170),
      goal: Goal.maintain,
      activityLevel: ActivityLevel.light,
    ));
    for (final key in [AlertPrefs.keyWater, AlertPrefs.keyProtein, AlertPrefs.keyRevision]) {
      await r.app.setAlertPref(key, false);
    }
    await until(r.app, () => r.app.profile != null && !r.app.settings.alerts.revision);
    await until(r.today, () => r.today.loaded && r.water.loaded && r.meals.loaded && r.training.loaded && r.prep.loaded);
    r.alerts = AlertService(app: r.app, today: r.today, clock: r.clock, engine: r.engine, debounce: Duration.zero);
    return r;
  }

  int get nowMin => clock.now.hour * 60 + clock.now.minute;

  /// A daily activity [minutesAhead] from now.
  Future<String> addSoon(String title, {int minutesAhead = 180}) => today.addActivity(ActivitiesCompanion.insert(
        title: title,
        category: KCategory.workout,
        startMin: (nowMin + minutesAhead) % 1440,
        durationMin: 30,
        repeat: RepeatKind.days,
      ));

  Future<void> close() async {
    alerts.dispose();
    today.dispose();
    prep.dispose();
    training.dispose();
    meals.dispose();
    water.dispose();
    clock.dispose();
    app.dispose();
  }

  Widget wrap(Widget home) => ClockScope(
        clock: clock,
        child: AppScope(
          state: app,
          child: TodayScope(
            controller: today,
            child: AlertScope(
              service: alerts,
              child: MaterialApp(theme: ojasTheme(ThemePack.livingSky, DayPhase.day), home: home),
            ),
          ),
        ),
      );
}

/// Waits for background work that has no listener to wait on.
Future<void> eventually(String what, bool Function() test) async {
  for (var i = 0; i < 150 && !test(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(test(), isTrue, reason: what);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  test('a version 5 database (Phase 6) gains alert times and keeps its activities', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final dir = Directory.systemTemp.createTempSync('ojas');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/v5.db');
    var d = OjasDatabase(NativeDatabase(file));
    final id = await ScheduleRepository(d).add(ActivitiesCompanion.insert(
      title: 'Gym',
      category: KCategory.workout,
      startMin: 18 * 60,
      durationMin: 60,
      repeat: RepeatKind.days,
    ));
    await d.customStatement('ALTER TABLE activities DROP COLUMN alert_before');
    await d.customStatement('PRAGMA user_version = 5');
    await d.close();

    d = OjasDatabase(NativeDatabase(file)); // migrates 5 → 6
    final a = await d.select(d.activities).getSingle();
    expect((a.title, a.alertBefore), ('Gym', null));
    await ScheduleRepository(d).update(id, const ActivitiesCompanion(alertBefore: Value(15)));
    expect((await d.select(d.activities).getSingle()).alertBefore, 15);
    await d.close();
  });

  test('alert buttons write what the same tap in the app would', () async {
    final db = OjasDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final schedule = ScheduleRepository(db);
    final drink = await schedule.add(ActivitiesCompanion.insert(
      title: 'Drink water',
      category: KCategory.water,
      startMin: 8 * 60 + 50,
      durationMin: 5,
      repeat: RepeatKind.days,
    ));
    final call = await schedule.add(ActivitiesCompanion.insert(
      title: 'Call home',
      category: KCategory.routine,
      startMin: 12 * 60,
      durationMin: 15,
      repeat: RepeatKind.once,
      onceDay: const Value('2026-12-21'),
    ));
    await schedule.setOutcome(call, '2026-12-21', status: OccurrenceStatus.pending, startMin: 13 * 60);
    final now = DateTime(2026, 12, 21, 9);

    // "+300 ml" on a water check-in logs it and ticks off the drink due now.
    final check = PlannedAlert(
      id: 5,
      key: 'w:2026-12-21:660',
      kind: AlertKind.water,
      at: now,
      title: 'Water check',
      body: '',
      channel: AlertChannel.water,
      buttons: const [AlertButton.water, AlertButton.snooze],
      day: '2026-12-21',
      ml: 300,
    );
    // Before onboarding, or after Erase all data, the buttons do nothing.
    expect(await runAlertButton(db, AlertTap(check, button: AlertButton.water), now), isNull);
    expect(await runAlertButton(db, AlertTap(check, button: AlertButton.snooze), now), isNull);
    expect(await db.select(db.waterLogs).get(), isEmpty);
    await ProfileRepository(db).create(ProfilesCompanion.insert(
      name: 'Test',
      weightKg: 70,
      heightCm: const Value(170),
      goal: Goal.maintain,
      activityLevel: ActivityLevel.light,
    ));

    expect(await runAlertButton(db, AlertTap(check, button: AlertButton.water), now), isNull);
    final logs = await db.select(db.waterLogs).get();
    expect((logs.single.ml, logs.single.day, logs.single.loggedAt), (300, '2026-12-21', now));
    var outcomes = await db.select(db.occurrences).get();
    expect(outcomes.singleWhere((o) => o.activityId == drink).status, OccurrenceStatus.done);

    // Done keeps the time it was moved to.
    final alert = PlannedAlert(
      id: 6,
      key: 'a:$call:2026-12-21',
      kind: AlertKind.activity,
      at: now,
      title: 'Call home',
      body: '',
      channel: AlertChannel.activities,
      buttons: const [AlertButton.done, AlertButton.snooze],
      activityId: call,
      day: '2026-12-21',
    );
    await runAlertButton(db, AlertTap(alert, button: AlertButton.done), now);
    outcomes = await db.select(db.occurrences).get();
    final o = outcomes.singleWhere((o) => o.activityId == call);
    expect((o.status, o.startMin), (OccurrenceStatus.done, 13 * 60));

    // Snooze writes nothing and comes back later, with the sound picked now.
    await SettingsRepository(db).set('${AlertPrefs.keyTone}activities', AlertTone.spark.name);
    final again = await runAlertButton(db, AlertTap(alert, button: AlertButton.snooze), now);
    expect(again!.at, now.add(const Duration(minutes: 10)));
    expect(AlertIds.isSnooze(again.id), isTrue);
    expect((again.sound, again.channelId), (AlertTone.spark, 'ojas_activities_3_spark'));
    expect((await db.select(db.occurrences).get()).length, 2);
  });

  test('the phone holds exactly the planned alerts, changed only where needed', () async {
    final r = await Rig.open();
    addTearDown(r.close);
    final gym = await r.addSoon('Gym');
    await r.alerts.start();
    await eventually('planned', () => r.alerts.upcoming.length >= 6);
    final e = r.engine;
    await eventually('scheduled', () => e.pendingById.length == r.alerts.upcoming.length);

    // Permission is asked for once.
    expect(e.asks, 1);
    await until(r.app, () => r.app.settings.alerts.asked);
    expect(e.pendingById.keys.toSet(), {for (final a in r.alerts.upcoming) a.id});

    // Nothing changed: nothing is sent again.
    final sent = e.scheduled.length;
    await r.alerts.sync(force: true);
    expect(e.scheduled.length, sent);

    // A new lead time moves every alert in place.
    await r.app.setAlertPref(AlertPrefs.keyLead, 15);
    await eventually('lead moved', () => e.scheduled.length == sent * 2);
    expect(e.cancelled, isEmpty);
    expect(e.pendingById.values.toSet(), {for (final a in r.alerts.upcoming) a.payload});
    expect(r.alerts.upcoming.first.body, startsWith('Starts in 15 min'));

    // Old alerts go; the test alert and a snooze still worth it stay; a
    // snooze for something already done goes.
    final today = r.today.todayKey;
    PlannedAlert snoozeFor(String day) => PlannedAlert(
          id: 0,
          key: 'a:$gym:$day',
          kind: AlertKind.activity,
          at: r.clock.now,
          title: 'Gym',
          body: '',
          channel: AlertChannel.activities,
          activityId: gym,
          day: day,
        ).snoozed(r.clock.now);
    final doneSnooze = snoozeFor(today);
    final laterSnooze = snoozeFor('2099-01-01');
    e.pendingById
      ..[4242] = '{}'
      ..[AlertIds.test] = null
      ..[doneSnooze.id] = doneSnooze.payload
      ..[laterSnooze.id] = laterSnooze.payload;
    await ScheduleRepository(r.app.db).setOutcome(gym, today, status: OccurrenceStatus.done);
    await eventually('done snooze gone', () => !e.pendingById.containsKey(doneSnooze.id));
    await r.alerts.sync(force: true);
    expect(e.pendingById.containsKey(4242), isFalse);
    expect(e.pendingById.containsKey(AlertIds.test), isTrue);
    expect(e.pendingById.containsKey(laterSnooze.id), isTrue);
    expect(r.alerts.upcoming.where((a) => a.day == today), isEmpty);

    // An activity can turn its alert off.
    await r.today.updateActivity(gym, const ActivitiesCompanion(alertBefore: Value(-1)));
    await eventually('plan empty', () => r.alerts.upcoming.isEmpty);
    await eventually('two left', () => e.pendingById.keys.toSet().containsAll({AlertIds.test, laterSnooze.id}) &&
        e.pendingById.length == 2);

    // Alerts off: snoozes go too.
    await r.app.setAlertPref(AlertPrefs.keyOn, false);
    await eventually('alerts off', () => e.pendingById.keys.toList().join() == '${AlertIds.test}');
  });

  test('alerts scheduled by the first version move to the new channels', () async {
    final r = await Rig.open();
    addTearDown(r.close);
    await r.addSoon('Gym');
    await r.alerts.start();
    final e = r.engine;
    await eventually('scheduled', () => e.pendingById.isNotEmpty && e.pendingById.length == r.alerts.upcoming.length);

    // A copy from 1.0: the same alert, without the channel it rings on.
    final a = r.alerts.upcoming.first;
    final old = jsonEncode((jsonDecode(a.payload) as Map<String, dynamic>)..remove('ch'));
    e.pendingById[a.id] = old;
    final sent = e.scheduled.length;
    await r.alerts.sync(force: true);
    expect(e.pendingById[a.id], a.payload);
    expect(e.scheduled.length, sent + 1, reason: 'only that one is scheduled again');
  });

  test('erasing everything takes every alert away, planned or showing', () async {
    final r = await Rig.open();
    addTearDown(r.close);
    await r.addSoon('Gym');
    await r.alerts.start();
    await eventually('scheduled', () => r.engine.pendingById.isNotEmpty && r.engine.pendingById.length == r.alerts.upcoming.length);
    await r.alerts.sendTest();
    expect(r.engine.shown, hasLength(1));
    await eraseAllData(r.app.db);
    await eventually('all gone', () => r.engine.pendingById.isEmpty && r.engine.shown.isEmpty);
    expect(r.alerts.upcoming, isEmpty);
  });

  test('a button tapped while the app is closed plans the alerts again, and leaves the timers be', () async {
    final dir = await Directory.systemTemp.createTemp('ojas_alerts');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/ojas.sqlite');
    final r = await Rig.open(database: OjasDatabase(NativeDatabase(file)));
    final gym = await r.addSoon('Gym');
    await r.alerts.start();
    await eventually('planned', () => r.alerts.upcoming.any((a) => a.activityId == gym) && r.engine.pendingById.length == r.alerts.upcoming.length);
    final alert = r.alerts.upcoming.firstWhere((a) => a.activityId == gym);
    final e = r.engine
      // Snoozed once already, and a rest timer only the app knows about.
      ..pendingById[AlertIds.snooze(alert.key)] = alert.payload
      ..pendingById[AlertIds.restEnd] = 'rest';
    final asks = e.asks;
    await r.close();

    // Done on the widget with the app gone, before it ever asked to notify.
    final db = OjasDatabase(NativeDatabase(file));
    await (db.delete(db.appSettings)..where((s) => s.key.equals(AlertPrefs.keyAsked))).go();
    await runWidgetAction(db, DoneAction(gym, alert.day!), DateTime.now());
    await refreshWidgetFrom(db, DateTime.now(), save: (snapshot, at) async {}, alerts: e);

    expect(e.pendingById.keys.where((id) => id == alert.id || id == AlertIds.snooze(alert.key)), isEmpty,
        reason: 'a done activity rings no more, snoozed or not');
    expect(e.pendingById, contains(AlertIds.restEnd), reason: 'the open app sounds its own timers');
    expect(e.asks, asks, reason: 'no screen to ask from');
  });

  test('a timer alert waits while its own screen sounds the timer', () async {
    final r = await Rig.open();
    addTearDown(r.close);
    await r.alerts.start();
    bool restPlanned() => r.alerts.upcoming.any((a) => a.kind == AlertKind.restEnd);
    r.training.startRest(90);
    await eventually('rest planned', restPlanned);
    r.alerts.timerScreenShown();
    await eventually('rest left to the screen', () => !restPlanned());
    r.alerts.timerScreenHidden();
    await eventually('rest planned again', restPlanned);
    r.training.skipRest();
    await eventually('rest skipped', () => !restPlanned());
  });

  testWidgets('the alerts screen shows what is coming and saves changes', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676); // Galaxy S24 Ultra at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    late Rig r;
    await tester.runAsync(() async {
      r = await Rig.open();
      await r.addSoon('Evening walk', minutesAhead: 120);
      await r.alerts.start();
      await eventually('screen planned', () => r.alerts.upcoming.isNotEmpty);
    });
    await tester.pumpWidget(r.wrap(const AlertsScreen()));
    await settle(tester);

    expect(find.text('NEXT ALERT'), findsOneWidget);
    expect(find.text('Evening walk'), findsWidgets);
    expect(find.textContaining('5 min before each planned activity'), findsOneWidget);

    // Water check-ins back on, from their row's switch.
    final waterRow = find.ancestor(of: find.text('Water'), matching: find.byType(InkWell)).first;
    await tester.tap(find.descendant(of: waterRow, matching: find.byType(Switch)));
    await waitFor(tester, () => r.app.settings.alerts.water);

    // A new lead time from the Activities options (its sound has a row too).
    await tester.tap(find.text('Activities').first);
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('15 min')));
    await waitFor(tester, () => r.app.settings.alerts.leadMin == 15);
    await settle(tester);
    expect(find.textContaining('15 min before each planned activity'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('In 10 s'), 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('In 10 s'));
    await settle(tester);
    await tester.tap(find.text('Test'));
    await settle(tester);
    expect(r.engine.shown.single.kind, AlertKind.test);
    expect(r.engine.shown.single.channel, AlertChannel.activities);

    // In 10 s schedules the same alert, so the phone can be locked first.
    await tester.tap(find.text('In 10 s'));
    await settle(tester);
    expect(r.engine.scheduled, contains('test'));
    expect(tester.takeException(), isNull);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(r.close);
  });

  testWidgets('the sound check names what keeps alerts silent and opens the fix', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    late Rig r;
    await tester.runAsync(() async {
      r = await Rig.open();
      // Quiet hours around now, so the card says so too.
      final now = r.nowMin;
      await r.app.setQuietHours((now + 1380) % 1440, (now + 60) % 1440);
      r.engine.sound = const SoundCheck(ringer: Ringer.vibrate, doNotDisturb: true, muted: [AlertChannel.water]);
      await r.alerts.start();
    });
    await tester.pumpWidget(r.wrap(const AlertsScreen()));
    await settle(tester);

    expect(find.text('Your phone is on vibrate'), findsOneWidget);
    expect(find.text('Do not disturb is on'), findsOneWidget);
    expect(find.text('Water is muted'), findsOneWidget);
    expect(find.textContaining('Quiet hours until'), findsOneWidget);

    await tester.tap(find.text('Fix'));
    await tester.tap(find.text('Settings'));
    await settle(tester);
    expect(r.engine.opened, ['channel:water', 'dnd']);

    // All clear: the card goes away.
    await tester.runAsync(() async {
      r.engine.sound = const SoundCheck(ringer: Ringer.normal);
      await r.app.setAlertPref(AlertPrefs.keyQuietOn, false);
      await r.alerts.refreshAccess();
    });
    await settle(tester);
    expect(find.text('Do not disturb is on'), findsNothing);
    expect(find.textContaining('Quiet hours until'), findsNothing);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(r.close);
  });

  testWidgets('each kind of alert picks its own sound, heard as it is picked', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    late Rig r;
    await tester.runAsync(() async {
      r = await Rig.open();
      await r.alerts.start();
    });
    await tester.pumpWidget(r.wrap(const AlertsScreen()));
    await settle(tester);

    // Each kind shows its sound; Water's opens the choices.
    await tester.scrollUntilVisible(find.text('Water drop'), 300, scrollable: find.byType(Scrollable).first);
    await settle(tester);
    for (final tone in ['Chime', 'Marimba', 'Bell', 'Pulse']) {
      expect(find.text(tone), findsOneWidget, reason: tone);
    }
    await tester.tap(find.text('Water drop'));
    await settle(tester);
    expect(find.text('Water sound'), findsOneWidget);
    final sheet = find.byType(BottomSheet);

    // Tapping a sound picks it and plays it.
    await tester.tap(find.descendant(of: sheet, matching: find.text('Bell')));
    await waitFor(tester, () => r.app.settings.alerts.toneFor(AlertChannel.water) == AlertTone.bell);
    await settle(tester);
    expect(r.engine.played, ['water:bell']);

    // Play only plays, and Stop stops.
    await tester.tap(find.byTooltip('Play Spark'));
    await settle(tester);
    expect(r.engine.played.last, 'water:spark');
    expect(r.app.settings.alerts.toneFor(AlertChannel.water), AlertTone.bell);
    final stopsBefore = r.engine.stops;
    await tester.tap(find.byTooltip('Stop Spark'));
    await settle(tester);
    expect(r.engine.stops, stopsBefore + 1);
    expect(find.byTooltip('Play Spark'), findsOneWidget);

    // Once a sound has played through, its button can play it again.
    await tester.tap(find.byTooltip('Play Spark'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byTooltip('Stop Spark'), findsOneWidget);
    await tester.pump(Duration(milliseconds: AlertTone.spark.ms));
    expect(find.byTooltip('Play Spark'), findsOneWidget);

    // A buzz lasts as long as its kind's pattern.
    await tester.tap(find.byTooltip('Play Vibrate only'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(r.engine.played.last, 'water:vibrate');
    expect(find.byTooltip('Stop Vibrate only'), findsOneWidget);
    await tester.pump(Duration(milliseconds: AlertChannel.water.buzzMs));
    expect(find.byTooltip('Play Vibrate only'), findsOneWidget);

    // On silent, it says why nothing is heard, or felt; where it can't
    // play, why not.
    r.engine.play = TonePlay.muted;
    await tester.tap(find.byTooltip('Play Marimba'));
    await settle(tester);
    expect(find.textContaining('your phone is on silent or vibrate'), findsOneWidget);
    await tester.tap(find.byTooltip('Play Vibrate only'));
    await settle(tester);
    expect(find.text('It won’t buzz right now: your phone is on silent, or Do not disturb is on.'), findsOneWidget);
    expect(find.byTooltip('Play Vibrate only'), findsOneWidget);
    r.engine.play = TonePlay.unavailable;
    await tester.tap(find.byTooltip('Play Rise'));
    await settle(tester);
    expect(find.textContaining('This sound couldn’t play'), findsOneWidget);
    expect(find.byTooltip('Play Rise'), findsOneWidget);
    r.engine.play = TonePlay.playing;

    // One sound for every kind, with Undo, even after a second tap.
    bool all(AlertTone tone) =>
        AlertChannel.values.where((c) => c.tunable).every((c) => r.app.settings.alerts.toneFor(c) == tone);
    final undo = find.descendant(of: sheet, matching: find.text('Undo'));
    final semantics = tester.ensureSemantics();
    await tester.tap(find.text('Use Bell for all'));
    await waitFor(tester, () => all(AlertTone.bell));
    await settle(tester);
    expect(find.textContaining('Every kind of alert now rings with Bell'), findsOneWidget);
    // The note is read out on its own, not with the sheet's title.
    final note = tester.getSemantics(find
        .ancestor(
          of: find.textContaining('now rings with Bell'),
          matching: find.byWidgetPredicate((w) => w is Semantics && (w.properties.liveRegion ?? false)),
        )
        .first);
    expect(note.flagsCollection.isLiveRegion, isTrue);
    expect(note.label, contains('now rings with Bell'));
    expect(note.label, isNot(contains('Water sound')));
    semantics.dispose();
    await tester.tap(find.text('Use Bell for all'));
    await settle(tester);
    await tester.tap(undo);
    // Each kind is back to the sound it had: Water's Bell, the rest their own.
    await waitFor(tester, () => r.app.settings.alerts.toneFor(AlertChannel.activities) == AlertTone.chime);
    await settle(tester);
    expect([for (final c in AlertChannel.values) r.app.settings.alerts.toneFor(c)],
        [AlertTone.chime, AlertTone.bell, AlertTone.marimba, AlertTone.bell, AlertTone.pulse, null]);
    expect(find.textContaining('own sound again'), findsOneWidget);

    // A sound picked after "Use for all" isn't taken back by its Undo.
    await tester.tap(find.text('Use Bell for all'));
    await waitFor(tester, () => all(AlertTone.bell));
    await settle(tester);
    expect(undo, findsOneWidget);
    await tester.tap(find.descendant(of: sheet, matching: find.text('Spark')));
    await waitFor(tester, () => r.app.settings.alerts.toneFor(AlertChannel.water) == AlertTone.spark);
    await settle(tester);
    expect(undo, findsNothing);

    // Every kind on the same sound already: nothing to change or undo.
    await tester.tap(find.text('Use Spark for all'));
    await waitFor(tester, () => all(AlertTone.spark));
    await settle(tester);
    await tester.tap(find.descendant(of: sheet, matching: find.text('Spark')));
    await settle(tester);
    await tester.tap(find.text('Use Spark for all'));
    await settle(tester);
    expect(find.text('Every kind of alert already rings with Spark.'), findsOneWidget);
    expect(undo, findsNothing);
    await tester.tap(find.descendant(of: sheet, matching: find.text('Bell')));
    await waitFor(tester, () => r.app.settings.alerts.toneFor(AlertChannel.water) == AlertTone.bell);
    await settle(tester);
    await tester.tap(find.text('Use Bell for all'));
    await waitFor(tester, () => all(AlertTone.bell));
    await settle(tester);
    expect(tester.takeException(), isNull);

    // Closing stops the sound.
    final stops = r.engine.stops;
    await tester.tapAt(const Offset(200, 30));
    await settle(tester);
    expect(find.text('Water sound'), findsNothing);
    expect(r.engine.stops, greaterThan(stops));
    expect(find.text('Bell'), findsNWidgets(5));

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(r.close);
  });

  testWidgets('the sound choices fit a small phone with the largest text', (tester) async {
    tester.view.physicalSize = const Size(960, 1704);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    late Rig r;
    await tester.runAsync(() async {
      r = await Rig.open();
      await r.alerts.start();
    });
    await tester.pumpWidget(r.wrap(const AlertsScreen()));
    await settle(tester);
    final pulse = find.text('Pulse').hitTestable();
    for (var i = 0; i < 40 && pulse.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await settle(tester);
    await tester.tap(pulse);
    await settle(tester);
    expect(find.text('Timers sound'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Everything in it can be reached, down to Use for all.
    final list = find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first;
    final useForAll = find.text('Use Pulse for all').hitTestable();
    for (var i = 0; i < 20 && useForAll.evaluate().isEmpty; i++) {
      await tester.drag(list, const Offset(0, -120));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await settle(tester);
    expect(useForAll, findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(r.close);
  });

  testWidgets('timers ring at the alarm volume and buzz their own longer pattern', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    late Rig r;
    await tester.runAsync(() async {
      r = await Rig.open();
      await r.alerts.start();
    });
    await tester.pumpWidget(r.wrap(const AlertsScreen()));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Pulse'), 300, scrollable: find.byType(Scrollable).first);
    await settle(tester);
    await tester.tap(find.text('Pulse'));
    await settle(tester);
    expect(find.text('Timers sound'), findsOneWidget);

    r.engine.play = TonePlay.muted;
    await tester.tap(find.byTooltip('Play Bell'));
    await settle(tester);
    expect(find.text('Nothing will be heard right now: the alarm volume is off, or Do not disturb lets nothing through.'),
        findsOneWidget);
    await tester.tap(find.byTooltip('Play Vibrate only'));
    await settle(tester);
    expect(
        find.text(
            'It won’t buzz right now: your phone is on silent, or Do not disturb is set to alarms only or total silence.'),
        findsOneWidget);
    r.engine.play = TonePlay.unavailable;
    await tester.tap(find.byTooltip('Play Vibrate only'));
    await settle(tester);
    expect(find.text('This phone can’t buzz.'), findsOneWidget);
    await tester.tap(find.byTooltip('Play Rise'));
    await settle(tester);
    expect(find.text('This sound couldn’t play. Try again in a moment.'), findsOneWidget);

    // The timers' buzz is longer than a check-in's.
    r.engine.play = TonePlay.playing;
    await tester.tap(find.byTooltip('Play Vibrate only'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(r.engine.played.last, 'timers:vibrate');
    await tester.pump(Duration(milliseconds: AlertTone.vibrate.ms + 100));
    expect(find.byTooltip('Stop Vibrate only'), findsOneWidget);
    await tester.pump(Duration(milliseconds: AlertChannel.timers.buzzMs - AlertTone.vibrate.ms));
    expect(find.byTooltip('Play Vibrate only'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tapAt(const Offset(200, 30));
    await settle(tester);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(r.close);
  });

  testWidgets('in the browser preview, it says what only the phone can do', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    late Rig r;
    await tester.runAsync(() async {
      r = await Rig.open();
      r.engine.supported = false;
      await r.alerts.start();
    });
    await tester.pumpWidget(r.wrap(const AlertsScreen()));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Water drop'), 300, scrollable: find.byType(Scrollable).first);
    await settle(tester);
    await tester.tap(find.text('Water drop'));
    await settle(tester);

    r.engine.play = TonePlay.unavailable;
    await tester.tap(find.byTooltip('Play Spark'));
    await settle(tester);
    expect(find.text('This sound couldn’t play here.'), findsOneWidget);
    await tester.tap(find.byTooltip('Play Vibrate only'));
    await settle(tester);
    expect(find.text('Vibrate only buzzes on the phone, with no sound.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tapAt(const Offset(200, 30));
    await settle(tester);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(r.close);
  });

  test('a snoozed alert moves to a new sound even with nothing of its kind planned', () async {
    final r = await Rig.open();
    addTearDown(r.close);
    await r.alerts.start();
    final e = r.engine;
    await eventually('channels made', () => e.tonesUsed.isNotEmpty);
    expect(r.alerts.upcoming, isEmpty);

    final snooze = PlannedAlert(
      id: 0,
      key: 'a:walk:2099-01-01',
      kind: AlertKind.activity,
      at: r.clock.now,
      title: 'Walk',
      body: '',
      channel: AlertChannel.activities,
      activityId: 'walk',
      day: '2099-01-01',
    ).snoozed(r.clock.now);
    e.pendingById[snooze.id] = snooze.payload;
    await r.alerts.sync(force: true);

    // Only the sound changes; the plan stays empty.
    await r.app.setAlertPref('${AlertPrefs.keyTone}activities', AlertTone.rise.name);
    await eventually('moved', () => PlannedAlert.fromPayload(snooze.id, e.pendingById[snooze.id])?.sound == AlertTone.rise);
    expect(r.alerts.upcoming, isEmpty);
  });

  test('an old channel with an alert still showing is taken away on a later pass', () async {
    final r = await Rig.open();
    addTearDown(r.close);
    await r.alerts.start();
    final e = r.engine;
    await eventually('channels made', () => e.tonesUsed.isNotEmpty);

    e.tidy = false;
    final before = e.tonesUsed.length;
    await r.app.setAlertPref('${AlertPrefs.keyTone}water', AlertTone.spark.name);
    // Made before the alerts move, and tried again once they have.
    await eventually('new channels', () => e.tonesUsed.length == before + 2);
    // The same sounds, but an old channel is still in use: each pass tries again.
    await r.alerts.sync();
    expect(e.tonesUsed, hasLength(before + 3));
    e.tidy = true;
    await r.alerts.sync();
    expect(e.tonesUsed, hasLength(before + 4));
    // All tidy: nothing more to do.
    await r.alerts.sync(force: true);
    expect(e.tonesUsed, hasLength(before + 4));
  });

  test('each kind and sound has a channel of its own, none of them an old one', () {
    expect(AlertChannel.activities.idFor(AlertTone.bell), 'ojas_activities_3_bell');
    expect(AlertChannel.water.idFor(null), 'ojas_water_3_drop');
    expect(AlertChannel.quiet.idFor(AlertTone.chime), 'ojas_quiet_3');
    final ids = {
      for (final c in AlertChannel.values)
        for (final t in AlertTone.values) c.idFor(t),
    };
    expect(ids, hasLength(5 * AlertTone.values.length + 1));
    expect(ids.intersection(AlertChannel.oldIds.toSet()), isEmpty);
    expect(AlertChannel.oldIds, containsAll(['activities', 'nudges', 'ojas_nudges_2', 'ojas_quiet_2']));
  });

  test('picking a sound makes its channel and moves the alerts onto it, snoozed ones too', () async {
    final r = await Rig.open();
    addTearDown(r.close);
    // Whatever the time of day, the gym is not in quiet hours.
    await r.app.setAlertPref(AlertPrefs.keyQuietOn, false);
    await r.addSoon('Gym');
    await r.alerts.start();
    final e = r.engine;
    await eventually('scheduled', () => r.alerts.upcoming.isNotEmpty && e.pendingById.length == r.alerts.upcoming.length);
    expect(e.tonesUsed.single, {
      AlertChannel.activities: AlertTone.chime,
      AlertChannel.water: AlertTone.drop,
      AlertChannel.protein: AlertTone.marimba,
      AlertChannel.study: AlertTone.bell,
      AlertChannel.timers: AlertTone.pulse,
    });

    // Snoozed while Chime was the sound.
    final snooze = PlannedAlert(
      id: 0,
      key: 'a:walk:2099-01-01',
      kind: AlertKind.activity,
      at: r.clock.now,
      title: 'Walk',
      body: '',
      channel: AlertChannel.activities,
      activityId: 'walk',
      day: '2099-01-01',
    ).snoozed(r.clock.now);
    e.pendingById[snooze.id] = snooze.payload;
    await r.alerts.sync(force: true);
    expect(e.tonesUsed, hasLength(1), reason: 'the same sounds: no channels made again');
    expect(e.pendingById[snooze.id], snooze.payload);

    await r.app.setAlertPref('${AlertPrefs.keyTone}activities', AlertTone.bell.name);
    await eventually('channels made', () => e.tonesUsed.length == 2);
    expect(e.tonesUsed.last[AlertChannel.activities], AlertTone.bell);
    expect(e.tonesUsed.last[AlertChannel.water], AlertTone.drop);
    await eventually('moved', () => PlannedAlert.fromPayload(snooze.id, e.pendingById[snooze.id])?.sound == AlertTone.bell);
    final moved = PlannedAlert.fromPayload(snooze.id, e.pendingById[snooze.id])!;
    // Payloads keep times to the millisecond.
    expect((moved.at.millisecondsSinceEpoch, moved.channelId), (snooze.at.millisecondsSinceEpoch, 'ojas_activities_3_bell'));
    final gym = r.alerts.upcoming.firstWhere((a) => a.title == 'Gym');
    expect(gym.channelId, 'ojas_activities_3_bell');
    expect(e.pendingById[gym.id], gym.payload);
  });

  testWidgets('Remind me adds a one-off that alerts on time, and activities pick their alert', (tester) async {
    tester.view.physicalSize = const Size(1236, 2676);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    late Rig r;
    await tester.runAsync(() async => r = await Rig.open());
    await tester.pumpWidget(r.wrap(Scaffold(
      body: Builder(
        builder: (context) => Column(
          children: [
            TextButton(onPressed: () => showReminderSheet(context), child: const Text('remind')),
            TextButton(onPressed: () => showActivityEditor(context), child: const Text('new')),
          ],
        ),
      ),
    )));

    await tester.tap(find.text('remind'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Call home');
    await tester.tap(find.text('In 1 hour'));
    await settle(tester);
    final now = r.clock.now;
    await tester.tap(find.text('Set reminder'));
    await waitFor(tester, () => r.today.activities.isNotEmpty);
    final a = r.today.activities.single;
    expect((a.title, a.repeat, a.alertBefore, a.durationMin, a.iconKey), ('Call home', RepeatKind.once, 0, 5, 'call'));
    final at = parseDateKey(a.onceDay!).add(Duration(minutes: a.startMin));
    expect(at.difference(now).inMinutes, inInclusiveRange(59, 60));
    await settle(tester);

    // A new activity: its own alert time.
    await tester.tap(find.text('new'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Gym');
    // What the title brings in first: its type, and a note that it overlaps
    // the reminder, taller or shorter by the hour (late in the evening it
    // has no other time to offer). Both move the alert choices down.
    await settle(tester);
    final thirty = find.text('30 min');
    await tester.scrollUntilVisible(thirty, 200,
        scrollable: find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first);
    await settle(tester);
    expect(find.text('Usual · 5 min'), findsOneWidget);
    await tester.tap(thirty);
    await settle(tester);
    expect(find.textContaining(', 30 min before.'), findsOneWidget);
    await tester.tap(find.text('Add to plan'));
    await waitFor(tester, () => r.today.activities.length == 2);
    expect(r.today.activities.firstWhere((x) => x.title == 'Gym').alertBefore, 30);
    expect(tester.takeException(), isNull);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(r.close);
  });

  test('alerts from another feature are planned with the rest and follow its changes', () async {
    final r = await Rig.open();
    addTearDown(r.close);
    final source = ValueNotifier<List<String>>(['iv:r1:eve']);
    final service = AlertService(
      app: r.app,
      today: r.today,
      clock: r.clock,
      engine: r.engine,
      debounce: Duration.zero,
      sources: [
        AlertSource(source, (now, settings) => [
              for (final (i, key) in source.value.indexed)
                PlannedAlert(
                  id: AlertIds.planned(key),
                  key: key,
                  kind: AlertKind.interview,
                  at: now.add(Duration(hours: 2 + i)),
                  title: 'Technical round',
                  body: 'In an hour',
                  channel: AlertChannel.activities,
                ),
            ]),
      ],
    );
    addTearDown(service.dispose);
    await service.start();
    await eventually('planned', () => service.upcoming.any((a) => a.key == 'iv:r1:eve'));
    await eventually('scheduled', () => r.engine.pendingById.containsKey(AlertIds.planned('iv:r1:eve')));

    source.value = ['iv:r1:eve', 'iv:r1:hour'];
    await eventually('planned again', () => service.upcoming.where((a) => a.kind == AlertKind.interview).length == 2);
    source.value = [];
    await eventually('cancelled', () => !r.engine.pendingById.containsKey(AlertIds.planned('iv:r1:eve')));
  });

  test('a snoozed alert from another feature goes once its source says it is stale', () async {
    final r = await Rig.open();
    addTearDown(r.close);
    final reviewed = ValueNotifier<Set<String>>({});
    final service = AlertService(
      app: r.app,
      today: r.today,
      clock: r.clock,
      engine: r.engine,
      debounce: Duration.zero,
      sources: [
        AlertSource(
          reviewed,
          (now, settings) => const [],
          stale: (a) => a.kind == AlertKind.review && a.day != null && reviewed.value.contains(a.day),
        ),
      ],
    );
    addTearDown(service.dispose);
    await service.start();
    PlannedAlert snoozeFor(String week) => PlannedAlert(
          id: 0,
          key: 'v:$week',
          kind: AlertKind.review,
          at: r.clock.now,
          title: 'Your week in review',
          body: '',
          channel: AlertChannel.activities,
          day: week,
        ).snoozed(r.clock.now);
    final thisWeek = snoozeFor('2026-12-21');
    final lastWeek = snoozeFor('2026-12-14');
    r.engine.pendingById
      ..[thisWeek.id] = thisWeek.payload
      ..[lastWeek.id] = lastWeek.payload;
    await service.sync(force: true);
    expect(r.engine.pendingById.keys, containsAll([thisWeek.id, lastWeek.id]));

    // That week is reviewed: its snoozed reminder goes, the other stays.
    reviewed.value = {'2026-12-21'};
    await eventually('reviewed week\'s snooze gone', () => !r.engine.pendingById.containsKey(thisWeek.id));
    expect(r.engine.pendingById.containsKey(lastWeek.id), isTrue);
  });
}
