import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ojastrack/domain/alerts.dart';
import 'package:ojastrack/domain/settings.dart';
import 'package:ojastrack/features/alerts/alert_engine.dart';
import 'package:ojastrack/features/alerts/local_alert_engine.dart';

/// The phone's side of the notifications plugin, kept in memory.
class FakePhone {
  /// Channels by id, as the plugin sent them.
  final channels = <String, Map<Object?, Object?>>{};

  /// The channel of each alert on the screen.
  final showing = <String>[];

  /// The payloads of alerts waiting to ring.
  final waiting = <String>[];

  /// Alerts sent to be shown or scheduled: their Android details.
  final sent = <Map<Object?, Object?>>[];

  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'createNotificationChannel':
        // Android keeps a channel's sound once it exists.
        final channel = Map<Object?, Object?>.of(call.arguments as Map);
        channels.putIfAbsent(channel['id']! as String, () => channel);
      case 'deleteNotificationChannel':
        channels.remove(call.arguments);
      case 'getNotificationChannels':
        return [
          for (final c in channels.values) {...c, 'ledColor': 0},
        ];
      case 'getActiveNotifications':
        return [
          for (final (i, channel) in showing.indexed) {'id': i, 'channelId': channel},
        ];
      case 'pendingNotificationRequests':
        return [
          for (final (i, payload) in waiting.indexed) {'id': 100 + i, 'title': 'Asha', 'body': '', 'payload': payload},
        ];
      case 'show' || 'zonedSchedule':
        sent.add((call.arguments as Map)['platformSpecifics'] as Map<Object?, Object?>);
    }
    return null;
  }
}

