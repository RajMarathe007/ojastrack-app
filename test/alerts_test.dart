import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/data/db/database.dart';
import 'package:ojastrack/domain/alerts.dart';
import 'package:ojastrack/domain/interviews.dart';
import 'package:ojastrack/domain/schedule_types.dart';
import 'package:ojastrack/domain/settings.dart';

import 'schedule_test.dart' show activity, outcome;

// Monday 21 December 2026, 9:00 AM.
final now = DateTime(2026, 12, 21, 9);
final today = DateTime(2026, 12, 21);

KSettings settings(AlertPrefs alerts, {int quietStart = 22 * 60 + 30, int quietEnd = 6 * 60 + 30}) => KSettings(
      pack: KSettings.defaults.pack,
      place: KSettings.defaults.place,
      quietStartMin: quietStart,
      quietEndMin: quietEnd,
      alerts: alerts,
    );

const onlyActivities = AlertPrefs(water: false, protein: false, revision: false, timers: false);
const onlyWater = AlertPrefs(activities: false, protein: false, revision: false, timers: false);
const onlyProtein = AlertPrefs(activities: false, water: false, revision: false, timers: false);
const onlyTimers = AlertPrefs(activities: false, water: false, protein: false, revision: false);

DateTime at(int dayOffset, int minute) => DateTime(2026, 12, 21 + dayOffset, 0, minute);

