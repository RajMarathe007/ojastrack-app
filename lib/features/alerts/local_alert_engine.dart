import 'dart:convert' show jsonDecode;
import 'dart:ui' show Color, DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/theme/colors.dart';
import '../../data/db/database.dart';
import '../../domain/alerts.dart';
import '../widget/home_widget_service.dart' show refreshWidgetFrom;
import 'alert_actions.dart';
import 'alert_bridge.dart';
import 'alert_engine.dart';

/// White silhouette in android/app/src/main/res/drawable.
const _icon = 'ic_stat_ojas';

/// Sound mode and settings screens (MainActivity.kt).
const _system = MethodChannel('com.ojastrack.app/system');

/// Alerts as Android notifications.
///
/// Times go to Android as moments in UTC, which is all a one-off alarm
/// needs, so no time zone data is bundled.
class LocalAlertEngine implements AlertEngine {
  final _plugin = FlutterLocalNotificationsPlugin();

  /// The sound each kind rings with, as [useTones] last set it.
  Map<AlertChannel, AlertTone> _tones = const {};

  /// The channel id each kind arrives on now.
  String _idOf(AlertChannel c) => c.idFor(_tones[c]);

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  bool get supported => true;

  @override
  Future<void> init(void Function(AlertTap tap) onTap) async {
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings(_icon)),
      onDidReceiveNotificationResponse: (r) {
        final tap = _tapOf(r);
        if (tap != null) onTap(tap);
      },
      onDidReceiveBackgroundNotificationResponse: alertButtonInBackground,
    );
    // The channels come with your sounds, once settings are read (useTones).
  }

  @override
  Future<bool> useTones(Map<AlertChannel, AlertTone> tones) async {
    _tones = Map.unmodifiable(tones);
    final android = _android;
    if (android == null) return true;
    final wanted = <String>{};
    for (final c in AlertChannel.values) {
      final channel = _channel(c, c.tunable ? tones[c] ?? c.defaultTone : null);
      wanted.add(channel.id);
      await android.createNotificationChannel(channel);
    }
    // Android never changes a channel's sound once made, so each sound has
    // its own channel; the ones for sounds no longer picked, and older
    // versions', go. Taking a channel away takes its alerts off the screen
    // too, and an alert still waiting would make its channel again, with
    // the old sound, as it rings: a channel in use by either waits for a
    // later call, once its alerts have moved or gone.
    var tidy = true;
    try {
      // Waiting ones first: one that rings in between is then on the screen.
      final inUse = <String?>{};
      var olderWaiting = false;
      for (final p in await _plugin.pendingNotificationRequests()) {
        final channel = _scheduledOn(p.payload);
        if (channel == null) {
          olderWaiting = true;
        } else {
          inUse.add(channel);
        }
      }
      inUse.addAll([for (final a in await _plugin.getActiveNotifications()) a.channelId]);
      for (final old in await android.getNotificationChannels() ?? const <AndroidNotificationChannel>[]) {
        if (wanted.contains(old.id)) continue;
        final older = AlertChannel.oldIds.contains(old.id);
        if (!old.id.startsWith('ojas_') && !older) continue;
        if (inUse.contains(old.id) || (older && olderWaiting)) {
          tidy = false;
        } else {
          await android.deleteNotificationChannel(channelId: old.id);
        }
      }
    } on Object catch (e) {
      debugPrint('Old alert channels kept: $e');
      tidy = false;
    }
    return tidy;
  }

  @override
  Future<TonePlay> playTone(AlertTone tone, {AlertChannel channel = AlertChannel.activities}) async {
    try {
      final r = await _system.invokeMethod<String>('playTone', {
        'file': tone.file,
        'alarm': channel == AlertChannel.timers,
        'buzz': tone.rings ? null : Int64List.fromList(channel.buzz),
      });
      return switch (r) {
        'playing' => TonePlay.playing,
        'muted' => TonePlay.muted,
        _ => TonePlay.unavailable,
      };
    } on Object catch (e) {
      debugPrint('Could not play the tone: $e');
      return TonePlay.unavailable;
    }
  }

  @override
  Future<void> stopTone() async {
    try {
      await _system.invokeMethod<void>('stopTone');
    } on Object {
      // Nothing playing.
    }
  }

  @override
  Future<SoundCheck> soundCheck() async {
    final android = _android;
    if (android == null) return SoundCheck.unknown;
    final muted = <AlertChannel>[];
    try {
      final channels = {for (final c in await android.getNotificationChannels() ?? const <AndroidNotificationChannel>[]) c.id: c};
      for (final c in AlertChannel.values) {
        if (!c.tunable) continue;
        final found = channels[_idOf(c)];
        if (found == null) continue;
        // Vibrate only is meant to be silent.
        final silent = !found.playSound && (_tones[c] ?? c.defaultTone)!.rings;
        if (found.importance.value < Importance.defaultImportance.value || silent) muted.add(c);
      }
    } on Object catch (e) {
      debugPrint('Could not read alert channels: $e');
    }
    var ringer = Ringer.unknown;
    var dnd = false;
    try {
      final state = await _system.invokeMapMethod<String, Object?>('soundState');
      ringer = Ringer.values.where((r) => r.name == state?['ringer']).firstOrNull ?? Ringer.unknown;
      dnd = state?['dnd'] == true;
    } on Object catch (e) {
      debugPrint('Could not read the sound mode: $e');
    }
    return SoundCheck(ringer: ringer, doNotDisturb: dnd, muted: muted);
  }

  @override
  Future<void> openSettings({AlertChannel? channel, bool doNotDisturb = false}) async {
    try {
      await (doNotDisturb
          ? _system.invokeMethod<void>('openDndSettings')
          : _system.invokeMethod<void>('openNotificationSettings', {'channel': channel == null ? null : _idOf(channel)}));
    } on Object catch (e) {
      debugPrint('Could not open settings: $e');
    }
  }

  @override
  Future<AlertTap?> launchTap() async {
    final d = await _plugin.getNotificationAppLaunchDetails();
    final r = d?.notificationResponse;
    return d?.didNotificationLaunchApp == true && r != null ? _tapOf(r) : null;
  }

  @override
  Future<AlertAccess> access() async {
    final a = _android;
    if (a == null) return AlertAccess.unknown;
    return AlertAccess(
      notifications: await a.areNotificationsEnabled() ?? false,
      exact: await a.canScheduleExactNotifications() ?? false,
    );
  }

  @override
  Future<AlertAccess> requestAccess({bool exact = false}) async {
    await _android?.requestNotificationsPermission();
    if (exact) await _android?.requestExactAlarmsPermission();
    return access();
  }

  @override
  Future<List<PendingAlert>> pending() async => [
        for (final p in await _plugin.pendingNotificationRequests()) PendingAlert(p.id, p.payload),
      ];

  @override
  Future<void> schedule(PlannedAlert alert, {required bool exact}) async {
    Future<void> go(AndroidScheduleMode mode) => _plugin.zonedSchedule(
          id: alert.id,
          scheduledDate: tz.TZDateTime.from(alert.at, tz.UTC),
          notificationDetails: _details(alert),
          androidScheduleMode: mode,
          title: alert.title,
          body: alert.body,
          payload: alert.payload,
        );
    try {
      await go(exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle);
    } on PlatformException {
      // Exact alarms were turned off since we last looked: close enough.
      if (!exact) rethrow;
      await go(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  @override
  Future<void> show(PlannedAlert alert) => _plugin.show(
        id: alert.id,
        title: alert.title,
        body: alert.body,
        notificationDetails: _details(alert),
        payload: alert.payload,
      );

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<void> cancelAll() => _plugin.cancelAll();
}

/// Activities and timers pop up over what you're doing; check-ins ring and
/// buzz; quiet-hours alerts only appear in the list.
Importance _importance(AlertChannel c) => switch (c) {
      AlertChannel.timers || AlertChannel.activities => Importance.max,
      AlertChannel.water || AlertChannel.protein || AlertChannel.study => Importance.high,
      AlertChannel.quiet => Importance.low,
    };

Priority _priority(AlertChannel c) => switch (c) {
      AlertChannel.timers || AlertChannel.activities => Priority.max,
      AlertChannel.water || AlertChannel.protein || AlertChannel.study => Priority.high,
      AlertChannel.quiet => Priority.low,
    };

/// The sound file for [tone]; null for none.
AndroidNotificationSound? _sound(AlertTone? tone) {
  final file = tone?.file;
  return file == null ? null : RawResourceAndroidNotificationSound(file);
}

/// Timers use the alarm volume, which rings even with the phone on vibrate.
AudioAttributesUsage _usage(AlertChannel c) =>
    c == AlertChannel.timers ? AudioAttributesUsage.alarm : AudioAttributesUsage.notification;

/// [c]'s channel ringing with [tone]. Alerts carry the same sound
/// ([_details]): Android makes a missing channel from the alert that needs it.
AndroidNotificationChannel _channel(AlertChannel c, AlertTone? tone) => AndroidNotificationChannel(
      c.idFor(tone),
      c.label,
      description: c.description,
      importance: _importance(c),
      playSound: tone?.rings ?? false,
      sound: _sound(tone),
      enableVibration: c.buzz.isNotEmpty,
      vibrationPattern: c.buzz.isEmpty ? null : Int64List.fromList(c.buzz),
      audioAttributesUsage: _usage(c),
    );

Color _accent(AlertKind k) => switch (k) {
      AlertKind.review => KColors.progress,
      AlertKind.activity || AlertKind.test => KColors.routine,
      AlertKind.water => KColors.water,
      AlertKind.protein => KColors.protein,
      AlertKind.revision || AlertKind.focusEnd || AlertKind.breakEnd => KColors.study,
      AlertKind.restEnd => KColors.workout,
      AlertKind.interview => KColors.focus,
    };

NotificationDetails _details(PlannedAlert a) {
  final c = a.channel;
  final channel = _channel(c, a.sound);
  return NotificationDetails(
    android: AndroidNotificationDetails(
      channel.id,
      channel.name,
      channelDescription: channel.description,
      icon: _icon,
      color: _accent(a.kind),
      importance: channel.importance,
      priority: _priority(c),
      playSound: channel.playSound,
      sound: channel.sound,
      enableVibration: channel.enableVibration,
      vibrationPattern: channel.vibrationPattern,
      audioAttributesUsage: channel.audioAttributesUsage,
      ticker: a.title,
      category: c == AlertChannel.timers ? AndroidNotificationCategory.alarm : AndroidNotificationCategory.reminder,
      styleInformation: BigTextStyleInformation(a.body),
      when: a.at.millisecondsSinceEpoch,
      actions: [
        for (final b in a.buttons) AndroidNotificationAction(b.name, a.buttonLabel(b)),
      ],
    ),
  );
}

/// The channel a waiting alert was scheduled on; null when an older
/// version scheduled it, on one of its own channels.
String? _scheduledOn(String? payload) {
  try {
    return (jsonDecode(payload ?? '') as Map<String, dynamic>)['ch'] as String?;
  } on Object {
    return null;
  }
}

AlertTap? _tapOf(NotificationResponse r) {
  final alert = PlannedAlert.fromPayload(r.id ?? 0, r.payload);
  if (alert == null) return null;
  return AlertTap(alert, button: AlertButton.values.where((b) => b.name == r.actionId).firstOrNull);
}

/// Runs in a background isolate when an alert button is pressed, whether
/// the app is open or not: writes to the database, then tells the app.
@pragma('vm:entry-point')
Future<void> alertButtonInBackground(NotificationResponse response) async {
  DartPluginRegistrant.ensureInitialized();
  final tap = _tapOf(response);
  if (tap == null || tap.button == null) return;
  final db = OjasDatabase();
  var redraw = false;
  try {
    final again = await runAlertButton(db, tap, DateTime.now());
    if (again != null) {
      final engine = LocalAlertEngine();
      await engine.schedule(again, exact: (await engine.access()).exact);
    }
    // Water and Done change what the home-screen widget shows.
    redraw = tap.button != AlertButton.snooze;
  } on Object catch (e, st) {
    debugPrint('Alert button failed: $e\n$st');
  }
  tellAppAlertsChanged();
  if (redraw) {
    try {
      // Plans the alerts again too, in case the app is closed. Closes the
      // database when done.
      await refreshWidgetFrom(db, DateTime.now(), alerts: LocalAlertEngine());
      return;
    } on Object catch (e) {
      debugPrint('Widget not redrawn: $e');
    }
  }
  try {
    await db.close();
  } on Object {
    // Already closed.
  }
}