/// A channel as an older version, or another part of the phone, made it.
Map<Object?, Object?> made(String id) => {
      'id': id,
      'name': id,
      'description': null,
      'groupId': null,
      'showBadge': true,
      'importance': Importance.high.value,
      'bypassDnd': false,
      'playSound': true,
      'enableVibration': true,
      'vibrationPattern': null,
      'enableLights': false,
      'audioAttributesUsage': AudioAttributesUsage.notification.value,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const plugin = MethodChannel('dexterous.com/flutter/local_notifications');
  late FakePhone phone;

  setUp(() {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    phone = FakePhone();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(plugin, phone.handle);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(plugin, null);
  });

  test('each kind gets a channel that rings with its sound; older ones go, other apps’ stay', () async {
    for (final id in ['activities', 'nudges', 'ojas_timers_2', 'ojas_water_3_spark', 'miscellaneous']) {
      phone.channels[id] = made(id);
    }
    final tidy = await LocalAlertEngine().useTones({
      AlertChannel.activities: AlertTone.chime,
      AlertChannel.water: AlertTone.bell,
      AlertChannel.protein: AlertTone.marimba,
      AlertChannel.study: AlertTone.vibrate,
      AlertChannel.timers: AlertTone.pulse,
    });
    expect(tidy, isTrue);
    expect(phone.channels.keys, unorderedEquals([
      'ojas_activities_3_chime',
      'ojas_water_3_bell',
      'ojas_protein_3_marimba',
      'ojas_study_3_vibrate',
      'ojas_timers_3_pulse',
      'ojas_quiet_3',
      'miscellaneous',
    ]));

    final water = phone.channels['ojas_water_3_bell']!;
    expect((water['playSound'], water['sound']), (true, 'ojas_tone_bell'));
    expect(water['soundSource'], 0, reason: 'a sound bundled in the app');
    expect(water['vibrationPattern'], AlertChannel.water.buzz);

    // Vibrate only buzzes without a sound; quiet hours do neither.
    final study = phone.channels['ojas_study_3_vibrate']!;
    expect((study['playSound'], study['enableVibration']), (false, true));
    expect(study.containsKey('sound'), isFalse);
    final quiet = phone.channels['ojas_quiet_3']!;
    expect((quiet['playSound'], quiet['enableVibration']), (false, false));

    // Timers ring at the alarm volume, with their longer buzz.
    final timers = phone.channels['ojas_timers_3_pulse']!;
    expect(timers['audioAttributesUsage'], AudioAttributesUsage.alarm.value);
    expect(timers['vibrationPattern'], AlertChannel.timers.buzz);
  });

  test('a kind left out rings with its own sound', () async {
    expect(await LocalAlertEngine().useTones({}), isTrue);
    expect(phone.channels.keys, unorderedEquals([for (final c in AlertChannel.values) c.idFor(null)]));
    expect(phone.channels['ojas_protein_3_marimba']!['sound'], 'ojas_tone_marimba');
  });

  test('a channel with an alert still on the screen stays until that alert is gone', () async {
    final engine = LocalAlertEngine();
    await engine.useTones({});
    phone.showing.add('ojas_water_3_drop');

    // Taking the channel away would take the alert off the screen too.
    expect(await engine.useTones({AlertChannel.water: AlertTone.spark}), isFalse);
    expect(phone.channels.keys, containsAll(['ojas_water_3_drop', 'ojas_water_3_spark']));

    phone.showing.clear();
    expect(await engine.useTones({AlertChannel.water: AlertTone.spark}), isTrue);
    expect(phone.channels.keys, isNot(contains('ojas_water_3_drop')));
    expect(phone.channels.keys, contains('ojas_water_3_spark'));
  });

  test('a channel an alert still waits on stays until the alert has moved', () async {
    final engine = LocalAlertEngine();
    await engine.useTones({});
    final walk = PlannedAlert(
      id: 5,
      key: 'a:walk',
      kind: AlertKind.activity,
      at: DateTime(2099),
      title: 'Walk',
      body: '',
      channel: AlertChannel.activities,
    );
    phone.waiting.add(walk.payload);

    // Taken away now, the channel would come back with Chime as the walk rang.
    expect(await engine.useTones({AlertChannel.activities: AlertTone.rise}), isFalse);
    expect(phone.channels.keys, containsAll(['ojas_activities_3_chime', 'ojas_activities_3_rise']));

    phone.waiting
      ..clear()
      ..add(walk.tuned(const AlertPrefs(tones: {'activities': AlertTone.rise})).payload);
    expect(await engine.useTones({AlertChannel.activities: AlertTone.rise}), isTrue);
    expect(phone.channels.keys, isNot(contains('ojas_activities_3_chime')));
  });

  test('while an alert from an older version waits, the older channels stay', () async {
    for (final id in ['ojas_nudges_2', 'ojas_water_3_spark']) {
      phone.channels[id] = made(id);
    }
    // Version 2 named the kind's channel, but not the channel's id.
    phone.waiting.add('{"k":"w","key":"w:1","at":4070908800000,"t":"Water","b":"","c":"nudges"}');
    expect(await LocalAlertEngine().useTones({}), isFalse);
    expect(phone.channels.keys, contains('ojas_nudges_2'));
    expect(phone.channels.keys, isNot(contains('ojas_water_3_spark')));

    phone.waiting.clear();
    expect(await LocalAlertEngine().useTones({}), isTrue);
    expect(phone.channels.keys, isNot(contains('ojas_nudges_2')));
  });

  group('hearing a sound', () {
    const system = MethodChannel('com.ojastrack.app/system');
    late List<MethodCall> calls;
    late Object? answer;
    setUp(() {
      calls = [];
      answer = 'playing';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(system, (call) async {
        calls.add(call);
        final a = answer;
        if (a is Exception) throw a;
        return a;
      });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(system, null);
    });

    test('a sound plays as its kind would ring: timers at the alarm volume', () async {
      final engine = LocalAlertEngine();
      expect(await engine.playTone(AlertTone.pulse, channel: AlertChannel.timers), TonePlay.playing);
      expect(await engine.playTone(AlertTone.drop, channel: AlertChannel.water), TonePlay.playing);
      expect([for (final c in calls) c.method], ['playTone', 'playTone']);
      expect(calls[0].arguments, {'file': 'ojas_tone_pulse', 'alarm': true, 'buzz': null});
      expect(calls[1].arguments, {'file': 'ojas_tone_drop', 'alarm': false, 'buzz': null});
    });

    test('Vibrate only buzzes its kind’s pattern, with no sound', () async {
      await LocalAlertEngine().playTone(AlertTone.vibrate, channel: AlertChannel.timers);
      final args = calls.single.arguments as Map;
      expect(args['file'], isNull);
      expect(args['alarm'], isTrue);
      expect(args['buzz'], AlertChannel.timers.buzz);
    });

    test('the phone’s answer says whether it can be heard', () async {
      final engine = LocalAlertEngine();
      Future<TonePlay> hear() => engine.playTone(AlertTone.bell, channel: AlertChannel.study);
      answer = 'muted';
      expect(await hear(), TonePlay.muted);
      answer = 'failed';
      expect(await hear(), TonePlay.unavailable);
      answer = null;
      expect(await hear(), TonePlay.unavailable);
      answer = PlatformException(code: 'gone');
      expect(await hear(), TonePlay.unavailable);
    });

    test('Stop stops the sound and the buzz', () async {
      await LocalAlertEngine().stopTone();
      expect(calls.single.method, 'stopTone');
      // Nothing playing, or no phone side: still fine.
      answer = PlatformException(code: 'gone');
      await LocalAlertEngine().stopTone();
    });
  });

  test('an alert arrives on the channel for its sound, carrying the same sound', () async {
    final engine = LocalAlertEngine();
    await engine.useTones({AlertChannel.water: AlertTone.rise});
    final later = DateTime.now().add(const Duration(hours: 2));
    PlannedAlert alert(AlertKind kind, AlertChannel channel, AlertTone? tone) => PlannedAlert(
          id: 40 + kind.index,
          key: 'k:${kind.name}',
          kind: kind,
          at: later,
          title: 'Asha',
          body: 'Time for a glass of water',
          channel: channel,
          tone: tone,
        );

    await engine.schedule(alert(AlertKind.water, AlertChannel.water, AlertTone.rise), exact: true);
    await engine.show(alert(AlertKind.revision, AlertChannel.study, AlertTone.vibrate));
    await engine.show(alert(AlertKind.water, AlertChannel.quiet, null));

    final [water, study, quiet] = phone.sent;
    expect((water['channelId'], water['sound'], water['playSound']), ('ojas_water_3_rise', 'ojas_tone_rise', true));
    expect(phone.channels, contains(water['channelId']));
    expect((study['channelId'], study['playSound'], study['enableVibration']), ('ojas_study_3_vibrate', false, true));
    expect(study.containsKey('sound'), isFalse);
    expect((quiet['channelId'], quiet['playSound'], quiet['enableVibration']), ('ojas_quiet_3', false, false));
  });
}