void main() {
  group('activity alerts', () {
    test('come before each planned activity for the week, skipping what is settled', () {
      final gym = activity(title: 'Gym', category: KCategory.workout, start: 18 * 60, duration: 60);
      final breakfast = activity(title: 'Breakfast', category: KCategory.meal, start: 8 * 60, duration: 20)
          .copyWith(note: const Value('Eggs and oats'));
      final stretch = activity(title: 'Stretch', start: 7 * 60).copyWith(alertBefore: const Value(-1));
      final call = activity(title: 'Call home', start: 12 * 60, repeat: RepeatKind.once, onceDay: '2026-12-21');
      final alerts = planAlerts(AlertInputs(
        now: now,
        settings: settings(onlyActivities),
        activities: [gym, breakfast, stretch, call],
        occurrences: [
          outcome(gym.id, today, OccurrenceStatus.done),
          outcome(call.id, today, OccurrenceStatus.pending, start: 13 * 60),
        ],
      ));

      // Gym is done today: Tuesday to Sunday. Breakfast already passed today.
      final gyms = alerts.where((a) => a.activityId == gym.id).toList();
      expect([for (final a in gyms) a.at], [for (var d = 1; d < 7; d++) at(d, 17 * 60 + 55)]);
      expect(alerts.where((a) => a.activityId == breakfast.id).map((a) => a.at).first, at(1, 7 * 60 + 55));
      expect(alerts.where((a) => a.activityId == stretch.id), isEmpty);

      // Moved to 1 PM today: the alert moves with it.
      final c = alerts.singleWhere((a) => a.activityId == call.id);
      expect(c.at, at(0, 12 * 60 + 55));
      expect(c.title, 'Call home');
      expect(c.body, 'Starts in 5 min · 1:00 PM – 1:30 PM');
      expect(c.day, '2026-12-21');
      expect(c.buttons, [AlertButton.done, AlertButton.snooze]);
      expect(c.channel, AlertChannel.activities);

      final b = alerts.firstWhere((a) => a.activityId == breakfast.id);
      expect(b.body, 'Starts in 5 min · 8:00 AM – 8:20 AM\nEggs and oats');
      expect(b.buttonLabel(AlertButton.snooze), 'Snooze 10 min');

      // Soonest first, and every id is different.
      expect(alerts.first.activityId, call.id);
      expect([for (final a in alerts) a.at], [...alerts.map((a) => a.at)]..sort());
      expect(alerts.map((a) => a.id).toSet().length, alerts.length);
    });

    test('quiet hours make them silent, a drink gets a water button, and alerts can cross midnight', () {
      final lights = activity(title: 'Lights out', start: 23 * 60, duration: 15).copyWith(alertBefore: const Value(0));
      final drink = activity(title: 'Drink water', category: KCategory.water, start: 11 * 60, duration: 5);
      final early = activity(title: 'Night feed', start: 2, duration: 10);
      final plan = AlertInputs(
        now: now,
        settings: settings(onlyActivities),
        activities: [lights, drink, early],
        sipMl: 300,
      );
      final alerts = planAlerts(plan);

      final l = alerts.firstWhere((a) => a.activityId == lights.id);
      expect(l.at, at(0, 23 * 60));
      expect(l.body, 'Starts now · 11:00 PM – 11:15 PM');
      expect(l.channel, AlertChannel.quiet);

      final d = alerts.firstWhere((a) => a.activityId == drink.id);
      expect(d.buttons, [AlertButton.water, AlertButton.snooze]);
      expect(d.ml, 300);
      expect(d.buttonLabel(AlertButton.water), '+300 ml');

      // 12:02 AM on Tuesday alerts at 11:57 PM on Monday.
      final e = alerts.firstWhere((a) => a.activityId == early.id);
      expect(e.at, at(0, 23 * 60 + 57));
      expect(e.day, '2026-12-22');

      final loud = planAlerts(AlertInputs(
        now: now,
        settings: settings(const AlertPrefs(quietOn: false, water: false, protein: false, revision: false)),
        activities: [lights],
      ));
      expect(loud.first.channel, AlertChannel.activities);
    });

    test('a custom lead time and the usual one', () {
      final gym = activity(title: 'Gym', start: 18 * 60).copyWith(alertBefore: const Value(30));
      final walk = activity(title: 'Walk', start: 19 * 60);
      final alerts = planAlerts(AlertInputs(
        now: now,
        settings: settings(const AlertPrefs(leadMin: 15, water: false, protein: false, revision: false)),
        activities: [gym, walk],
      ));
      expect(alerts[0].at, at(0, 17 * 60 + 30));
      expect(alerts[0].body, startsWith('Starts in 30 min'));
      expect(alerts[1].at, at(0, 18 * 60 + 45));
    });
  });

  group('water check-ins', () {
    // Wake 6:30, bed 10:30 PM: drink from 6:30 AM to 8:30 PM.
    AlertInputs water({int drunk = 500, KSettings? s, List<ActivityRow> activities = const []}) => AlertInputs(
          now: now,
          settings: s ?? settings(onlyWater),
          activities: activities,
          waterTargetOn: (_) => 2800,
          waterTodayMl: drunk,
        );

    test('come only when you would be a glass behind, every 90 minutes', () {
      final alerts = planAlerts(water());
      final todays = alerts.where((a) => a.day == '2026-12-21').toList();
      // 9:30 AM would be just 100 ml behind: the first is at 11:00.
      expect([for (final a in todays) a.at], [for (var m = 660; m <= 1200; m += 90) at(0, m)]);
      expect(todays.first.title, 'Water check');
      expect(todays.first.body, 'About 400 ml behind pace · 0.5 L of 2.8 L so far');
      expect(todays[1].body, startsWith('About 700 ml behind pace'));
      expect(todays.first.buttons, [AlertButton.water, AlertButton.snooze]);
      expect(todays.first.ml, 250);
      expect((todays.first.channel, todays.first.sound), (AlertChannel.water, AlertTone.drop));

      // Other days have no numbers yet.
      final tuesday = alerts.where((a) => a.day == '2026-12-22').toList();
      expect(tuesday.length, 9);
      expect(tuesday.first.at, at(1, 8 * 60));
      expect(tuesday.first.body, 'Aim for about 0.3 L by 8:00 AM · 2.8 L today');
      expect(alerts.length, 7 + 9 + 9);
    });

    test('stop once the target is met, wait out quiet hours and skip a planned drink', () {
      expect(planAlerts(water(drunk: 2800)).where((a) => a.day == '2026-12-21'), isEmpty);

      final quiet = planAlerts(water(s: settings(onlyWater, quietStart: 10 * 60, quietEnd: 12 * 60)));
      expect(quiet.where((a) => a.at == at(0, 660)), isEmpty);

      final drink = activity(title: 'Drink water', category: KCategory.water, start: 11 * 60 + 20, duration: 5);
      final planned = planAlerts(water(activities: [drink]));
      expect(planned.where((a) => a.at == at(0, 660)), isEmpty);
      expect(planned.where((a) => a.at == at(0, 750)), hasLength(1));
    });
  });

  group('protein check-ins', () {
    AlertInputs protein(int eaten) => AlertInputs(
          now: now,
          settings: settings(onlyProtein),
          proteinTargetG: 140,
          proteinTodayG: eaten,
        );

    test('come at 2 PM and 8 PM while you are behind', () {
      final alerts = planAlerts(protein(30));
      expect([for (final a in alerts) a.at], [
        at(0, 14 * 60),
        at(0, 20 * 60),
        at(1, 14 * 60),
        at(1, 20 * 60),
        at(2, 14 * 60),
        at(2, 20 * 60),
      ]);
      expect(alerts.first.title, 'Protein check-in');
      expect(alerts.first.body, '30 of 140 g so far · 110 g to go today');
      expect((alerts.first.channel, alerts.first.sound), (AlertChannel.protein, AlertTone.marimba));
      expect(alerts[2].body, 'Aim for about 70 g by 2:00 PM · 140 g today');
    });

    test('skip a time you are already on track for', () {
      final todays = planAlerts(protein(65)).where((a) => a.day == '2026-12-21').toList();
      expect([for (final a in todays) a.at], [at(0, 20 * 60)]);
      expect(planAlerts(protein(140)).where((a) => a.day == '2026-12-21'), isEmpty);
    });
  });

  test('revision comes once a day when lessons are due', () {
    final alerts = planAlerts(AlertInputs(
      now: now,
      settings: settings(const AlertPrefs(activities: false, water: false, protein: false)),
      revisionsOn: (day) => day == today ? const RevisionLoad(3, 6) : RevisionLoad.none,
    ));
    expect(alerts, hasLength(1));
    expect(alerts.single.at, at(0, 20 * 60 + 30));
    expect(alerts.single.title, 'Revision time');
    expect(alerts.single.body, '3 lessons due · about 6 min');
    expect((alerts.single.channel, alerts.single.sound), (AlertChannel.study, AlertTone.bell));
  });

  test('timers ring when they end, even in quiet hours', () {
    final alerts = planAlerts(AlertInputs(
      now: now,
      settings: settings(onlyTimers, quietStart: 0, quietEnd: 23 * 60),
      focusEndsAt: now.add(const Duration(minutes: 25)),
      focusLabel: 'Goroutines',
      breakEndsAt: now.add(const Duration(minutes: 5)),
      restEndsAt: now.add(const Duration(seconds: 90)),
      restNext: 'Bench press · set 3',
    ));
    expect([for (final a in alerts) a.id], [AlertIds.restEnd, AlertIds.breakEnd, AlertIds.focusEnd]);
    expect(alerts.every((a) => a.channel == AlertChannel.timers && a.sound == AlertTone.pulse), isTrue);
    expect(alerts[0].body, 'Bench press · set 3');
    expect(alerts[2].body, 'Goroutines · time for a short break');
  });

  test('nothing when alerts are off', () {
    final alerts = planAlerts(AlertInputs(
      now: now,
      settings: settings(const AlertPrefs(on: false)),
      activities: [activity(start: 18 * 60)],
      waterTargetOn: (_) => 3000,
      proteinTargetG: 140,
    ));
    expect(alerts, isEmpty);
  });

  test('an alert survives its payload, and snoozing keeps it apart from the plan', () {
    final a = planAlerts(AlertInputs(
      now: now,
      settings: settings(onlyActivities),
      activities: [activity(id: 'walk', title: 'Walk', category: KCategory.water, start: 18 * 60)],
    )).first;
    final back = PlannedAlert.fromPayload(a.id, a.payload)!;
    expect(back.payload, a.payload);
    expect((back.title, back.body, back.at, back.day, back.activityId, back.ml), (a.title, a.body, a.at, a.day, 'walk', 250));
    expect(back.buttons, a.buttons);
    expect(PlannedAlert.fromPayload(1, 'not json'), isNull);

    final later = a.snoozed(now);
    expect(later.at, now.add(const Duration(minutes: 10)));
    expect(AlertIds.isSnooze(later.id), isTrue);
    expect(AlertIds.isSnooze(a.id), isFalse);
    expect(later.id, a.snoozed(now).id);
    expect(AlertIds.planned(a.key), a.id);
  });

  test('every alert rings with the sound picked for its kind; quiet hours with none', () {
    final prefs = AlertPrefs(
      protein: false,
      revision: false,
      timers: false,
      tones: {'activities': AlertTone.spark, 'water': AlertTone.vibrate},
    );
    final alerts = planAlerts(AlertInputs(
      now: now,
      settings: settings(prefs, quietStart: 21 * 60, quietEnd: 6 * 60),
      activities: [activity(start: 18 * 60), activity(id: 'late', start: 22 * 60)],
      waterTargetOn: (_) => 2800,
    ));
    final evening = alerts.firstWhere((a) => a.kind == AlertKind.activity && a.at.hour == 17);
    expect((evening.sound, evening.channelId), (AlertTone.spark, 'ojas_activities_3_spark'));
    final late = alerts.firstWhere((a) => a.kind == AlertKind.activity && a.at.hour == 21);
    expect((late.channel, late.sound, late.channelId), (AlertChannel.quiet, null, 'ojas_quiet_3'));
    final water = alerts.firstWhere((a) => a.kind == AlertKind.water);
    expect((water.sound, water.channelId), (AlertTone.vibrate, 'ojas_water_3_vibrate'));

    // The sound travels with the alert, and snoozing keeps it.
    final back = PlannedAlert.fromPayload(evening.id, evening.payload)!;
    expect(back.sound, AlertTone.spark);
    expect(back.snoozed(now).channelId, 'ojas_activities_3_spark');
    expect(back.tuned(const AlertPrefs()).channelId, 'ojas_activities_3_chime');
  });

  test('alerts saved by version 2 land on the channel for their kind', () {
    String old(String kind, String channel) =>
        '{"k":"$kind","key":"x","at":${now.millisecondsSinceEpoch},"t":"T","b":"B","c":"$channel","ch":"ojas_${channel}_2","sn":10}';
    final cases = {
      ('w', 'nudges'): AlertChannel.water,
      ('p', 'nudges'): AlertChannel.protein,
      ('r', 'nudges'): AlertChannel.study,
      ('v', 'nudges'): AlertChannel.activities,
      ('a', 'activities'): AlertChannel.activities,
      ('s', 'timers'): AlertChannel.timers,
      ('p', 'quiet'): AlertChannel.quiet,
    };
    for (final MapEntry(key: (kind, channel), value: want) in cases.entries) {
      final a = PlannedAlert.fromPayload(7, old(kind, channel))!;
      expect(a.channel, want, reason: '$kind on $channel');
      expect(a.sound, want.defaultTone);
      expect(a.tuned(const AlertPrefs()).payload, isNot(old(kind, channel)), reason: 'scheduled again');
    }
  });

  test('settings read back what was saved', () {
    final p = AlertPrefs.fromMap({
      AlertPrefs.keyOn: 'false',
      AlertPrefs.keyLead: '15',
      AlertPrefs.keyWaterEvery: '9999',
      AlertPrefs.keyProteinTimes: '1200,840,abc',
      AlertPrefs.keyQuietOn: 'false',
    });
    expect((p.on, p.leadMin, p.waterEveryMin, p.quietOn), (false, 15, 360, false));
    expect(p.proteinTimes, [840, 1200]);
    expect(AlertPrefs.fromMap({AlertPrefs.keyProteinTimes: ''}).proteinTimes, isEmpty);

    // Sounds by kind; one no longer offered falls back to the default.
    final tones = AlertPrefs.fromMap({
      '${AlertPrefs.keyTone}water': 'bell',
      '${AlertPrefs.keyTone}timers': 'gong',
    });
    expect(tones.tones, {'water': AlertTone.bell});
    expect([for (final c in AlertChannel.values) tones.toneFor(c)],
        [AlertTone.chime, AlertTone.bell, AlertTone.marimba, AlertTone.bell, AlertTone.pulse, null]);

    final s = settings(const AlertPrefs(), quietStart: 22 * 60, quietEnd: 7 * 60);
    expect([s.isQuiet(23 * 60), s.isQuiet(3 * 60), s.isQuiet(7 * 60), s.isQuiet(12 * 60)], [true, true, false, false]);
  });

  test('day labels', () {
    expect(alertDayLabel(at(0, 1200), now), 'Today');
    expect(alertDayLabel(at(1, 30), now), 'Tomorrow');
    expect(alertDayLabel(at(3, 30), now), 'Thu 24 Dec');
  });

  group('interview alerts', () {
    RoundReminder reminder(String key, DateTime at) => RoundReminder(
          key: key,
          time: key.endsWith('eve') ? ReminderTime.eveningBefore : ReminderTime.hourBefore,
          at: at,
          title: 'Technical round · Northwind Labs',
          body: 'Tomorrow at 11:00 AM\nGoroutines, channels',
          roundId: 'r1',
          applicationId: 'app1',
          day: '2026-12-22',
        );

    test('ring like activity alerts for the week ahead and open the application', () {
      final reminders = [
        reminder('iv:r1:eve', at(0, 20 * 60)),
        reminder('iv:r1:hour', at(1, 10 * 60)),
        reminder('iv:r9:hour', at(9, 10 * 60)), // past the week planned ahead
        reminder('iv:r8:eve', at(0, 8 * 60)), // already past
      ];
      final alerts = interviewAlerts(reminders, settings(onlyActivities), now);
      expect([for (final a in alerts) a.key], ['iv:r1:eve', 'iv:r1:hour']);
      expect(alerts.every((a) => a.kind == AlertKind.interview), isTrue);
      expect(alerts.first.activityId, 'app1');
      expect(alerts.first.channel, AlertChannel.activities);
      expect(alerts.first.body, contains('Goroutines'));

      // In quiet hours they come quietly; with activity alerts off, not at all.
      final late = interviewAlerts([reminder('iv:r1:eve', at(0, 23 * 60))], settings(onlyActivities), now);
      expect(late.single.channel, AlertChannel.quiet);
      expect(interviewAlerts(reminders, settings(onlyWater), now), isEmpty);
      expect(interviewAlerts(reminders, settings(const AlertPrefs(on: false)), now), isEmpty);
    });

    test('join the plan, sorted with the rest, and survive the payload', () {
      final extra = interviewAlerts([reminder('iv:r1:eve', at(0, 20 * 60))], settings(onlyActivities), now);
      final planned = planAlerts(AlertInputs(now: now, settings: settings(onlyActivities), extra: extra));
      expect(planned.single.key, 'iv:r1:eve');
      final back = PlannedAlert.fromPayload(planned.single.id, planned.single.payload)!;
      expect(back.kind, AlertKind.interview);
      expect(back.activityId, 'app1');
    });
  });
}
