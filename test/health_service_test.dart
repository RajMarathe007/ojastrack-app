import 'dart:async' show Completer;
import 'dart:ui' show AppLifecycleState;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/body_types.dart';
import 'package:ojastrack/domain/health_stats.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/features/health/health_repository.dart';
import 'package:ojastrack/features/health/health_service.dart';
import 'package:ojastrack/features/health/health_source.dart';

import 'support/health_rig.dart';

DateTime at(DateTime day, int hour, [int minute = 0]) => DateTime(day.year, day.month, day.day, hour, minute);

/// Waits for work that nothing can be listened to for.
Future<void> eventually(String what, bool Function() test) async {
  for (var i = 0; i < 150 && !test(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(test(), isTrue, reason: what);
}

/// Health Connect that holds the weigh-ins back, and so the end of a read,
/// until [gate] completes.
class SlowHealthSource extends FakeHealthSource {
  final gate = Completer<void>();

  @override
  Future<List<WeightReading>> weights(DateTime start, DateTime end) async {
    await gate.future;
    return super.weights(start, end);
  }
}

/// Tells the app it went away or came back, as Android does.
Future<void> lifecycle(AppLifecycleState state) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.lifecycle.name,
      SystemChannels.lifecycle.codec.encodeMessage(state.toString()),
      (_) {},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late FakeHealthSource source;
  late HealthRig r;

  /// The app at noon today, with Samsung Health not connected yet.
  Future<void> openRig({bool on = false}) async {
    source = FakeHealthSource();
    r = await HealthRig.open(source: source, on: on);
    addTearDown(r.close);
    r.clock.previewAt(12 * 60);
  }

  test('connecting asks Health Connect once, reads 30 days and turns on', () async {
    await openRig();
    final today = r.daysAgo(0), yesterday = r.daysAgo(1);
    source.stepsByDay[dateKey(today)] = 5200;
    source.stepsByDay[dateKey(yesterday)] = 9100;
    expect(r.health.on, isFalse);

    expect(await r.health.connect(), HealthConnectResult.connected);
    expect(source.requests, 1);
    expect(r.health.on, isTrue);
    expect(r.health.access, HealthAccess.everything);
    expect(r.health.error, isNull);
    expect(source.stepReads, hasLength(30));
    await until(r.app, () => r.app.settings.flag(HealthKeys.on) && r.app.settings.raw[HealthKeys.lastRead] != null);
    await until(r.health, () => r.health.rows.length == 2);
    expect(r.health.dayOn(today)!.steps, 5200);
    expect(r.health.dayOn(yesterday)!.steps, 9100);
    expect(r.health.lastRead, isNotNull);
  });

  test('each Health Connect screen goes through the guard app lock gives it', () async {
    await openRig();
    var guarded = 0;
    r.health.suspend = <T>(Future<T> launch) {
      guarded++;
      return launch;
    };
    expect(await r.health.connect(), HealthConnectResult.connected);
    expect(guarded, source.requests);
  });

  test('without Health Connect, or with nothing allowed, it stays off and reads nothing', () async {
    await openRig();
    source.available = HealthAvailability.needsInstall;
    expect(await r.health.connect(), HealthConnectResult.needsInstall);
    source.available = HealthAvailability.unsupported;
    expect(await r.health.connect(), HealthConnectResult.unsupported);
    source
      ..available = HealthAvailability.ready
      ..grants = HealthAccess.none;
    expect(await r.health.connect(), HealthConnectResult.denied);
    expect(source.requests, 1);
    expect(r.health.on, isFalse);
    expect(r.app.settings.flag(HealthKeys.on), isFalse);
    expect(source.reads, 0);
  });

  test('steps are read a local day at a time, midnight to midnight, and today up to now', () async {
    await openRig();
    await r.health.connect();
    final reads = source.stepReads;
    expect(reads, hasLength(30));
    for (final (i, (start, end)) in reads.indexed) {
      expect(start, r.daysAgo(29 - i));
      if (i < reads.length - 1) expect(end, r.daysAgo(28 - i));
    }
    final today = reads.last.$2;
    expect(today.isAfter(at(r.daysAgo(0), 11, 59)) && !today.isAfter(r.clock.now), isTrue,
        reason: 'today ends now, not at midnight');
  });

  test('last night belongs to today, read across midnight with when it started and ended', () async {
    await openRig();
    final today = r.daysAgo(0), yesterday = r.daysAgo(1);
    source.sessions.addAll([
      SleepSession(start: at(yesterday, 23, 10), end: at(today, 6, 50), asleepMin: 412, id: 'last night'),
      SleepSession(start: at(r.daysAgo(2), 22, 40), end: at(yesterday, 6, 5), asleepMin: 430, id: 'the night before'),
      SleepSession(start: at(yesterday, 14), end: at(yesterday, 14, 40), asleepMin: 35, id: 'nap'),
    ]);
    await r.health.connect();
    await until(r.health, () => r.health.dayOn(today)?.sleepMin != null);
    final night = r.health.dayOn(today)!;
    expect(night.sleepMin, 412);
    expect(night.sleepStart, at(yesterday, 23, 10));
    expect(night.sleepEnd, at(today, 6, 50));
    expect(r.health.dayOn(yesterday)!.sleepMin, 430, reason: 'the nap doesn’t replace the night');
  });

  test('weigh-ins come in once, and a weigh-in you typed wins its day', () async {
    await openRig();
    final today = r.daysAgo(0), yesterday = r.daysAgo(1), before = r.daysAgo(2);
    await r.db.into(r.db.bodyLogs).insert(BodyLogsCompanion.insert(
          day: dateKey(today),
          loggedAt: at(today, 8),
          weightKg: 71.5,
        ));
    source.readings.addAll([
      WeightReading(at: at(before, 7, 2), kg: 72.46, id: 'w0'),
      WeightReading(at: at(yesterday, 7, 10), kg: 72.34, id: 'w1'),
      WeightReading(at: at(today, 7, 5), kg: 72.0, id: 'w2'), // the day you typed one in
    ]);
    await r.health.connect();
    var logs = await r.bodyLogs();
    expect([for (final l in logs) (l.day, l.weightKg, l.source, l.externalId)], [
      (dateKey(before), 72.5, BodySource.health, 'w0'),
      (dateKey(yesterday), 72.3, BodySource.health, 'w1'),
      (dateKey(today), 71.5, BodySource.manual, null),
    ]);

    // Read again, and again after deleting one: nothing comes in twice and
    // nothing deleted comes back.
    await r.health.sync(force: true);
    await (r.db.update(r.db.bodyLogs)..where((b) => b.externalId.equals('w0')))
        .write(BodyLogsCompanion(deletedAt: Value(DateTime.now())));
    await r.health.sync(force: true);
    expect(source.reads, 3);
    logs = await r.bodyLogs();
    expect(logs, hasLength(3));
    expect([for (final l in logs) if (l.deletedAt == null) l.externalId], ['w1', null]);
    expect(logs.last.weightKg, 71.5, reason: 'the typed weigh-in is never changed');
  });

  test('the same reading is one weigh-in on every phone, however often it comes', () async {
    final one = OjasDatabase(NativeDatabase.memory());
    final two = OjasDatabase(NativeDatabase.memory());
    final three = OjasDatabase(NativeDatabase.memory());
    addTearDown(one.close);
    addTearDown(two.close);
    addTearDown(three.close);
    final at = DateTime(2026, 12, 20, 7, 4, 31);
    // Health Connect gives a reading its own id on each phone, and may
    // hand the same one over twice.
    expect(
      await HealthRepository(one).importWeights([
        WeightReading(at: at, kg: 72.34, id: 'phone-1'),
        WeightReading(at: at, kg: 72.31, id: 'phone-1-again'),
      ]),
      1,
    );
    expect(await HealthRepository(two).importWeights([WeightReading(at: at, kg: 72.34, id: 'phone-2')]), 1);
    final mine = await one.select(one.bodyLogs).getSingle();
    final theirs = await two.select(two.bodyLogs).getSingle();
    expect(mine.id, theirs.id, reason: 'so sync keeps one');
    expect(mine.id, healthWeighInId(at, 72.3));

    // One saved before under another id doesn't come in again.
    await three.into(three.bodyLogs).insert(BodyLogsCompanion.insert(
          day: '2026-12-20',
          loggedAt: at,
          weightKg: 72.3,
          source: const Value(BodySource.health),
          externalId: const Value('old'),
        ));
    expect(await HealthRepository(three).importWeights([WeightReading(at: at, kg: 72.3, id: 'new')]), 0);
  });

  test('after a restore it reads again, back to where the restored days end', () async {
    await openRig();
    await r.health.connect();
    expect(source.stepReads, hasLength(30));
    // The restored backup's days end 44 days ago.
    await r.db.delete(r.db.healthDays).go();
    await r.db.into(r.db.healthDays).insert(HealthDaysCompanion.insert(
          day: dateKey(r.daysAgo(44)),
          readAt: r.daysAgo(44),
          steps: const Value(6000),
        ));
    await r.health.rereadAfterRestore();
    expect(source.stepReads, hasLength(30 + 46));
    expect(r.health.lastRead, isNotNull);
  });

  test('reads on its own at most every 15 minutes; Read now always reads', () async {
    await openRig();
    await r.health.connect();
    expect(source.reads, 1);

    r.clock.previewAt(12 * 60 + 5);
    await r.health.sync();
    expect(source.reads, 1, reason: '5 minutes after the last read');
    await r.health.sync(force: true);
    expect(source.reads, 2);

    r.clock.previewAt(12 * 60 + 14);
    await r.health.sync();
    expect(source.reads, 2, reason: '9 minutes after Read now');

    r.clock.previewAt(12 * 60 + 21);
    await r.health.sync();
    expect(source.reads, 3);
    expect(source.stepReads, hasLength(30 + 3 + 3), reason: 'later reads go back to 2 days before the last one');
  });

  test('a second Connect while the first is still asking joins it', () async {
    await openRig();
    final results = await Future.wait([r.health.connect(), r.health.connect()]);
    expect(results, everyElement(HealthConnectResult.connected));
    expect(source.requests, 1, reason: 'Health Connect is asked once');
    expect(source.reads, 1);
    expect(await r.health.connect(), HealthConnectResult.connected, reason: 'a later tap asks again');
    expect(source.requests, 2);
  });

  test('coming back to the app reads again, at most every 15 minutes', () async {
    source = FakeHealthSource()..current = HealthAccess.everything;
    r = await HealthRig.open(source: source, on: true);
    addTearDown(r.close);
    r.clock.previewAt(12 * 60);
    await r.health.start();
    await eventually('read on start', () => source.reads == 1);

    Future<void> awayAndBack() async {
      await lifecycle(AppLifecycleState.paused);
      await lifecycle(AppLifecycleState.resumed);
    }

    await lifecycle(AppLifecycleState.resumed);
    r.clock.previewAt(12 * 60 + 10);
    await awayAndBack();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(source.reads, 1, reason: '10 minutes after the last read');

    r.clock.previewAt(12 * 60 + 16);
    await awayAndBack();
    await eventually('read on coming back', () => source.reads == 2);
  });

  test('the day turning reads while the app is on screen, and waits for it to come back while away', () async {
    source = FakeHealthSource()..current = HealthAccess.everything;
    r = await HealthRig.open(source: source, on: true);
    addTearDown(r.close);
    r.clock.previewAt(12 * 60);
    await r.health.start();
    await eventually('read on start', () => source.reads == 1);
    await lifecycle(AppLifecycleState.resumed);
    final today = r.daysAgo(0);
    void midnight() => r.clock.minutes.value = DateTime(today.year, today.month, today.day + 1);

    // Away at midnight: Health Connect wouldn't answer a read in the
    // background, and an empty one would hold back the read on coming back.
    r.clock.previewAt(12 * 60 + 20);
    await lifecycle(AppLifecycleState.paused);
    midnight();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(source.reads, 1, reason: 'nothing is read in the background');
    await lifecycle(AppLifecycleState.resumed);
    await eventually('read on coming back', () => source.reads == 2);

    // On screen at midnight.
    r.clock.previewAt(12 * 60 + 40);
    midnight();
    await eventually('read as the day turns', () => source.reads == 3);
  });

  test('a read asked for during another waits for it, then reads once more', () async {
    await openRig();
    await r.health.connect();
    await Future.wait([
      r.health.sync(force: true),
      r.health.sync(force: true),
      r.health.sync(force: true),
    ]);
    expect(source.reads, 3, reason: 'connect, the first read, and one more for the two that waited');
  });

  test('disconnecting stops reading, keeps what was read and asks nothing more on Today', () async {
    await openRig();
    source.stepsByDay[dateKey(r.daysAgo(1))] = 8800;
    await r.health.connect();
    await until(r.health, () => r.health.rows.isNotEmpty);

    await r.health.disconnect();
    expect(r.health.on, isFalse);
    await until(r.app, () => !r.app.settings.flag(HealthKeys.on) && r.app.settings.flag(HealthKeys.inviteDismissed));
    await r.health.sync(force: true);
    expect(source.reads, 1);
    expect(r.health.dayOn(r.daysAgo(1))!.steps, 8800);
    expect(r.health.showInvite, isFalse);
  });

  test('disconnecting while a read runs keeps nothing that read brings back', () async {
    final slow = SlowHealthSource();
    source = slow;
    r = await HealthRig.open(source: slow);
    addTearDown(r.close);
    r.clock.previewAt(12 * 60);
    slow.stepsByDay[dateKey(r.daysAgo(1))] = 8800;
    slow.readings.add(WeightReading(at: at(r.daysAgo(1), 7), kg: 72, id: 'w'));

    final connecting = r.health.connect();
    await eventually('reading', () => slow.stepReads.length == 30);
    await r.health.disconnect();
    slow.gate.complete();
    await connecting;
    expect(r.health.reading, isFalse);
    expect(await r.db.select(r.db.healthDays).get(), isEmpty);
    expect(await r.bodyLogs(), isEmpty);
    expect(r.health.lastRead, isNull);
  });

  test('a failed read keeps what was read and says what happened', () async {
    await openRig();
    source.stepsByDay[dateKey(r.daysAgo(1))] = 8800;
    await r.health.connect();
    await until(r.health, () => r.health.rows.isNotEmpty);

    source.fail = true;
    await r.health.sync(force: true);
    expect(r.health.error, contains('Couldn’t read'));
    expect(r.health.reading, isFalse);
    expect(r.health.dayOn(r.daysAgo(1))!.steps, 8800);

    source.fail = false;
    await r.health.sync(force: true);
    expect(r.health.error, isNull);

    source.current = HealthAccess.none; // access removed in Health Connect
    await r.health.sync(force: true);
    expect(r.health.error, contains('Reconnect'));
    expect(r.health.access.any, isFalse);
    expect(r.health.rows, isNotEmpty);
  });

  test('access taken away in Health Connect shows as soon as the app looks, and goes once it’s back', () async {
    await openRig();
    await r.health.connect();
    expect(r.health.error, isNull);

    source.current = HealthAccess.none;
    await r.health.refresh();
    expect(r.health.error, HealthService.accessLost);
    expect(source.reads, 1, reason: 'looking reads nothing');

    source.current = HealthAccess.everything;
    await r.health.refresh();
    expect(r.health.error, isNull);
  });

  test('what a later read misses stays from the earlier one, and unchanged days aren’t written again', () async {
    await openRig();
    final today = r.daysAgo(0);
    source.stepsByDay[dateKey(today)] = 3000;
    source.sessions.add(SleepSession(start: at(r.daysAgo(1), 23), end: at(today, 6, 30), asleepMin: 400, id: 's'));
    await r.health.connect();
    await until(r.health, () => r.health.dayOn(today)?.sleepMin == 400);

    source.sessions.clear();
    source.stepsByDay[dateKey(today)] = 4200;
    await r.health.sync(force: true);
    await until(r.health, () => r.health.dayOn(today)?.steps == 4200);
    expect(r.health.dayOn(today)!.sleepMin, 400);

    // Half an hour later nothing has changed: a day written again would
    // carry the new read time, which is stored to the second.
    final before = await r.db.select(r.db.healthDays).getSingle();
    r.clock.previewAt(12 * 60 + 30);
    await r.health.sync(force: true);
    expect(r.health.lastRead!.isAfter(before.readAt), isTrue, reason: 'it did read');
    final after = await r.db.select(r.db.healthDays).getSingle();
    expect(after.readAt, before.readAt);
    expect(after.updatedAt, before.updatedAt);
  });

  test('when on, it checks access and reads by itself as the app starts', () async {
    source = FakeHealthSource()..current = HealthAccess.everything;
    r = await HealthRig.open(source: source, on: true);
    addTearDown(r.close);
    r.clock.previewAt(12 * 60);
    await r.health.start();
    await eventually('read on start', () => source.reads == 1);
    expect(r.health.accessChecked, isTrue);
    expect(source.requests, 0, reason: 'nothing is asked without a tap');
    expect(source.stepReads, hasLength(30), reason: 'never read before: the last 30 days');
  });

  test('goals for steps and sleep, and the sleep goal following your sleep times again', () async {
    await openRig();
    expect(r.health.stepsGoal, 8000);
    expect(r.health.sleepGoalMin, 480, reason: 'the profile’s 10:30 PM to 6:30 AM');
    expect(r.health.sleepGoalFromProfile, isTrue);

    await r.health.setStepsGoal(10500);
    await r.health.setSleepGoal(450);
    await until(r.health, () => r.health.stepsGoal == 10500 && r.health.sleepGoalMin == 450);
    expect(r.health.sleepGoalFromProfile, isFalse);
    expect(r.health.goalOf(HealthMetric.sleep), 450);

    await r.health.setStepsGoal(100);
    await until(r.health, () => r.health.stepsGoal == minStepsGoal);
    await r.health.setSleepGoal(null);
    await until(r.health, () => r.health.sleepGoalFromProfile);
    expect(r.health.sleepGoalMin, 480);
  });

  test('Today invites you to connect where Health Connect is, until you put it away', () async {
    await openRig();
    expect(r.health.showInvite, isFalse, reason: 'not checked yet');
    await r.health.refresh();
    expect(r.health.showInvite, isTrue);
    await r.health.dismissInvite();
    await until(r.health, () => !r.health.showInvite);

    final elsewhere = await HealthRig.open(source: const NoHealthSource());
    addTearDown(elsewhere.close);
    await elsewhere.health.refresh();
    expect(elsewhere.health.availability, HealthAvailability.unsupported);
    expect(elsewhere.health.showInvite, isFalse);
  });

  test('sample data stays in memory, so no backup or sync can carry it to your phone', () async {
    r = await HealthRig.open(source: const DemoHealthSource());
    addTearDown(r.close);
    r.clock.previewAt(12 * 60);
    expect(await r.health.connect(), HealthConnectResult.connected);
    await until(r.health, () => r.health.days.isNotEmpty);
    expect(r.health.repo.inMemory, isTrue);
    final yesterday = r.daysAgo(1);
    expect(r.health.dayOn(yesterday)!.steps, DemoHealthSource.fullDaySteps(yesterday));
    expect(r.health.dayOn(r.daysAgo(0))!.sleepMin, DemoHealthSource.nightBefore(r.daysAgo(0)).asleepMin);
    expect(await r.db.select(r.db.healthDays).get(), isEmpty);
    expect(await r.bodyLogs(), isEmpty, reason: 'sample weigh-ins stay out of the weight log');

    // A later read changes only what changed, still in memory.
    final before = r.health.rows.length;
    await r.health.sync(force: true);
    expect(r.health.rows.length, before);
    expect(await r.db.select(r.db.healthDays).get(), isEmpty);

    // After a restart (a reload of the preview) memory is empty, so it reads
    // again at once rather than waiting out the 15 minutes.
    final again = HealthService(app: r.app, clock: r.clock, source: const DemoHealthSource());
    addTearDown(again.dispose);
    await again.start();
    await until(again, () => again.days.length == before);
    expect(await r.db.select(r.db.healthDays).get(), isEmpty);
  });

  test('the sample data is believable, the same each time, and never from the future', () async {
    const demo = DemoHealthSource();
    final monday = DateTime(2026, 12, 14);
    final steps = (await demo.steps(monday, DateTime(2026, 12, 15)))!;
    expect(steps, DemoHealthSource.fullDaySteps(monday));
    expect(steps, inInclusiveRange(2600, 15800));
    expect(await demo.steps(monday, DateTime(2026, 12, 14, 12)), lessThan(steps));

    final nights = await demo.sleep(DateTime(2026, 12, 1), DateTime(2026, 12, 15, 12));
    expect(nights, hasLength(15));
    for (final n in nights) {
      expect(n.asleepMin, inInclusiveRange(380, 520));
      expect(n.start.hour >= 21 || n.start.hour < 1, isTrue, reason: '${n.start}');
      expect(sleepDayOf(n.end), dayOf(n.end), reason: 'each ends in the morning');
    }
    final early = await demo.sleep(DateTime(2026, 12, 15), DateTime(2026, 12, 15, 4));
    expect(early, isEmpty, reason: 'at 4 AM the night isn’t over');

    final weights = await demo.weights(DateTime(2026, 11, 1), DateTime(2026, 12, 15));
    expect(weights.length, greaterThan(10));
    expect(weights.every((w) => w.kg > 71 && w.kg < 75 && w.id.startsWith('demo-weight-')), isTrue);
    expect((await demo.weights(DateTime(2026, 11, 1), DateTime(2026, 12, 15))).map((w) => w.kg), weights.map((w) => w.kg));
  });
}
